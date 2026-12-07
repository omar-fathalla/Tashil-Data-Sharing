package ingestion

import (
	"context"
	"math"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
)

var replayAt = time.Date(2026, 2, 1, 8, 0, 0, 0, time.UTC)

// A restart rewrites the batch id in the archive's metadata file; BigQuery keeps the original one.
func TestReplayUsesTheBigQueryBatchNotTheArchiveMetadataBatch(t *testing.T) {
	p, sink, _, archiveID, raw := newReplayFixture(t) // metadata batch: batch_orig
	sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, replayAt)
	const bqBatch = "batch_20260105090000_bq"
	sink.info.BatchIDs = []string{bqBatch}
	sink.info.ServingBatchIDs = []string{bqBatch}

	dry, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
	if err != nil || !dry.OK() {
		t.Fatalf("a metadata batch that differs from the BigQuery one must not fail the dry run: %+v %v", dry, err)
	}
	if dry.BatchID != bqBatch || dry.MetadataBatchID != "batch_orig" {
		t.Fatalf("report batch ids: %+v", dry)
	}
	out := FormatSellOutCompetitorReplayDryRun(dry)
	if !strings.Contains(out, "batch="+bqBatch) || !strings.Contains(out, "differs from the one stored in BigQuery") {
		t.Fatalf("the dry run must show the batch id it will use and the mismatch:\n%s", out)
	}

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true)
	if err != nil || !rep.Executed || sink.replaced != 1 {
		t.Fatalf("execute: %+v %v replaced=%d", rep, err, sink.replaced)
	}
	if sink.lastMeta.BatchID != bqBatch || !sink.lastIngest.Equal(replayAt) {
		t.Fatalf("the write must carry the BigQuery batch and the original ingested_at: %+v %v", sink.lastMeta, sink.lastIngest)
	}
	if len(sink.lastFacts) == 0 {
		t.Fatal("nothing was written")
	}
	for _, f := range sink.lastFacts {
		if f.IngestionBatchID != bqBatch {
			t.Fatalf("a replayed row carries batch %q, want the BigQuery batch %q", f.IngestionBatchID, bqBatch)
		}
		if f.IngestionBatchID == "batch_orig" {
			t.Fatalf("a replayed row carries the metadata batch id: %+v", f)
		}
		if !f.IngestedAt.Equal(replayAt) {
			t.Fatalf("a replayed row lost the original ingested_at: %v", f.IngestedAt)
		}
	}
}

func TestReplayRefusesWhenBigQueryHoldsNoSingleBatch(t *testing.T) {
	cases := map[string][]string{
		"more than one batch": {"batch_a", "batch_b"},
		"no batch":            nil,
		"empty batch id":      {""},
	}
	for name, serving := range cases {
		t.Run(name, func(t *testing.T) {
			p, sink, _, archiveID, raw := newReplayFixture(t)
			sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, replayAt)
			sink.info.ServingBatchIDs = serving

			rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
			if err != nil || rep.OK() {
				t.Fatalf("the dry run must fail the checks: %+v %v", rep, err)
			}
			if _, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true); err == nil || sink.replaced != 0 {
				t.Fatalf("-execute must be refused (err=%v replaced=%d)", err, sink.replaced)
			}
		})
	}
}

func TestReplayRefusesCompetitorRowsOutsideTheServingBatch(t *testing.T) {
	p, sink, _, archiveID, raw := newReplayFixture(t)
	sink.info = legacyBefore(t, p, "competitors-synthetic.xlsx", raw, replayAt)
	sink.info.ServingBatchIDs = []string{"batch_serving"}
	sink.info.BatchIDs = []string{"batch_serving", "batch_stray"}

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
	if err != nil || rep.OK() || !strings.Contains(strings.Join(rep.Problems, "|"), "batch_stray") {
		t.Fatalf("a competitor row in another batch must fail the checks: %+v %v", rep, err)
	}
}

