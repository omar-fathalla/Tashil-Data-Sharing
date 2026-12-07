package ingestion

import (
	"context"
	"fmt"
	"log"
	"math"
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
)

// Tolerances of the competitor replay safety checks. A re-ingest must keep every chain x month total:
// revenue to half a piastre (the stored value is rounded to cents), units exactly.
const (
	competitorReplayRevenueTolerance = 0.005
	competitorReplayUnitsTolerance   = 0.0005
)

// CompetitorTotalPolicy decides what the replay does when a competitor product's per-branch columns do
// not add up to the sheet's total column.
type CompetitorTotalPolicy string

const (
	// CompetitorTotalSheet (default) keeps the sheet total as the truth: the difference between the
	// total column and the branch columns stays booked on the product's unallocated gap row, so the
	// chain total of every product-month equals the sheet to the cent.
	CompetitorTotalSheet CompetitorTotalPolicy = "sheet_total"
	// CompetitorTotalBranchSum keeps the branch columns as the truth: the unallocated gap rows are not
	// written, so the chain total of a product-month is the sum of its branches.
	CompetitorTotalBranchSum CompetitorTotalPolicy = "branch_sum"
)

// ParseCompetitorTotalPolicy reads the -competitor-total flag value; empty means the default.
func ParseCompetitorTotalPolicy(v string) (CompetitorTotalPolicy, error) {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "", string(CompetitorTotalSheet), "sheet-total":
		return CompetitorTotalSheet, nil
	case string(CompetitorTotalBranchSum), "branch-sum":
		return CompetitorTotalBranchSum, nil
	}
	return "", fmt.Errorf("unknown competitor total policy %q (use sheet_total or branch_sum)", v)
}

// SellOutCompetitorReplayOptions are the optional knobs of the competitor replay.
type SellOutCompetitorReplayOptions struct {
	TotalPolicy CompetitorTotalPolicy
}

// CompetitorGapProduct is one competitor product-month whose branch columns do not add up to the sheet
// total column (positive Gap: the sheet total is larger than the branches, negative: smaller).
type CompetitorGapProduct struct {
	Chain      string  `json:"chain"`
	Month      string  `json:"month"`
	Supplier   string  `json:"supplier"`
	Barcode    string  `json:"barcode"`
	BranchSum  float64 `json:"branch_sum"`
	SheetTotal float64 `json:"sheet_total"`
	Gap        float64 `json:"gap"`
}

// CompetitorReplayMonth compares one chain x month of an archive's competitor rows BEFORE (stored) and
// AFTER (re-parsed with the current parser).
type CompetitorReplayMonth struct {
	Chain         string  `json:"chain"`
	Month         string  `json:"month"`
	BeforeRows    int     `json:"before_rows"`
	BeforeRevenue float64 `json:"before_revenue"`
	BeforeUnits   float64 `json:"before_units"`
	// BeforeUnallocated / AfterUnallocated are the parts of the revenue on the unallocated gap rows.
	BeforeUnallocated float64 `json:"before_unallocated_revenue"`
	AfterUnallocated  float64 `json:"after_unallocated_revenue"`
	BeforeAvgStores   float64 `json:"before_avg_stores_per_sku"`
	AfterRows         int     `json:"after_rows"`
	AfterRevenue      float64 `json:"after_revenue"`
	AfterUnits        float64 `json:"after_units"`
	AfterAvgStores    float64 `json:"after_avg_stores_per_sku"`
	RowDelta          int     `json:"row_delta"`
}

