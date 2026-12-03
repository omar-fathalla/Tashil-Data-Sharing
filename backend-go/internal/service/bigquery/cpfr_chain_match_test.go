package bigquery

import (
	"context"
	"math"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const cpfrAdecoTenant = "tenant-adeco"

// cpfrAdecoClient mirrors the live ADECO data: Sell-In exists for Fathalla and Beet El Gomla
// only, while Kazyon has Cashier files but no Sell-In (no derived Sell-In for ADECO).
func cpfrAdecoClient(t *testing.T) *Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", t.TempDir())
	c := NewClient("p", "d", true)
	fact := func(id, chain, date, sku string, units int, rev float64) domain.SellOutFact {
		f := cpfrFact(id, chain, date, sku, units, rev)
		f.TenantID = cpfrAdecoTenant
		f.FactoryUnitCost = 10
		return f
	}
	si := func(id, chain string, year, month int, region, sku string, cases, value float64) domain.SellInRecord {
		r := cpfrSellIn(id, chain, year, month, region, sku, cases, value)
		r.TenantID = cpfrAdecoTenant
		return r
	}
	ctx := context.Background()
	if err := c.ReplaceTenantFacts(ctx, cpfrAdecoTenant, []domain.SellOutFact{
		fact("f1", "fathalla", "2026-01-10", "فيبا 1 لتر", 600, 9000),
		fact("f2", "fathalla", "2026-02-10", "فيبا 1 لتر", 500, 7500),
		fact("f3", "fathalla", "2026-02-12", "فيبا 2 لتر", 100, 2500),
		fact("g1", "beet-elgomla", "2026-01-10", "فيبا 1 لتر", 200, 3000),
		fact("k1", "kazyon", "2026-01-10", "فيبا 1 لتر", 1000, 15000),
		fact("k2", "kazyon", "2026-02-10", "فيبا 1 لتر", 1000, 15000),
		fact("p1", "fathalla", "2025-01-10", "فيبا 1 لتر", 400, 6000),
		fact("p2", "kazyon", "2025-01-10", "فيبا 1 لتر", 700, 10000),
	}); err != nil {
		t.Fatal(err)
	}
	if err := c.SetSellInRecords(ctx, cpfrAdecoTenant, "adeco.xlsx", []domain.SellInRecord{
		si("i1", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 100, 10000),
		si("i2", "fathalla", 2026, 2, "ALX", "فيبا 1 لتر", 80, 8000),
		si("i3", "fathalla", 2026, 2, "ALX", "فيبا 2 لتر", 20, 4000),
		si("i4", "beet-elgomla", 2026, 1, "CIR", "فيبا 1 لتر", 50, 5000),
	}); err != nil {
		t.Fatal(err)
	}
	return c
}