// gapWorkbook has two competitor products whose branch columns do not add up to the sheet total:
//   - supplier A: branches 500 + 500 + 400 = 1400, sheet total 552 (branch sum exceeds the total by 848);
//   - supplier B: branches 60 + 40 + 0 = 100, sheet total 130 (branch sum is short by 30);
//   - supplier C: branches add up to the total.
func gapWorkbook(t *testing.T) []byte {
	t.Helper()
	header := []string{
		"المجموعة", "المورد", "الباركود", "الصنف",
		" سموحة", " ستانلى", " جاردينيا", "الاجمالى", "MONTH",
		"كمية سموحة", "كمية ستانلى", "كمية جاردينيا", "اجمالى كميات", "YEAR",
	}
	raw, err := gemini.BuildSampleXLSX([][]string{
		header,
		{"منعمات", "ادكو (1)", "6223000000011", "منتج مثال", "10", "10", "10", "30", "OCT", "1", "1", "1", "3", "2026"},
		{"منعمات", "مثال مورد أ", "6223000000101", "صنف مثال أ", "500", "500", "400", "552", "OCT", "10", "5", "4", "19", "2026"},
		{"منعمات", "مثال مورد ب", "6223000000102", "صنف مثال ب", "60", "40", "0", "130", "OCT", "6", "4", "0", "10", "2026"},
		{"منعمات", "مثال مورد ج", "6223000000103", "صنف مثال ج", "10", "20", "30", "60", "OCT", "1", "2", "3", "6", "2026"},
	})
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

func newGapFixture(t *testing.T) (*Processor, *competitorReplaySink, string, []byte) {
	t.Helper()
	bq := bigquery.NewClient("", "", true)
	p := NewProcessor(gemini.NewAgent("", "", true), bq, firestore.NewClient("", true)).WithArchiveDir(t.TempDir())
	raw := gapWorkbook(t)
	entry := p.SaveArchivedFile("tenant-adeco", "batch_orig", "competitors-gap.xlsx", raw, "fathalla", "2026", "10", 4, 1, 1)
	sink := &competitorReplaySink{t: t}
	p.WithSink(sink)
	return p, sink, entry.ID, raw
}

func factsRevenue(facts []domain.SellOutFact, supplier string) (named, unalloc float64) {
	for _, f := range facts {
		if f.Supplier != supplier {
			continue
		}
		if isUnallocatedStoreID(f.StoreID) {
			unalloc += f.NetRevenue
		} else {
			named += f.NetRevenue
		}
	}
	return math.Round(named*100) / 100, math.Round(unalloc*100) / 100
}

func TestReplayDefaultKeepsTheSheetTotalAndLogsEveryGapProduct(t *testing.T) {
	p, sink, archiveID, raw := newGapFixture(t)
	sink.info = legacyBefore(t, p, "competitors-gap.xlsx", raw, replayAt)

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, true)
	if err != nil || !rep.OK() || !rep.Executed {
		t.Fatalf("execute: %+v %v", rep, err)
	}
	if rep.TotalPolicy != CompetitorTotalSheet {
		t.Fatalf("the default policy must be sheet_total, got %q", rep.TotalPolicy)
	}
	for sup, want := range map[string]float64{"مثال مورد أ": 552, "مثال مورد ب": 130, "مثال مورد ج": 60} {
		named, gap := factsRevenue(sink.lastFacts, sup)
		if math.Abs(named+gap-want) > 0.001 {
			t.Errorf("%s: chain total %.2f, sheet total %.2f", sup, named+gap, want)
		}
	}
	if named, gap := factsRevenue(sink.lastFacts, "مثال مورد أ"); named != 1400 || gap != -848 {
		t.Errorf("supplier A: branches %.2f gap %.2f, want 1400 and -848", named, gap)
	}

	if len(rep.GapProducts) != 2 {
		t.Fatalf("both products whose branches differ from the sheet total are logged, not the matching one: %+v", rep.GapProducts)
	}
	byBarcode := map[string]CompetitorGapProduct{}
	for _, g := range rep.GapProducts {
		byBarcode[g.Barcode] = g
	}
	if a := byBarcode["6223000000101"]; a.Gap != -848 || a.BranchSum != 1400 || a.SheetTotal != 552 || a.Month != "2026-10" || a.Supplier != "مثال مورد أ" {
		t.Errorf("product A gap: %+v", a)
	}
	if b := byBarcode["6223000000102"]; b.Gap != 30 || b.BranchSum != 100 || b.SheetTotal != 130 {
		t.Errorf("product B gap: %+v", b)
	}
	out := FormatSellOutCompetitorReplayDryRun(rep)
	if !strings.Contains(out, "competitor total policy: sheet_total") || !strings.Contains(out, "gap=-848.00") ||
		!strings.Contains(out, "products whose branch columns differ from the sheet total: 2 (gap -818.00)") {
		t.Fatalf("the report must list every gap product:\n%s", out)
	}
}

