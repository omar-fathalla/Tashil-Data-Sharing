package ingestion

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
)

// competitorReplaySink is an in-memory sink: it records what the replay would write and fails the test
// on any other write path.
type competitorReplaySink struct {
	bqsink.Noop
	t          *testing.T
	info       *bqsink.CompetitorArchiveInfo
	replaced   int
	lastMeta   bqsink.Meta
	lastFacts  []domain.SellOutFact
	lastIngest time.Time
}

func (s *competitorReplaySink) Enabled() bool { return true }

func (s *competitorReplaySink) WriteSellOut(context.Context, bqsink.Meta, []domain.SellOutFact, bqsink.SellOutMode) *bqsink.Result {
	s.t.Error("the competitor replay must never run the normal Sell-Out write path")
	return &bqsink.Result{Status: bqsink.StatusFailed}
}

func (s *competitorReplaySink) CompetitorArchiveInfo(context.Context, string, string) (*bqsink.CompetitorArchiveInfo, error) {
	return s.info, nil
}

func (s *competitorReplaySink) ReplaceArchiveCompetitors(_ context.Context, meta bqsink.Meta, facts []domain.SellOutFact, at time.Time) *bqsink.Result {
	s.replaced++
	s.lastMeta, s.lastFacts, s.lastIngest = meta, append([]domain.SellOutFact{}, facts...), at
	return &bqsink.Result{Status: bqsink.StatusOK, Table: bqsink.TableSellOut, RowsWritten: len(facts)}
}

func replayWorkbook(t *testing.T) []byte {
	t.Helper()
	header := []string{
		"المجموعة", "المورد", "الباركود", "الصنف",
		" سموحة", " ستانلى", " جاردينيا", "الاجمالى", "MONTH",
		"كمية سموحة", "كمية ستانلى", "كمية جاردينيا", "اجمالى كميات", "YEAR",
	}
	rows := [][]string{
		header,
		{"منعمات", "ادكو (1)", "6223000000011", "منتج مثال", "10", "10", "10", "30", "JAN", "1", "1", "1", "3", "2026"},
		{"منعمات", "مثال مورد أ", "6223000000101", "صنف مثال أ", "100", "50", "0", "170", "JAN", "10", "5", "0", "15", "2026"},
		{"منعمات", "مثال مورد أ", "6223000000101", "", "20", "0", "7", "27", "JAN", "2", "0", "1", "3", "2026"},
		{"منعمات", "مثال مورد ب", "6223000000102", "صنف مثال ب", "80", "-10", "30", "100", "JAN", "8", "-1", "3", "10", "2026"},
	}
	raw, err := gemini.BuildSampleXLSX(rows)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// legacyBefore mimics the stored chain-level rows: the same chain x month revenue and units on one row per product.
func legacyBefore(t *testing.T, p *Processor, name string, raw []byte, ingestedAt time.Time) *bqsink.CompetitorArchiveInfo {
	t.Helper()
	res, err := p.ProcessUploadWithDryRun(WithPreviewOnly(gemini.WithReplay(context.Background())), "tenant-adeco", name, raw, true, "fathalla")
	if err != nil {
		t.Fatal(err)
	}
	info := &bqsink.CompetitorArchiveInfo{BatchIDs: []string{"batch_orig"}, ServingBatchIDs: []string{"batch_orig"}, WriteModes: []string{"replace_periods"}, IngestedAt: ingestedAt, OwnRows: 3}
	for k, a := range aggregateCompetitorFacts(res.PreviewFacts) {
		info.Months = append(info.Months, bqsink.CompetitorMonthStat{
			Chain: k[0], Month: k[1], Rows: 2, Revenue: round2(a.rev), UnallocatedRevenue: round2(a.unalloc), Units: a.units, AvgStores: 1,
		})
	}
	if len(info.Months) == 0 {
		t.Fatal("the synthetic workbook must produce competitor facts")
	}
	return info
}

func newReplayFixture(t *testing.T) (*Processor, *competitorReplaySink, *bigquery.Client, string, []byte) {
	t.Helper()
	bq := bigquery.NewClient("", "", true)
	p := NewProcessor(gemini.NewAgent("", "", true), bq, firestore.NewClient("", true)).WithArchiveDir(t.TempDir())
	raw := replayWorkbook(t)
	entry := p.SaveArchivedFile("tenant-adeco", "batch_orig", "competitors-synthetic.xlsx", raw, "fathalla", "2026", "01", 5, 1, 1)
	sink := &competitorReplaySink{t: t}
	p.WithSink(sink)
	return p, sink, bq, entry.ID, raw
}

func TestReplaySellOutCompetitorsDryRunNeverWrites(t *testing.T) {
	p, sink, bq, archiveID, raw := newReplayFixture(t)
	sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, time.Date(2026, 2, 1, 8, 0, 0, 0, time.UTC))
	seeded, _, _ := bq.GetSellOutRecords(context.Background(), "tenant-adeco", bigquery.RecordFilter{Limit: 1000})

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
	if err != nil {
		t.Fatal(err)
	}
	if !rep.OK() || rep.Executed || sink.replaced != 0 {
		t.Fatalf("dry run must pass and write nothing: %+v replaced=%d", rep, sink.replaced)
	}
	if rep.AfterRows <= rep.BeforeRows || rep.AfterRows != 7 || rep.OwnRowsUntouched != 3 || rep.DuplicatesMerged != 1 {
		t.Fatalf("branch rows replace the chain rows (7 after): %+v", rep)
	}
	if recs, _, _ := bq.GetSellOutRecords(context.Background(), "tenant-adeco", bigquery.RecordFilter{Limit: 1000}); len(recs) != len(seeded) {
		t.Fatalf("a preview-only parse must not touch the dataset: %d rows, was %d", len(recs), len(seeded))
	}
	for _, r := range seeded {
		if strings.Contains(r.SourceFilename, "competitors-synthetic") || r.Supplier == "مثال مورد أ" {
			t.Fatalf("the synthetic workbook leaked into the dataset: %+v", r)
		}
	}
	out := FormatSellOutCompetitorReplayDryRun(rep)
	if !strings.Contains(out, "checks: OK") || !strings.Contains(out, "dry run: nothing was written") {
		t.Fatalf("dry run print:\n%s", out)
	}
}