func cpfrCached(t *testing.T, c *Client, f CPFRFilter) *domain.CPFRDashboardPayload {
	t.Helper()
	p, _, err := c.GetCPFRDashboardCached(context.Background(), cpfrAdecoTenant, f)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func ptrVal(p *float64) float64 {
	if p == nil {
		return math.NaN()
	}
	return *p
}

// Every KPI on the reconciliation cards follows the chain pick, through the cached path the
// handler uses.
func TestCPFRKPIsDifferPerChain(t *testing.T) {
	c := cpfrAdecoClient(t)
	all := cpfrCached(t, c, CPFRFilter{Year: 2026})
	fat := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	beet := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "beet-elgomla"})
	kaz := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "kazyon"})

	if all.Summary.SellInNetEGP != 27000 || fat.Summary.SellInNetEGP != 22000 || beet.Summary.SellInNetEGP != 5000 || kaz.Summary.SellInNetEGP != 0 {
		t.Fatalf("net supply per chain: all %.0f fathalla %.0f beet %.0f kazyon %.0f",
			all.Summary.SellInNetEGP, fat.Summary.SellInNetEGP, beet.Summary.SellInNetEGP, kaz.Summary.SellInNetEGP)
	}
	if ptrVal(all.Summary.SellOutEGP) != 52000 || ptrVal(fat.Summary.SellOutEGP) != 19000 || ptrVal(beet.Summary.SellOutEGP) != 3000 || ptrVal(kaz.Summary.SellOutEGP) != 30000 {
		t.Fatalf("cashier per chain: all %v fathalla %v beet %v kazyon %v",
			ptrVal(all.Summary.SellOutEGP), ptrVal(fat.Summary.SellOutEGP), ptrVal(beet.Summary.SellOutEGP), ptrVal(kaz.Summary.SellOutEGP))
	}
	if ptrVal(fat.Summary.SellThroughPct) != 60 || ptrVal(beet.Summary.SellThroughPct) != 40 || kaz.Summary.SellThroughPct != nil {
		t.Fatalf("sell-through per chain: fathalla %v beet %v kazyon %v",
			ptrVal(fat.Summary.SellThroughPct), ptrVal(beet.Summary.SellThroughPct), kaz.Summary.SellThroughPct)
	}
	if fat.Summary.ActiveSKUs != 2 || beet.Summary.ActiveSKUs != 1 {
		t.Fatalf("active SKUs per chain: fathalla %d beet %d", fat.Summary.ActiveSKUs, beet.Summary.ActiveSKUs)
	}
	fm, bm, am := ptrVal(fat.Summary.ChainMarginPct), ptrVal(beet.Summary.ChainMarginPct), ptrVal(all.Summary.ChainMarginPct)
	if math.IsNaN(fm) || math.IsNaN(bm) || math.IsNaN(am) || fm == bm || am == fm {
		t.Fatalf("margin per chain must differ: all %v fathalla %v beet %v", am, fm, bm)
	}
	// YoY over matched months: Fathalla Jan 9,000 vs 6,000; all chains Jan 27,000 vs 16,000.
	if ptrVal(fat.Summary.YoYSellOutPct) != 50 || ptrVal(all.Summary.YoYSellOutPct) != 68.75 {
		t.Fatalf("growth per chain: fathalla %v all %v", ptrVal(fat.Summary.YoYSellOutPct), ptrVal(all.Summary.YoYSellOutPct))
	}
}

// «All chains» compares each chain's Sell-In only with that chain's own Cashier.
func TestCPFRAllChainsMatchesLikeForLike(t *testing.T) {
	c := cpfrAdecoClient(t)
	all := cpfrCached(t, c, CPFRFilter{Year: 2026})
	fat := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	beet := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "beet-elgomla"})

	// (60+50+10 + 20) cases sold ÷ (100+80+20 + 50) supplied; Kazyon's 200 cases are not set
	// against anyone's supply (the old aggregate matching gave 136%).
	if ptrVal(all.Summary.SellThroughPct) != 56 {
		t.Fatalf("all-chains sell-through must be like-for-like, got %v", ptrVal(all.Summary.SellThroughPct))
	}
	if ptrVal(all.Summary.UnmatchedSellOutEGP) != 30000 || len(all.Summary.UnmatchedSellOutChains) != 1 {
		t.Fatalf("Kazyon cashier must be reported as unmatched: %v %v", ptrVal(all.Summary.UnmatchedSellOutEGP), all.Summary.UnmatchedSellOutChains)
	}
	if fat.Summary.UnmatchedSellOutEGP != nil {
		t.Fatalf("a chain with Sell-In every month has no unmatched cashier")
	}
	// The balance adds up across chains instead of moving the wrong way.
	if ptrVal(all.Summary.ClosingStockCases) != ptrVal(fat.Summary.ClosingStockCases)+ptrVal(beet.Summary.ClosingStockCases) {
		t.Fatalf("closing balance: all %v fathalla %v beet %v", ptrVal(all.Summary.ClosingStockCases),
			ptrVal(fat.Summary.ClosingStockCases), ptrVal(beet.Summary.ClosingStockCases))
	}
	if ptrVal(all.Summary.ClosingStockCases) != 110 {
		t.Fatalf("closing balance all chains = 250 − 140 cases, got %v", ptrVal(all.Summary.ClosingStockCases))
	}
	if math.Abs(all.TotalEstimatedStockCases-(fat.TotalEstimatedStockCases+beet.TotalEstimatedStockCases)) > 0.05 {
		t.Fatalf("PO stock: all %.2f fathalla %.2f beet %.2f", all.TotalEstimatedStockCases, fat.TotalEstimatedStockCases, beet.TotalEstimatedStockCases)
	}
	// A single chain behaves as before: its months are matched on its own data.
	if fat.Summary.MatchedMonths != 2 || beet.Summary.MatchedMonths != 1 {
		t.Fatalf("matched months: fathalla %d beet %d", fat.Summary.MatchedMonths, beet.Summary.MatchedMonths)
	}
}