func TestReplayBranchSumPolicyWritesNoGapRows(t *testing.T) {
	p, sink, archiveID, raw := newGapFixture(t)
	sink.info = legacyBefore(t, p, "competitors-gap.xlsx", raw, replayAt)

	rep, err := p.ReplaySellOutCompetitorsWithOptions(context.Background(), "tenant-adeco", archiveID, true,
		SellOutCompetitorReplayOptions{TotalPolicy: CompetitorTotalBranchSum})
	if err != nil || !rep.OK() || !rep.Executed {
		t.Fatalf("execute: %+v %v", rep, err)
	}
	for _, f := range sink.lastFacts {
		if isUnallocatedStoreID(f.StoreID) {
			t.Fatalf("branch_sum must not write a gap row: %+v", f)
		}
	}
	if named, gap := factsRevenue(sink.lastFacts, "مثال مورد أ"); named != 1400 || gap != 0 {
		t.Errorf("supplier A under branch_sum: %.2f / %.2f", named, gap)
	}
	if len(rep.GapProducts) != 2 {
		t.Errorf("gap products are logged under either policy: %+v", rep.GapProducts)
	}
	if len(rep.Notes) == 0 {
		t.Error("dropping stored gap rows must be visible as a note")
	}

	if _, err := p.ReplaySellOutCompetitorsWithOptions(context.Background(), "tenant-adeco", archiveID, false,
		SellOutCompetitorReplayOptions{TotalPolicy: "bogus"}); err == nil {
		t.Error("an unknown policy must be refused")
	}
}

// Stored rows written before the gap rows existed carry the branch sum only: the booked gap is the one
// allowed difference, and it is reported. A moved branch figure still fails.
func TestReplayStoredRowsWithoutGapRowsOnlyDifferByTheBookedGap(t *testing.T) {
	p, sink, archiveID, raw := newGapFixture(t)
	sink.info = legacyBefore(t, p, "competitors-gap.xlsx", raw, replayAt)
	for i := range sink.info.Months {
		sink.info.Months[i].Revenue -= sink.info.Months[i].UnallocatedRevenue
		sink.info.Months[i].UnallocatedRevenue = 0
	}

	rep, err := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false)
	if err != nil || !rep.OK() {
		t.Fatalf("a difference that is exactly the booked gap rows is allowed: %+v %v", rep, err)
	}
	if len(rep.Notes) == 0 || !strings.Contains(strings.Join(rep.Notes, "|"), "unallocated gap rows change") {
		t.Fatalf("the reconciled difference must be reported: %+v", rep.Notes)
	}

	sink.info.Months[0].Revenue += 5
	if rep, _ := p.ReplaySellOutCompetitors(context.Background(), "tenant-adeco", archiveID, false); rep.OK() {
		t.Fatalf("a moved branch figure must still fail: %+v", rep)
	}
}

func TestParseCompetitorTotalPolicy(t *testing.T) {
	for in, want := range map[string]CompetitorTotalPolicy{
		"": CompetitorTotalSheet, "sheet_total": CompetitorTotalSheet, "Sheet-Total": CompetitorTotalSheet,
		"branch_sum": CompetitorTotalBranchSum, " branch-sum ": CompetitorTotalBranchSum,
	} {
		if got, err := ParseCompetitorTotalPolicy(in); err != nil || got != want {
			t.Errorf("%q -> %q, %v", in, got, err)
		}
	}
	if _, err := ParseCompetitorTotalPolicy("both"); err == nil {
		t.Error("an unknown value must be refused")
	}
}
