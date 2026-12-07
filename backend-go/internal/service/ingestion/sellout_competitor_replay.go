package ingestion

import (
	"context"
	"fmt"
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

// CompetitorReplayMonth compares one chain x month of an archive's competitor rows BEFORE (stored) and
// AFTER (re-parsed with the current parser).
type CompetitorReplayMonth struct {
	Chain           string  `json:"chain"`
	Month           string  `json:"month"`
	BeforeRows      int     `json:"before_rows"`
	BeforeRevenue   float64 `json:"before_revenue"`
	BeforeUnits     float64 `json:"before_units"`
	BeforeAvgStores float64 `json:"before_avg_stores_per_sku"`
	AfterRows       int     `json:"after_rows"`
	AfterRevenue    float64 `json:"after_revenue"`
	AfterUnits      float64 `json:"after_units"`
	AfterAvgStores  float64 `json:"after_avg_stores_per_sku"`
	RowDelta        int     `json:"row_delta"`
}

// SellOutCompetitorReplayReport is the dry-run (and execute) report of the scoped competitor re-ingest.
type SellOutCompetitorReplayReport struct {
	TenantID  string `json:"tenant_id"`
	ArchiveID string `json:"archive_id"`
	FileName  string `json:"file_name"`
	BatchID   string `json:"batch_id"`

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
	units     float64
	skuStores map[string]map[string]bool
}

func (a *competitorMonthAcc) add(f domain.SellOutFact) {
	a.rows++
	a.rev += f.NetRevenue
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
		}
		if a := afterBy[k]; a != nil {
			row.AfterRows, row.AfterRevenue, row.AfterUnits, row.AfterAvgStores = a.rows, round2(a.rev), a.units, a.avgStores()
		}
		row.RowDelta = row.AfterRows - row.BeforeRows
		rep.BeforeRows += row.BeforeRows
		rep.AfterRows += row.AfterRows
		rep.Months = append(rep.Months, row)
		if math.Abs(row.AfterRevenue-row.BeforeRevenue) > competitorReplayRevenueTolerance {
			rep.Problems = append(rep.Problems, fmt.Sprintf("%s %s: revenue differs (before %.2f, after %.2f)",
				row.Chain, row.Month, row.BeforeRevenue, row.AfterRevenue))
		}
		if math.Abs(row.AfterUnits-row.BeforeUnits) > competitorReplayUnitsTolerance {
			rep.Problems = append(rep.Problems, fmt.Sprintf("%s %s: units differ (before %.0f, after %.0f)",
				row.Chain, row.Month, row.BeforeUnits, row.AfterUnits))
		}
	}
	rep.Problems = append(rep.Problems, competitorFactProblems(after)...)
}

func round2(v float64) float64 { return math.Round(v*100) / 100 }

// FormatSellOutCompetitorReplayDryRun prints the per chain x month BEFORE / AFTER table.
func FormatSellOutCompetitorReplayDryRun(rep *SellOutCompetitorReplayReport) string {
	if rep == nil {
		return ""
	}
	var b strings.Builder
	fmt.Fprintf(&b, "sell-out competitor replay tenant=%s archive=%s file=%q batch=%s\n",
		rep.TenantID, rep.ArchiveID, rep.FileName, rep.BatchID)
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
	fmt.Fprintf(&b, "duplicate competitor lines merged by the parser: %d\n", rep.DuplicatesMerged)
	fmt.Fprintf(&b, "own-brand rows of this archive (never read back, rewritten or deleted): %d\n", rep.OwnRowsUntouched)
	if len(rep.Problems) == 0 {
		b.WriteString("checks: OK (every chain x month keeps revenue and units, no duplicate record_id, no empty store id)\n")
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
//   - the write keeps the archive's batch_id, archive_id, source_file, write_mode=replace_periods and
//     its original ingested_at, so the read view's winning batch per chain x month cannot change;
//   - the dry run (execute=false) never writes. -execute is refused when a safety check failed.
func (p *Processor) ReplaySellOutCompetitors(ctx context.Context, tenantID, archiveID string, execute bool) (*SellOutCompetitorReplayReport, error) {
	archiveID = strings.TrimSpace(archiveID)
	if archiveID == "" {
		return nil, fmt.Errorf("archive id is required for the competitor replay (refusing blind rewrite)")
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
	rep := &SellOutCompetitorReplayReport{TenantID: tenantID, ArchiveID: archiveID, FileName: entry.FileName, BatchID: entry.BatchID}
	if strings.TrimSpace(entry.BatchID) == "" {
		return nil, fmt.Errorf("archive %s has no batch id: refusing to replay", archiveID)
	}

	before, err := replayer.CompetitorArchiveInfo(ctx, tenantID, archiveID)
	if err != nil {
		return nil, fmt.Errorf("read BEFORE state: %w", err)
	}
	rep.OwnRowsUntouched = before.OwnRows
	if len(before.BatchIDs) > 1 || (len(before.BatchIDs) == 1 && before.BatchIDs[0] != entry.BatchID) {
		rep.Problems = append(rep.Problems, fmt.Sprintf("stored competitor rows of this archive carry batch id(s) %v, not the archive's %s", before.BatchIDs, entry.BatchID))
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
	var after []domain.SellOutFact
	for _, f := range res.PreviewFacts {
		if !domain.IsCompetitorFact(f) {
			continue
		}
		f.IngestionBatchID = entry.BatchID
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
	meta := bqsink.Meta{TenantID: tenantID, BatchID: entry.BatchID, ArchiveID: entry.ID, SourceFile: entry.FileName}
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
