package gemini

import (
	"fmt"
	"math"
	"sort"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// competitorWideHeader is the synthetic wide layout: three branch value columns, the file total, the
// month column, three branch quantity columns, the quantity total and the year.
var competitorWideHeader = []string{
	"المجموعة", "المورد", "الباركود", "الصنف",
	" سموحة", " ستانلى", " جاردينيا", "الاجمالى", "MONTH",
	"كمية سموحة", "كمية ستانلى", "كمية جاردينيا", "اجمالى كميات", "YEAR",
}

const (
	supplierA = "مثال مورد أ"
	supplierB = "مثال مورد ب"
	barcodeA  = "6223000000101"
	barcodeB  = "6223000000102"
)

// competitorWideRows is one month of the fixture:
//   - A: two lines of the same product (the second one has no SKU name); branch cells 100/50/0 then
//     20/0/7 and a first line whose file total leaves a 20 gap (unallocated);
//   - B: a negative branch cell (a return) and no gap;
//   - an own-brand row.
func competitorWideRows(month string) [][]string {
	return [][]string{
		competitorWideHeader,
		{"منعمات", "ادكو (1)", "6223000000011", "منتج مثال", "10", "10", "10", "30", month, "1", "1", "1", "3", "2026"},
		{"منعمات", supplierA, barcodeA, "صنف مثال أ", "100", "50", "0", "170", month, "10", "5", "0", "15", "2026"},
		{"منعمات", supplierA, barcodeA, "", "20", "0", "7", "27", month, "2", "0", "1", "3", "2026"},
		{"منعمات", supplierB, barcodeB, "صنف مثال ب", "80", "-10", "30", "100", month, "8", "-1", "3", "10", "2026"},
	}
}

func competitorRows(p *domain.NormalizedRetailIngestionPayload, month string) []domain.NormalizedRecord {
	var out []domain.NormalizedRecord
	for _, r := range p.NormalizedRecords {
		if r.IsOwnBrand || strings.TrimSpace(r.Supplier) == "" {
			continue
		}
		if month != "" && !strings.HasPrefix(r.TransactionDate, month) {
			continue
		}
		out = append(out, r)
	}
	return out
}

func sumBy(rows []domain.NormalizedRecord, supplier string, named bool) (rev float64, qty int) {
	for _, r := range rows {
		if r.Supplier != supplier || IsUnallocatedBranchName(r.RawStoreName) == named {
			continue
		}
		rev += r.NetRevenue
		qty += r.QuantitySold
	}
	return math.Round(rev*100) / 100, qty
}

func TestCompetitorRowsAreEmittedPerBranch(t *testing.T) {
	x, err := BuildSampleXLSX(competitorWideRows("JAN"))
	if err != nil {
		t.Fatal(err)
	}
	p, ok := parseFullTabularPayload("synthetic-branch.xlsx", x)
	if !ok || p == nil {
		t.Fatal("expected a wide parse")
	}
	comp := competitorRows(p, "")

	// A: three branches (the duplicate line is folded into the first) + unallocated; B: three branches.
	byKey := map[string]int{}
	for _, r := range comp {
		if r.CompetitorScope != domain.CompetitorScopeBranch {
			t.Errorf("competitor row without branch scope: %+v", r)
		}
		if r.IsOwnBrand {
			t.Errorf("competitor row marked own brand: %+v", r)
		}
		key := r.Supplier + "|" + r.Barcode + "|" + r.ResolvedStoreID + "|" + r.TransactionDate
		byKey[key]++
		if byKey[key] > 1 {
			t.Errorf("duplicate record key %s", key)
		}
	}
	if len(comp) != 7 {
		t.Fatalf("want 7 competitor rows (A: 3 branches + unallocated, B: 3 branches), got %d: %+v", len(comp), comp)
	}

	// Per-branch sums equal what the legacy single row held (named cells of both lines of A).
	if rev, qty := sumBy(comp, supplierA, true); rev != 177 || qty != 18 {
		t.Errorf("A named sum = %.2f / %d, want 177 / 18", rev, qty)
	}
	if rev, qty := sumBy(comp, supplierB, true); rev != 100 || qty != 10 {
		t.Errorf("B named sum (incl. the negative cell) = %.2f / %d, want 100 / 10", rev, qty)
	}
	// The unallocated gap row is kept as before: A's first line leaves 170-150 = 20, qty 0.
	var unalloc []domain.NormalizedRecord
	for _, r := range comp {
		if IsUnallocatedBranchName(r.RawStoreName) {
			unalloc = append(unalloc, r)
		}
	}
	if len(unalloc) != 1 || unalloc[0].NetRevenue != 20 || unalloc[0].QuantitySold != 0 || unalloc[0].UnitPrice != 0 ||
		unalloc[0].CompetitorScope != domain.CompetitorScopeBranch {
		t.Errorf("unallocated row = %+v", unalloc)
	}

	// Duplicate pair: merged before emitting, first non-empty SKU name kept, merge counted.
	if p.CompetitorLinesMerged != 1 {
		t.Errorf("CompetitorLinesMerged = %d, want 1", p.CompetitorLinesMerged)
	}
	for _, r := range comp {
		if r.Supplier == supplierA && r.SKUName != "صنف مثال أ" {
			t.Errorf("merged line lost its SKU name: %+v", r)
		}
	}

	// Branch rows carry their own unit price and the chain-level reference price.
	for _, r := range comp {
		if IsUnallocatedBranchName(r.RawStoreName) {
			continue
		}
		if r.QuantitySold != 0 && r.UnitPrice <= 0 {
			t.Errorf("branch row without unit price: %+v", r)
		}
		if r.RecommendedPrice <= 0 {
			t.Errorf("branch row without the chain reference price: %+v", r)
		}
	}

	// Own-brand rows are untouched by the competitor path.
	for _, r := range p.NormalizedRecords {
		if r.IsOwnBrand && r.CompetitorScope != "" {
			t.Errorf("own-brand row carries a competitor scope: %+v", r)
		}
	}
}

func TestCompetitorChainTotalsMatchTheSheet(t *testing.T) {
	x, err := BuildSampleXLSX(competitorWideRows("JAN"))
	if err != nil {
		t.Fatal(err)
	}
	p, ok := parseFullTabularPayload("synthetic-totals.xlsx", x)
	if !ok {
		t.Fatal("expected a wide parse")
	}
	comp := competitorRows(p, "")
	var rev float64
	var qty int
	for _, r := range comp {
		rev += r.NetRevenue
		qty += r.QuantitySold
	}
	// الاجمالى of the three competitor lines: 170 + 27 + 100; quantities are the branch cells (18 + 10).
	if math.Round(rev*100)/100 != 297 || qty != 28 {
		t.Fatalf("competitor chain total = %.2f / %d, want 297 / 28 (the file totals)", rev, qty)
	}
}

func TestCompetitorRowsCentExactWhenBranchCellsHaveFractions(t *testing.T) {
	rows := [][]string{
		competitorWideHeader,
		{"منعمات", supplierA, barcodeA, "صنف مثال أ", "10.005", "10.005", "10.005", "30.015", "JAN", "1", "1", "1", "3", "2026"},
	}
	x, err := BuildSampleXLSX(rows)
	if err != nil {
		t.Fatal(err)
	}
	p, ok := parseFullTabularPayload("synthetic-cents.xlsx", x)
	if !ok {
		t.Fatal("expected a wide parse")
	}
	var rev float64
	for _, r := range competitorRows(p, "") {
		rev += r.NetRevenue
	}
	if math.Round(rev*100)/100 != 30.02 && math.Round(rev*100)/100 != 30.01 {
		t.Fatalf("per-branch rounding drifted from the line total: %.4f", rev)
	}
	want := math.Round(30.015*100) / 100
	if math.Abs(rev-want) > 0.0051 {
		t.Fatalf("sum of branch rows %.4f vs round2(line total) %.2f", rev, want)
	}
}

func recordShape(rows []domain.NormalizedRecord) []string {
	out := make([]string, 0, len(rows))
	for _, r := range rows {
		out = append(out, fmt.Sprintf("%s|%s|%s|%.2f|%d|%.2f|%.2f|%s|%s",
			r.Supplier, r.Barcode, r.ResolvedStoreID, r.NetRevenue, r.QuantitySold, r.UnitPrice, r.RecommendedPrice, r.CompetitorScope, r.SKUName))
	}
	sort.Strings(out)
	return out
}

// TestCompetitorRowsParityAcrossSheets runs the same month data as the first (primary) sheet and as a
// following sheet of one workbook: both go through emitCompetitorBranchRows and must emit the same
// competitor rows, apart from the date and the reference price inference that only the primary
// sheet runs.
func TestCompetitorRowsParityAcrossSheets(t *testing.T) {
	x := buildMultiSheetXLSX(t, []string{"يناير 26", "فبراير 26"}, map[string][][]string{
		"يناير 26":  competitorWideRows("JAN"),
		"فبراير 26": competitorWideRows("FEB"),
	})
	p, ok := parseWideMatrixXLSX("synthetic-multisheet.xlsx", x)
	if !ok || p == nil {
		t.Fatal("expected a wide multi-sheet parse")
	}
	jan, feb := competitorRows(p, "2026-01"), competitorRows(p, "2026-02")
	if len(jan) == 0 || len(jan) != len(feb) {
		t.Fatalf("sheet parity: %d rows in the primary sheet, %d in the other sheet", len(jan), len(feb))
	}
	strip := func(rows []domain.NormalizedRecord) []domain.NormalizedRecord {
		out := make([]domain.NormalizedRecord, len(rows))
		copy(out, rows)
		for i := range out {
			out[i].RecommendedPrice = 0
		}
		return out
	}
	a, b := recordShape(strip(jan)), recordShape(strip(feb))
	for i := range a {
		if a[i] != b[i] {
			t.Errorf("row %d differs between sheets:\n primary: %s\n other:   %s", i, a[i], b[i])
		}
	}
	if p.CompetitorLinesMerged != 2 {
		t.Errorf("CompetitorLinesMerged = %d, want 1 per sheet (2)", p.CompetitorLinesMerged)
	}
	seen := map[string]bool{}
	for _, r := range competitorRows(p, "") {
		k := r.Supplier + "|" + r.Barcode + "|" + r.ResolvedStoreID + "|" + r.TransactionDate
		if seen[k] {
			t.Errorf("duplicate record key across sheets: %s", k)
		}
		seen[k] = true
	}
}

func TestCompetitorLineSetMergesDuplicatesBeforeEmitting(t *testing.T) {
	obs := func(rev float64, qty int) []wideBranchObservation {
		return []wideBranchObservation{{
			branch:    branchColumnPair{rawBranchName: "سموحة", storeID: "fat_smouha", displayName: "سموحة"},
			rev:       rev,
			qty:       qty,
			unitPrice: wideObsUnitPrice(rev, qty),
		}}
	}
	s := newCompetitorLineSet()
	s.add(" "+supplierA+" ", barcodeA, "", "", obs(10, 1))
	s.add(supplierA, barcodeA, "صنف مثال", "منعمات", obs(30, 3))
	if s.merged != 1 || len(s.order) != 1 {
		t.Fatalf("merged=%d lines=%d", s.merged, len(s.order))
	}
	var out []domain.NormalizedRecord
	if n := emitCompetitorBranchRows(s, &out, "2026-01-31", true); n != 1 || len(out) != 1 {
		t.Fatalf("emitted %d rows", n)
	}
	r := out[0]
	if r.NetRevenue != 40 || r.QuantitySold != 4 || r.UnitPrice != 10 || r.SKUName != "صنف مثال" || r.Category != "منعمات" {
		t.Fatalf("merged row = %+v", r)
	}
}