// SellOutCompetitorReplayReport is the dry-run (and execute) report of the scoped competitor re-ingest.
type SellOutCompetitorReplayReport struct {
	TenantID  string `json:"tenant_id"`
	ArchiveID string `json:"archive_id"`
	FileName  string `json:"file_name"`
	// BatchID is the single batch id stored in BigQuery for the archive's serving rows: the id the
	// safety check compares against and every replayed row carries.
	BatchID string `json:"batch_id"`
	// MetadataBatchID is the batch id in the archive's GCS metadata file. A backend restart rewrites it,
	// so it can differ from BatchID; it is reported but never written.
	MetadataBatchID string `json:"metadata_batch_id,omitempty"`
	// TotalPolicy is the competitor total policy the dry run was computed with.
	TotalPolicy CompetitorTotalPolicy `json:"total_policy"`
	// GapProducts lists every competitor product-month whose branch columns differ from the sheet total.
	GapProducts []CompetitorGapProduct `json:"gap_products,omitempty"`
	// Notes are informational lines (never a failed check).
	Notes []string `json:"notes,omitempty"`

	Months     []CompetitorReplayMonth `json:"months"`
	BeforeRows int                     `json:"before_rows"`
	AfterRows  int                     `json:"after_rows"`
	// DuplicatesMerged counts duplicate competitor sheet lines (same supplier, barcode and month) the
	// parser folded into one before emitting per-branch rows.
	DuplicatesMerged int `json:"duplicates_merged"`
	// OwnRowsUntouched is the archive's own-brand row count: never read back, rewritten or deleted.
	OwnRowsUntouched int `json:"own_rows_untouched"`
	// Problems are the failed safety checks. A non-empty list makes the dry run exit 1 and blocks -execute.
	Problems []string `json:"problems,omitempty"`

	Executed    bool   `json:"executed"`
	RowsWritten int    `json:"rows_written,omitempty"`
	SinkStatus  string `json:"sink_status,omitempty"`
}

// OK is true when no safety check failed.
func (r *SellOutCompetitorReplayReport) OK() bool { return r != nil && len(r.Problems) == 0 }

type competitorMonthAcc struct {
	rows      int
	rev       float64
	unalloc   float64
	units     float64
	skuStores map[string]map[string]bool
}

func (a *competitorMonthAcc) add(f domain.SellOutFact) {
	a.rows++
	a.rev += f.NetRevenue
	if isUnallocatedStoreID(f.StoreID) {
		a.unalloc += f.NetRevenue
	}
	a.units += float64(f.QuantitySold)
	if a.skuStores == nil {
		a.skuStores = map[string]map[string]bool{}
	}
	sku := strings.TrimSpace(f.Supplier) + "\x00" + strings.TrimSpace(f.Barcode)
	set := a.skuStores[sku]
	if set == nil {
		set = map[string]bool{}
		a.skuStores[sku] = set
	}
	if !isUnallocatedStoreID(f.StoreID) {
		set[strings.TrimSpace(f.StoreID)] = true
	}
}

func (a *competitorMonthAcc) avgStores() float64 {
	sum, n := 0, 0
	for _, set := range a.skuStores {
		if len(set) > 0 {
			sum += len(set)
			n++
		}
	}
	if n == 0 {
		return 0
	}
	return math.Round(float64(sum)/float64(n)*100) / 100
}

func isUnallocatedStoreID(id string) bool {
	return strings.HasSuffix(strings.ToLower(strings.TrimSpace(id)), "unallocated")
}

// AggregateCompetitorFacts groups competitor facts by chain x month for the replay report.
func aggregateCompetitorFacts(facts []domain.SellOutFact) map[[2]string]*competitorMonthAcc {
	out := map[[2]string]*competitorMonthAcc{}
	for _, f := range facts {
		if !domain.IsCompetitorFact(f) || len(f.TransactionDate) < 7 {
			continue
		}
		k := [2]string{strings.ToLower(strings.TrimSpace(f.RetailerChain)), f.TransactionDate[:7]}
		a := out[k]
		if a == nil {
			a = &competitorMonthAcc{}
			out[k] = a
		}
		a.add(f)
	}
	return out
}

// competitorFactProblems are the row-level safety checks of the AFTER rows.
func competitorFactProblems(facts []domain.SellOutFact) []string {
	var problems []string
	seen := make(map[string]int, len(facts))
	dup, emptyStore := 0, 0
	for _, f := range facts {
		seen[f.RecordID]++
		if seen[f.RecordID] == 2 {
			dup++
		}
		if strings.TrimSpace(f.StoreID) == "" {
			emptyStore++
		}
	}
	if dup > 0 {
		problems = append(problems, fmt.Sprintf("%d record_id value(s) are duplicated in the re-parsed competitor rows", dup))
	}
	if emptyStore > 0 {
		problems = append(problems, fmt.Sprintf("%d competitor row(s) have an empty store id", emptyStore))
	}
	return problems
}