func TestReplaySellOutCompetitorsRefusesWithoutArchiveOrOnDrift(t *testing.T) {
	p, sink, _, archiveID, raw := newReplayFixture(t)
	if _, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", "", true); err == nil || !strings.Contains(err.Error(), "archive id is required") {
		t.Fatalf("a blind replay must be refused: %v", err)
	}

	sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, time.Date(2026, 2, 1, 8, 0, 0, 0, time.UTC))
	sink.info.Months[0].Revenue += 1
	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
	if err != nil || rep.OK() || !strings.Contains(strings.Join(rep.Problems, "|"), "revenue differs") {
		t.Fatalf("a revenue drift must fail the dry run: %+v %v", rep, err)
	}
	if _, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true); err == nil || sink.replaced != 0 {
		t.Fatalf("-execute must be refused when a check failed (err=%v, replaced=%d)", err, sink.replaced)
	}

	sink.info.Months[0].Revenue -= 1
	sink.info.BatchIDs = []string{"some_other_batch"}
	if rep, _ := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false); rep.OK() {
		t.Fatalf("stored rows of a different batch must fail the checks: %+v", rep)
	}
}

func TestReplaySellOutCompetitorsExecuteWritesOnlyBranchCompetitorRows(t *testing.T) {
	p, sink, _, archiveID, raw := newReplayFixture(t)
	at := time.Date(2026, 2, 1, 8, 0, 0, 0, time.UTC)
	sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, at)

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true)
	if err != nil {
		t.Fatal(err)
	}
	if !rep.Executed || sink.replaced != 1 || rep.RowsWritten != 7 {
		t.Fatalf("execute: %+v replaced=%d", rep, sink.replaced)
	}
	if sink.lastMeta.ArchiveID != archiveID || sink.lastMeta.BatchID != "batch_orig" || !sink.lastIngest.Equal(at) {
		t.Fatalf("the archive identity and ingested_at must be kept: %+v %v", sink.lastMeta, sink.lastIngest)
	}
	ids := map[string]bool{}
	stores := map[string]bool{}
	for _, f := range sink.lastFacts {
		if f.IsOwnBrand || strings.TrimSpace(f.Supplier) == "" {
			t.Fatalf("an own-brand row reached the replace: %+v", f)
		}
		if f.CompetitorScope != domain.CompetitorScopeBranch || f.IngestionBatchID != "batch_orig" {
			t.Fatalf("replayed row = %+v", f)
		}
		ids[f.RecordID] = true
		stores[f.StoreID] = true
	}
	if len(ids) != len(sink.lastFacts) || len(stores) < 4 {
		t.Fatalf("record ids unique and every branch present: ids=%d facts=%d stores=%v", len(ids), len(sink.lastFacts), stores)
	}

	empty := &competitorReplaySink{t: t, info: &bqsink.CompetitorArchiveInfo{BatchIDs: []string{"batch_orig"}, ServingBatchIDs: []string{"batch_orig"}}}
	p.WithSink(empty)
	if _, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true); err == nil || empty.replaced != 0 {
		t.Fatalf("an archive with no stored competitor rows must not be replayed: %v", err)
	}
}

