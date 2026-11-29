package gemini

import (
	"math"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func syntheticIn26Path(t *testing.T) string {
	t.Helper()
	_, thisFile, _, _ := runtime.Caller(0)
	return filepath.Join(filepath.Dir(thisFile), "testdata", "in26_synthetic.xlsx")
}

// Synthetic in26-layout fixture (no real customer data): TO→value, Invoice+Return,
// دمنهور vs دمنهور - الاستاد, double-space trim, Branch=region ignored for store.
func TestIn26SyntheticFixtureTOAndBranches(t *testing.T) {
	raw, err := os.ReadFile(syntheticIn26Path(t))
	if err != nil {
		t.Fatal(err)
	}
	recs, rep, err := ParseSellInPlanWorkbookWithReport("tenant-adeco", "in26_synthetic.xlsx", raw, "fathalla")
	if err != nil {
		t.Fatal(err)
	}
	if rep == nil || rep.Layout != "gp_sop_export" {
		t.Fatalf("layout: %+v", rep)
	}
	if len(recs) != 75 {
		t.Fatalf("expected 75 rows, got %d", len(recs))
	}
	names := map[string]bool{}
	damanhourID, stadiumID := "", ""
	var to float64
	var sawNeg bool
	for _, r := range recs {
		names[r.CustomerName] = true
		to += r.NetValueEGP
		if r.NetValueEGP < 0 {
			sawNeg = true
		}
		if r.RetailerChain != "fathalla" {
			t.Fatalf("chain %q on %q", r.RetailerChain, r.CustomerName)
		}
		// Branch column is region (ALX/BHR/…) — must not become the store name.
		if r.CustomerName == "ALX" || r.CustomerName == "BHR" || r.CustomerName == "TNT" || r.CustomerName == "BRG" {
			t.Fatalf("region code leaked into CustomerName: %q", r.CustomerName)
		}
		switch r.CustomerName {
		case "عائله فتح الله ماركت - دمنهور":
			damanhourID = r.CustomerBranchCode
		case "عائله فتح الله ماركت - دمنهور - الاستاد":
			stadiumID = r.CustomerBranchCode
		}
	}
	if !sawNeg {
		t.Fatal("expected a Return row with negative TO (current sign-preserving behavior)")
	}
	if _, ok := names["عائله فتح الله ماركت - فلمنج"]; !ok {
		t.Fatalf("whitespace-collapsed فلمنج missing: %v", names)
	}
	if damanhourID == "" || stadiumID == "" || damanhourID == stadiumID {
		t.Fatalf("stadium must have distinct store id from plain دمنهور: %q vs %q", damanhourID, stadiumID)
	}
	// 40*10 + 20 + 30 + 40 + 50 - 5 + 30*3 = 400+20+30+40+50-5+90 = 625
	if to != 625 {
		t.Fatalf("TO sum got %v want 625", to)
	}
}

// Optional full-file acceptance against a locally provided real workbook.
// Skips unless IN26_XLSX points at a readable .xlsx (never committed).
func TestRealIn26Acceptance(t *testing.T) {
	path := os.Getenv("IN26_XLSX")
	if path == "" {
		t.Skip("set IN26_XLSX to run optional full-file acceptance")
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	recs, rep, err := ParseSellInPlanWorkbookWithReport("tenant-adeco", "in26.xlsx", raw, "fathalla")
	if err != nil {
		t.Fatalf("parse in26: %v", err)
	}
	if rep == nil || rep.Layout != "gp_sop_export" {
		t.Fatalf("expected gp_sop_export, got %+v", rep)
	}
	if len(recs) != monthCycleExpectedTotalRows {
		t.Fatalf("expected %d rows, got %d", monthCycleExpectedTotalRows, len(recs))
	}
	names := map[string]bool{}
	var to float64
	byMonth := map[int]struct {
		rows int
		net  float64
	}{}
	for _, r := range recs {
		names[r.CustomerName] = true
		to += r.NetValueEGP
		m := byMonth[r.MonthNum]
		m.rows++
		m.net += r.NetValueEGP
		byMonth[r.MonthNum] = m
		if r.PeriodWeek != "Full Month" {
			t.Fatalf("PeriodWeek %q want Full Month (month=%d)", r.PeriodWeek, r.MonthNum)
		}
	}
	if len(names) != 56 {
		t.Fatalf("expected 56 branches, got %d", len(names))
	}
	if math.Abs(to-monthCycleExpectedTotalNet) > 0.02 {
		t.Fatalf("TO sum: got %.2f want %.2f", to, monthCycleExpectedTotalNet)
	}
	for _, want := range monthCycleExpectedTotals {
		var monthNum int
		for _, b := range monthCycleBoundaries {
			if b.label == want.label {
				monthNum = b.monthNum
				break
			}
		}
		got := byMonth[monthNum]
		if got.rows != want.rows {
			t.Fatalf("%s rows: got %d want %d", want.label, got.rows, want.rows)
		}
		if math.Abs(got.net-want.net) > 0.02 {
			t.Fatalf("%s net: got %.2f want %.2f", want.label, got.net, want.net)
		}
	}
}

// GP SOP «Item Number» is the ERP item code: it must land in ItemCode (the matching key) and stay in
// ItemGroup for compatibility. It used to land only in ItemGroup, so enrichment fell back to fuzzy matching.
func TestGPSOPItemNumberMapsToItemCode(t *testing.T) {
	raw, err := os.ReadFile(syntheticIn26Path(t))
	if err != nil {
		t.Fatal(err)
	}
	recs, rep, err := ParseSellInPlanWorkbookWithReport("tenant-adeco", "in26_synthetic.xlsx", raw, "fathalla")
	if err != nil {
		t.Fatal(err)
	}
	if rep == nil || rep.Layout != "gp_sop_export" {
		t.Fatalf("layout: %+v", rep)
	}
	withCode := 0
	for _, r := range recs {
		if r.ItemGroup == "" {
			continue
		}
		withCode++
		if r.ItemCode != domain.NormalizeItemCode(r.ItemGroup) {
			t.Fatalf("row %s: ItemCode %q must equal the Item Number %q", r.RecordID, r.ItemCode, r.ItemGroup)
		}
		if r.Barcode != "" {
			t.Fatalf("row %s: the file has no barcode, got %q", r.RecordID, r.Barcode)
		}
	}
	if withCode == 0 {
		t.Fatal("fixture has no Item Number values")
	}
}