func TestCPFRChainBreakdownShowsWhereSupplyIsRecorded(t *testing.T) {
	c := cpfrAdecoClient(t)
	fat := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	if len(fat.ChainBreakdown) != 3 {
		t.Fatalf("breakdown lists every chain in scope whatever the pick, got %+v", fat.ChainBreakdown)
	}
	share := 0.0
	var selected int
	for _, b := range fat.ChainBreakdown {
		share += ptrVal(b.SellInSharePct)
		if b.Selected {
			selected++
			if domain.CanonicalChainKey(b.Chain) != "fathalla" || b.SellInNetEGP != 22000 || ptrVal(b.SellThroughPct) != 60 {
				t.Fatalf("selected row: %+v", b)
			}
		}
		if domain.CanonicalChainKey(b.Chain) == "kazyon" && (b.SellInNetEGP != 0 || ptrVal(b.SellOutEGP) != 30000 || b.SellThroughPct != nil) {
			t.Fatalf("kazyon row: %+v", b)
		}
	}
	if selected != 1 || math.Abs(share-100) > 0.05 {
		t.Fatalf("one selected row and shares adding to 100%%: selected %d share %.2f", selected, share)
	}
	if fat.ChainBreakdown[0].SellInNetEGP < fat.ChainBreakdown[1].SellInNetEGP {
		t.Fatalf("largest supplier first")
	}
	reg := cpfrCached(t, c, CPFRFilter{Year: 2026, RegionCode: "ALX"})
	for _, b := range reg.ChainBreakdown {
		if b.SellOutEGP != nil {
			t.Fatalf("cashier has no region: Sell-Out must be undefined under a region pick, got %+v", b)
		}
	}
}

// The KPI card and the monthly row are the same rounded number; a year card is the sum of its rows.
func TestCPFRSummaryEqualsMonthlyRows(t *testing.T) {
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", t.TempDir())
	var rows []domain.SellInRecord
	for i, v := range []float64{0.004, 0.004, 0.004, 100.333, 200.336} {
		rows = append(rows, cpfrSellIn("r"+string(rune('a'+i)), "fathalla", 2026, 10, "ALX", "فيبا 1 لتر", 1, 19099944+v))
		rows = append(rows, cpfrSellIn("s"+string(rune('a'+i)), "fathalla", 2026, 9, "ALX", "فيبا 1 لتر", 1, 1000.005+v))
	}
	c := newCPFRTestClient(t, []domain.SellOutFact{cpfrFact("o", "fathalla", "2026-10-10", "فيبا 1 لتر", 10, 100.005)}, rows)
	oct := cpfrDash(t, c, CPFRFilter{Year: 2026, Month: 10})
	var octRow *domain.ReconciliationMonthItem
	for i := range oct.MonthlyReconciliation {
		if oct.MonthlyReconciliation[i].MonthNum == 10 {
			octRow = &oct.MonthlyReconciliation[i]
		}
	}
	if octRow == nil || oct.Summary.SellInNetEGP != octRow.SellInValueEGP || ptrVal(oct.Summary.SellOutEGP) != octRow.SellOutValueEGP {
		t.Fatalf("October card %.2f / %v must equal its row %+v", oct.Summary.SellInNetEGP, ptrVal(oct.Summary.SellOutEGP), octRow)
	}
	year := cpfrDash(t, c, CPFRFilter{Year: 2026})
	sum := 0.0
	for _, m := range year.MonthlyReconciliation {
		sum += m.SellInValueEGP
	}
	if year.Summary.SellInNetEGP != round2(sum) {
		t.Fatalf("year card %.2f must equal the sum of its rows %.2f", year.Summary.SellInNetEGP, round2(sum))
	}
}