func TestReplaySellOutCompetitorsNeedsAnEnabledReplayerSink(t *testing.T) {
	p := NewProcessor(gemini.NewAgent("", "", true), bigquery.NewClient("", "", true), firestore.NewClient("", true))
	if _, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", "arch_x", false); err == nil {
		t.Fatal("a processor without the BigQuery sink must refuse")
	}
}

func TestUploadStoresCompetitorRowsPerBranchAndKeepsBranchReturns(t *testing.T) {
	bq := bigquery.NewClient("", "", true)
	p := NewProcessor(gemini.NewAgent("", "", true), bq, firestore.NewClient("", true)).WithArchiveDir(t.TempDir())
	const tenant = "tenant-tds10-group-gate"
	preview, err := p.ProcessUploadWithDryRun(context.Background(), tenant, "competitors-synthetic.xlsx", replayWorkbook(t), true, "fathalla")
	if err != nil {
		t.Fatal(err)
	}
	res, err := p.CommitStagedUpload(context.Background(), tenant, preview.BatchID, "fathalla")
	if err != nil {
		t.Fatal(err)
	}
	if res == nil {
		t.Fatal("commit returned no result")
	}
	recs, _, err := bq.GetSellOutRecords(context.Background(), tenant, bigquery.RecordFilter{Supplier: "all_market", Limit: 1000})
	if err != nil {
		t.Fatal(err)
	}
	var comp []domain.SellOutFact
	for _, r := range recs {
		if domain.IsCompetitorFact(r) {
			comp = append(comp, r)
		}
	}
	if len(comp) != 7 {
		t.Fatalf("expected 7 competitor rows (A: 3 branches + gap, B: 3 branches), got %d", len(comp))
	}
	var bRev float64
	sawReturn := false
	for _, r := range comp {
		if r.CompetitorScope != domain.CompetitorScopeBranch {
			t.Fatalf("every new competitor row is branch-scoped: %+v", r)
		}
		if r.Supplier == "مثال مورد ب" {
			bRev += r.NetRevenue
			if r.NetRevenue < 0 {
				sawReturn = true
			}
		}
	}
	if !sawReturn || bRev != 100 {
		t.Fatalf("a branch return is kept so the product-month total stays exact: return=%v total=%.2f", sawReturn, bRev)
	}
}

func TestCompetitorGroupGateJudgesTheProductMonth(t *testing.T) {
	mk := func(store string, qty int, rev float64) domain.NormalizedRecord {
		return domain.NormalizedRecord{Supplier: "مثال مورد", Barcode: "6223000000101", TransactionDate: "2026-01-31",
			RawStoreName: store, QuantitySold: qty, NetRevenue: rev, CompetitorScope: domain.CompetitorScopeBranch}
	}
	groups := competitorBranchGroups([]domain.NormalizedRecord{mk("سموحة", 5, 50), mk("ستانلى", -1, -10), mk("غير موزع على فرع", 0, 7)})
	g := groups.of(mk("ستانلى", -1, -10))
	if g == nil || g.rev != 40 || g.qty != 4 {
		t.Fatalf("named branches sum to the product-month, the unallocated gap is judged separately: %+v", g)
	}
	if groups.of(mk("غير موزع على فرع", 0, 7)) != nil {
		t.Fatal("the unallocated row is not part of the group")
	}
	legacy := mk("سموحة", 5, 50)
	legacy.CompetitorScope = ""
	if groups.of(legacy) != nil || competitorScopeOf(legacy) != "" {
		t.Fatal("a legacy competitor row is never grouped")
	}
	own := mk("سموحة", 5, 50)
	own.IsOwnBrand = true
	if competitorScopeOf(own) != "" {
		t.Fatal("own-brand rows carry no competitor scope")
	}
}