// buildCompetitorReplayReport compares the BEFORE stats with the AFTER rows and runs every safety check.
func buildCompetitorReplayReport(rep *SellOutCompetitorReplayReport, before *bqsink.CompetitorArchiveInfo, after []domain.SellOutFact) {
	afterBy := aggregateCompetitorFacts(after)
	beforeBy := map[[2]string]bqsink.CompetitorMonthStat{}
	keys := map[[2]string]bool{}
	for _, m := range before.Months {
		k := [2]string{strings.ToLower(strings.TrimSpace(m.Chain)), m.Month}
		cur := beforeBy[k]
		cur.Chain, cur.Month = k[0], k[1]
		cur.Rows += m.Rows
		cur.Revenue += m.Revenue
		cur.Units += m.Units
		if m.AvgStores > cur.AvgStores {
			cur.AvgStores = m.AvgStores
		}
		cur.UnallocatedRevenue += m.UnallocatedRevenue
		beforeBy[k] = cur
		keys[k] = true
	}
	for k := range afterBy {
		keys[k] = true
	}
	ordered := make([][2]string, 0, len(keys))
	for k := range keys {
		ordered = append(ordered, k)
	}
	sort.Slice(ordered, func(i, j int) bool {
		if ordered[i][0] != ordered[j][0] {
			return ordered[i][0] < ordered[j][0]
		}
		return ordered[i][1] < ordered[j][1]
	})

	for _, k := range ordered {
		b := beforeBy[k]
		row := CompetitorReplayMonth{
			Chain: k[0], Month: k[1],
			BeforeRows: b.Rows, BeforeRevenue: round2(b.Revenue), BeforeUnits: b.Units, BeforeAvgStores: round2(b.AvgStores),
			BeforeUnallocated: round2(b.UnallocatedRevenue),
		}
		if a := afterBy[k]; a != nil {
			row.AfterRows, row.AfterRevenue, row.AfterUnits, row.AfterAvgStores = a.rows, round2(a.rev), a.units, a.avgStores()
			row.AfterUnallocated = round2(a.unalloc)
		}
		row.RowDelta = row.AfterRows - row.BeforeRows
		rep.BeforeRows += row.BeforeRows
		rep.AfterRows += row.AfterRows
		rep.Months = append(rep.Months, row)
		// The branch figures must not move. Only the unallocated gap rows (sheet total minus branch
		// columns) may differ: that is the booked reconciliation, reported as a note.
		beforeNamed, afterNamed := round2(row.BeforeRevenue-row.BeforeUnallocated), round2(row.AfterRevenue-row.AfterUnallocated)
		if math.Abs(afterNamed-beforeNamed) > competitorReplayRevenueTolerance {
			rep.Problems = append(rep.Problems, fmt.Sprintf("%s %s: revenue differs (before %.2f, after %.2f)",
				row.Chain, row.Month, beforeNamed, afterNamed))
		} else if math.Abs(row.AfterUnallocated-row.BeforeUnallocated) > competitorReplayRevenueTolerance {
			rep.Notes = append(rep.Notes, fmt.Sprintf("%s %s: unallocated gap rows change from %.2f to %.2f (chain total %.2f -> %.2f)",
				row.Chain, row.Month, row.BeforeUnallocated, row.AfterUnallocated, row.BeforeRevenue, row.AfterRevenue))
		}
		if math.Abs(row.AfterUnits-row.BeforeUnits) > competitorReplayUnitsTolerance {
			rep.Problems = append(rep.Problems, fmt.Sprintf("%s %s: units differ (before %.0f, after %.0f)",
				row.Chain, row.Month, row.BeforeUnits, row.AfterUnits))
		}
	}
	rep.Problems = append(rep.Problems, competitorFactProblems(after)...)
}

func round2(v float64) float64 { return math.Round(v*100) / 100 }

// competitorGapEpsilon is the smallest booked difference reported as a gap (the parser's own threshold).
const competitorGapEpsilon = 0.009