func TestCPFRSectionsTrimOnlyTheResponse(t *testing.T) {
	c := cpfrAdecoClient(t)
	full := cpfrCached(t, c, CPFRFilter{Year: 2026, POLimit: -1})
	if len(full.InventoryAndPOItems) == 0 || len(full.BrandForecasts) == 0 || len(full.RegionPerformances) == 0 {
		t.Fatalf("fixture must fill every list")
	}
	secs, ok := ParseCPFRSections("stock")
	if !ok {
		t.Fatal("stock is a section")
	}
	stock := TrimCPFRPayload(full, secs)
	if len(stock.InventoryAndPOItems) != len(full.InventoryAndPOItems) || len(stock.BrandForecasts) != 0 || len(stock.RegionPerformances) != 0 {
		t.Fatalf("stock keeps PO rows only: po %d brands %d regions %d", len(stock.InventoryAndPOItems), len(stock.BrandForecasts), len(stock.RegionPerformances))
	}
	if stock.Summary.SellInNetEGP != full.Summary.SellInNetEGP || len(stock.MonthlyReconciliation) != len(full.MonthlyReconciliation) || len(stock.ChainBreakdown) != len(full.ChainBreakdown) {
		t.Fatalf("summary, monthly rows and chain breakdown are always returned")
	}
	again := cpfrCached(t, c, CPFRFilter{Year: 2026, POLimit: -1})
	if len(again.BrandForecasts) == 0 || len(again.Sections) != 0 {
		t.Fatalf("trimming must not touch the cached payload")
	}
	if _, ok := ParseCPFRSections("stock,bogus"); ok {
		t.Fatalf("unknown sections are rejected")
	}
	if s, ok := ParseCPFRSections(""); !ok || s != nil {
		t.Fatalf("empty means every section")
	}
}

func TestCPFRSnapshotIsSharedAcrossFiltersAndRebuiltOnUpload(t *testing.T) {
	c := cpfrAdecoClient(t)
	norm := normalizeTenantKey(cpfrAdecoTenant)
	cpfrCached(t, c, CPFRFilter{Year: 2026})
	first := c.cpfrSnaps[norm].snap
	cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	cpfrCached(t, c, CPFRFilter{Year: 2026, RegionCode: "ALX"})
	if c.cpfrSnaps[norm].snap != first {
		t.Fatalf("a filter change must reuse the enriched rows")
	}
	r := cpfrSellIn("new", "fathalla", 2026, 3, "ALX", "فيبا 1 لتر", 10, 1000)
	r.TenantID = cpfrAdecoTenant
	c.mu.RLock()
	recs := append(append([]domain.SellInRecord{}, c.sellInRecords[norm]...), r)
	c.mu.RUnlock()
	if err := c.SetSellInRecords(context.Background(), cpfrAdecoTenant, "adeco.xlsx", recs); err != nil {
		t.Fatal(err)
	}
	fat := cpfrCached(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	if c.cpfrSnaps[norm].snap == first || fat.Summary.SellInNetEGP != 23000 {
		t.Fatalf("an upload must rebuild the rows: fathalla %.0f", fat.Summary.SellInNetEGP)
	}
}