// competitorGapProducts lists the product-months whose unallocated gap row is not zero: the stored
// gap is exactly sheet total minus the sum of the branch columns.
func competitorGapProducts(facts []domain.SellOutFact) []CompetitorGapProduct {
	type acc struct {
		chain, month, supplier, barcode string
		named, gap                      float64
	}
	by := map[string]*acc{}
	var order []string
	for _, f := range facts {
		if !domain.IsCompetitorFact(f) || len(f.TransactionDate) < 7 {
			continue
		}
		chain := strings.ToLower(strings.TrimSpace(f.RetailerChain))
		month := f.TransactionDate[:7]
		bc := domain.CleanBarcode(f.Barcode)
		if bc == "" {
			bc = strings.TrimSpace(f.Barcode)
		}
		sup := strings.TrimSpace(f.Supplier)
		k := chain + "\x00" + month + "\x00" + sup + "\x00" + bc
		a := by[k]
		if a == nil {
			a = &acc{chain: chain, month: month, supplier: sup, barcode: bc}
			by[k] = a
			order = append(order, k)
		}
		if isUnallocatedStoreID(f.StoreID) {
			a.gap += f.NetRevenue
		} else {
			a.named += f.NetRevenue
		}
	}
	var out []CompetitorGapProduct
	for _, k := range order {
		a := by[k]
		if math.Abs(a.gap) <= competitorGapEpsilon {
			continue
		}
		out = append(out, CompetitorGapProduct{
			Chain: a.chain, Month: a.month, Supplier: a.supplier, Barcode: a.barcode,
			BranchSum: round2(a.named), SheetTotal: round2(a.named + a.gap), Gap: round2(a.gap),
		})
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].Chain != out[j].Chain {
			return out[i].Chain < out[j].Chain
		}
		if out[i].Month != out[j].Month {
			return out[i].Month < out[j].Month
		}
		if out[i].Supplier != out[j].Supplier {
			return out[i].Supplier < out[j].Supplier
		}
		return out[i].Barcode < out[j].Barcode
	})
	return out
}

// FormatSellOutCompetitorReplayDryRun prints the per chain x month BEFORE / AFTER table.
func FormatSellOutCompetitorReplayDryRun(rep *SellOutCompetitorReplayReport) string {
	if rep == nil {
		return ""
	}
	var b strings.Builder
	fmt.Fprintf(&b, "sell-out competitor replay tenant=%s archive=%s file=%q batch=%s\n",
		rep.TenantID, rep.ArchiveID, rep.FileName, rep.BatchID)
	if rep.MetadataBatchID != "" && rep.MetadataBatchID != rep.BatchID {
		fmt.Fprintf(&b, "batch id in the archive metadata file (%s) differs from the one stored in BigQuery (%s): the BigQuery one is used\n",
			rep.MetadataBatchID, rep.BatchID)
	}
	fmt.Fprintf(&b, "competitor total policy: %s\n", rep.TotalPolicy)
	fmt.Fprintf(&b, "%-12s %-8s %9s %16s %12s %9s | %9s %16s %12s %9s | %9s\n",
		"chain", "month", "rows_bef", "revenue_bef", "units_bef", "avg_st_b",
		"rows_aft", "revenue_aft", "units_aft", "avg_st_a", "row_delta")
	for _, m := range rep.Months {
		fmt.Fprintf(&b, "%-12s %-8s %9d %16.2f %12.0f %9.2f | %9d %16.2f %12.0f %9.2f | %9d\n",
			m.Chain, m.Month, m.BeforeRows, m.BeforeRevenue, m.BeforeUnits, m.BeforeAvgStores,
			m.AfterRows, m.AfterRevenue, m.AfterUnits, m.AfterAvgStores, m.RowDelta)
	}
	fmt.Fprintf(&b, "%-12s %-8s %9d %16s %12s %9s | %9d %16s %12s %9s | %9d\n",
		"TOTAL", "", rep.BeforeRows, "", "", "", rep.AfterRows, "", "", "", rep.AfterRows-rep.BeforeRows)
	if len(rep.GapProducts) > 0 {
		var gap float64
		for _, g := range rep.GapProducts {
			gap += g.Gap
		}
		fmt.Fprintf(&b, "products whose branch columns differ from the sheet total: %d (gap %.2f)\n", len(rep.GapProducts), round2(gap))
		for _, g := range rep.GapProducts {
			fmt.Fprintf(&b, "  %s %s supplier=%q barcode=%s branch_sum=%.2f sheet_total=%.2f gap=%+.2f\n",
				g.Chain, g.Month, g.Supplier, g.Barcode, g.BranchSum, g.SheetTotal, g.Gap)
		}
	}
	for _, n := range rep.Notes {
		fmt.Fprintf(&b, "note: %s\n", n)
	}
	fmt.Fprintf(&b, "duplicate competitor lines merged by the parser: %d\n", rep.DuplicatesMerged)
	fmt.Fprintf(&b, "own-brand rows of this archive (never read back, rewritten or deleted): %d\n", rep.OwnRowsUntouched)
	if len(rep.Problems) == 0 {
		b.WriteString("checks: OK (every chain x month keeps its branch revenue and units, no duplicate record_id, no empty store id)\n")
	} else {
		b.WriteString("checks: FAILED\n")
		for _, p := range rep.Problems {
			fmt.Fprintf(&b, "  - %s\n", p)
		}
	}
	if !rep.Executed {
		b.WriteString("dry run: nothing was written. -execute replaces only this archive's competitor rows (archive_id match and is_own_brand = false) in one atomic DELETE+INSERT\n")
	}
	return b.String()
}

// ReplaySellOutCompetitors re-parses ONE Sell-Out archive with the current parser and, with execute,
// replaces only that archive's competitor rows in BigQuery. It mirrors ReplaySellInArchive:
//
//   - archiveID is required; nothing is ever replayed blind or for other archives;
//   - the parse is side-effect free (WithPreviewOnly): nothing is staged or archived and no Firestore
//     write happens; own-brand facts are parsed only to be discarded;
//   - the batch id is the single one stored in BigQuery for the archive's serving rows, NOT the one in
//     the archive's GCS metadata file (a backend restart rewrites that one while BigQuery keeps the
//     original). The write keeps that batch_id, the archive_id, write_mode=replace_periods and the
//     original ingested_at, so the read view's winning batch per chain x month cannot change and the
//     replayed competitor rows never win the latest-batch pick over the own-brand rows;
//   - the dry run (execute=false) never writes. -execute is refused when a safety check failed.
func (p *Processor) ReplaySellOutCompetitors(ctx context.Context, tenantID, archiveID string, execute bool) (*SellOutCompetitorReplayReport, error) {
	return p.ReplaySellOutCompetitorsWithOptions(ctx, tenantID, archiveID, execute, SellOutCompetitorReplayOptions{})
}

// ReplaySellOutCompetitorsWithOptions is ReplaySellOutCompetitors with explicit options.
func (p *Processor) ReplaySellOutCompetitorsWithOptions(ctx context.Context, tenantID, archiveID string, execute bool, opts SellOutCompetitorReplayOptions) (*SellOutCompetitorReplayReport, error) {
	archiveID = strings.TrimSpace(archiveID)
	if archiveID == "" {
		return nil, fmt.Errorf("archive id is required for the competitor replay (refusing blind rewrite)")
	}
	if opts.TotalPolicy == "" {
		opts.TotalPolicy = CompetitorTotalSheet
	}
	if opts.TotalPolicy != CompetitorTotalSheet && opts.TotalPolicy != CompetitorTotalBranchSum {
		return nil, fmt.Errorf("unknown competitor total policy %q", opts.TotalPolicy)
	}
	tenantID = normalizeArchiveTenantID(tenantID)
	replayer, ok := p.sink.(bqsink.CompetitorReplayer)
	if !ok || p.sink == nil || !p.sink.Enabled() {
		return nil, fmt.Errorf("the BigQuery sink is not enabled: cannot read the BEFORE state of archive %s", archiveID)
	}

	_ = p.ListArchivedFiles(ctx, tenantID, "", "", "", "sell_out")
	entry, raw, err := p.GetArchivedFile(ctx, tenantID, archiveID)
	if err != nil {
		return nil, err
	}
	if entry == nil || isSellInArchiveEntry(entry) || isProductMasterArchiveEntry(entry) {
		return nil, fmt.Errorf("archive %s is not a sell_out file", archiveID)
	}
	rep := &SellOutCompetitorReplayReport{
		TenantID: tenantID, ArchiveID: archiveID, FileName: entry.FileName,
		MetadataBatchID: entry.BatchID, TotalPolicy: opts.TotalPolicy,
	}

	before, err := replayer.CompetitorArchiveInfo(ctx, tenantID, archiveID)
	if err != nil {
		return nil, fmt.Errorf("read BEFORE state: %w", err)
	}
	rep.OwnRowsUntouched = before.OwnRows

	servingBatch := ""
	switch len(before.ServingBatchIDs) {
	case 0:
		rep.Problems = append(rep.Problems, fmt.Sprintf("archive %s has no stored replace_periods rows in BigQuery: no batch id to replay under", archiveID))
	case 1:
		servingBatch = before.ServingBatchIDs[0]
		if strings.TrimSpace(servingBatch) == "" {
			servingBatch = ""
			rep.Problems = append(rep.Problems, fmt.Sprintf("the stored rows of archive %s have an empty batch id", archiveID))
		}
	default:
		rep.Problems = append(rep.Problems, fmt.Sprintf("the stored rows of archive %s carry %d different batch ids %v: refusing to pick one", archiveID, len(before.ServingBatchIDs), before.ServingBatchIDs))
	}
	rep.BatchID = servingBatch
	if servingBatch != "" {
		for _, b := range before.BatchIDs {
			if b != servingBatch {
				rep.Problems = append(rep.Problems, fmt.Sprintf("stored competitor rows of this archive carry batch id %s, not the archive's serving batch %s", b, servingBatch))
			}
		}
		if rep.MetadataBatchID != servingBatch {
			rep.Notes = append(rep.Notes, fmt.Sprintf("archive metadata batch id %q differs from the BigQuery batch id %q: replaying under the BigQuery one", rep.MetadataBatchID, servingBatch))
		}
	}
	for _, m := range before.WriteModes {
		if m != string(bqsink.ModeReplacePeriods) {
			rep.Problems = append(rep.Problems, fmt.Sprintf("stored competitor rows of this archive use write_mode=%s (replace_periods expected)", m))
		}
	}

	res, err := p.ProcessUploadWithDryRun(WithPreviewOnly(gemini.WithReplay(ctx)), tenantID, entry.FileName, raw, true, entry.RetailChain)
	if err != nil {
		return nil, fmt.Errorf("re-parse archive %s: %w", archiveID, err)
	}
	var parsed []domain.SellOutFact
	for _, f := range res.PreviewFacts {
		if domain.IsCompetitorFact(f) {
			parsed = append(parsed, f)
		}
	}
	rep.GapProducts = competitorGapProducts(parsed)
	for _, g := range rep.GapProducts {
		log.Printf("[competitor-replay] archive=%s %s %s supplier=%q barcode=%s branch_sum=%.2f sheet_total=%.2f gap=%+.2f policy=%s",
			archiveID, g.Chain, g.Month, g.Supplier, g.Barcode, g.BranchSum, g.SheetTotal, g.Gap, opts.TotalPolicy)
	}

	var after []domain.SellOutFact
	for _, f := range parsed {
		if opts.TotalPolicy == CompetitorTotalBranchSum && isUnallocatedStoreID(f.StoreID) {
			continue
		}
		f.IngestionBatchID = servingBatch
		f.SourceFilename = entry.FileName
		f.IngestedAt = before.IngestedAt
		after = append(after, f)
	}
	rep.DuplicatesMerged = res.CompetitorLinesMerged
	buildCompetitorReplayReport(rep, before, after)

	if !execute {
		return rep, nil
	}
	if !rep.OK() {
		return rep, fmt.Errorf("refusing to execute: %d safety check(s) failed", len(rep.Problems))
	}
	if before.IngestedAt.IsZero() {
		return rep, fmt.Errorf("refusing to execute: the archive has no stored competitor rows to replace")
	}
	meta := bqsink.Meta{TenantID: tenantID, BatchID: servingBatch, ArchiveID: entry.ID, SourceFile: entry.FileName}
	wres := replayer.ReplaceArchiveCompetitors(ctx, meta, after, before.IngestedAt)
	rep.Executed = true
	if wres != nil {
		rep.SinkStatus, rep.RowsWritten = wres.Status, wres.RowsWritten
	}
	if wres == nil || wres.Failed() {
		msg := "nil result"
		if wres != nil {
			msg = wres.Error
		}
		return rep, fmt.Errorf("competitor replace failed: %s", msg)
	}
	p.noteSellOutWritten(ctx, tenantID, wres)
	return rep, nil
}
