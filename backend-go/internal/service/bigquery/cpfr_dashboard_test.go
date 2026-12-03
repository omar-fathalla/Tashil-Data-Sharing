package bigquery

import (
	"context"
	"fmt"
	"math"
	"sync"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const cpfrTestTenant = "tenant-cpfrx"

func cpfrFact(id, chain, date, sku string, units int, rev float64) domain.SellOutFact {
	return domain.SellOutFact{
		RecordID: id, TenantID: cpfrTestTenant, RetailerChain: chain, StoreID: "s-" + chain, StoreName: "فرع " + chain,
		SKUName: sku, UnitsPerCarton: 10, IsOwnBrand: true, QuantitySold: units, NetRevenue: rev,
		TransactionDate: date, IngestionBatchID: "batch_real_cpfr",
	}
}

func cpfrSellIn(id, chain string, year, month int, region, sku string, cases, value float64) domain.SellInRecord {
	return domain.SellInRecord{
		RecordID: id, TenantID: cpfrTestTenant, RetailerChain: chain, Year: year, MonthNum: month,
		RegionCode: region, Governorate: "الاسكندرية", Sector: "MT", Brand: "فيبا", CustomerName: "عميل " + chain,
		CustomerBranchCode: chain + "-" + region, ItemName: sku, UnitsPerCarton: 10, PromotionType: "عادي",
		SalesRep: "مندوب " + region, NetQtyCases: cases, NetValueEGP: value, TransactionType: "مسحوبات بيع (Sale)",
	}
}

func newCPFRTestClient(t testing.TB, facts []domain.SellOutFact, sellIn []domain.SellInRecord) *Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", t.TempDir())
	c := NewClient("p", "d", true)
	ctx := context.Background()
	if len(facts) > 0 {
		if err := c.ReplaceTenantFacts(ctx, cpfrTestTenant, facts); err != nil {
			t.Fatal(err)
		}
	}
	if len(sellIn) > 0 {
		if err := c.SetSellInRecords(ctx, cpfrTestTenant, "cpfr_test.xlsx", sellIn); err != nil {
			t.Fatal(err)
		}
	}
	return c
}

func cpfrDash(t *testing.T, c *Client, f CPFRFilter) *domain.CPFRDashboardPayload {
	t.Helper()
	p, err := c.GetCPFRDashboard(context.Background(), cpfrTestTenant, f)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestParseCPFRSellOutDateIsStrict(t *testing.T) {
	ok := map[string][2]int{
		"2026-03-15":           {2026, 3},
		"2025/11/02":           {2025, 11},
		"15/07/2025":           {2025, 7},
		"2026-02":              {2026, 2},
		"2026-05-01T10:00:00Z": {2026, 5},
		"2026-06-09 13:45:00":  {2026, 6},
	}
	for in, want := range ok {
		y, m, good := parseCPFRSellOutDate(in)
		if !good || y != want[0] || m != want[1] {
			t.Errorf("%q: want %v got %d-%d ok=%v", in, want, y, m, good)
		}
	}
	for _, in := range []string{"", "garbage", "2026-13-01", "1999-01-01", "May 2025", "32/01/2026"} {
		if _, _, good := parseCPFRSellOutDate(in); good {
			t.Errorf("%q must be rejected", in)
		}
	}
	if y, m := extractYearAndMonthFromDate("not-a-date"); y != 0 || m != 0 {
		t.Errorf("unparseable date must not default to January 2026, got %d-%d", y, m)
	}
}

func TestCPFRRejectsUnparseableSellOutDates(t *testing.T) {
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{
			cpfrFact("ok", "fathalla", "2025-05-10", "فيبا 1 لتر", 50, 1000),
			cpfrFact("bad", "fathalla", "May-2025", "فيبا 1 لتر", 999, 99999),
		},
		[]domain.SellInRecord{cpfrSellIn("si", "fathalla", 2025, 5, "ALX", "فيبا 1 لتر", 10, 2000)},
	)
	p := cpfrDash(t, c, CPFRFilter{LatestYear: true, Month: CPFRMonthLatest})
	if p.RejectedSellOutRows != 1 {
		t.Fatalf("want 1 rejected row, got %d", p.RejectedSellOutRows)
	}
	if p.Year != 2025 || p.Month != 5 {
		t.Fatalf("latest period must be May 2025, got %d-%d", p.Year, p.Month)
	}
	if p.Summary.SellOutEGP == nil || *p.Summary.SellOutEGP != 1000 {
		t.Fatalf("May 2025 Sell-Out must be the parseable row only (1000), got %v", p.Summary.SellOutEGP)
	}
	for _, m := range p.MonthlyReconciliation {
		if m.Year == 2026 {
			t.Fatalf("a bad date must never be booked into 2026: %+v", m)
		}
	}
}

func TestCPFRReturnRateIsOrderIndependent(t *testing.T) {
	sale := cpfrSellIn("sale", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 10, 1000)
	ret := cpfrSellIn("ret", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", -1, -100)
	ret.TransactionType = "مرتجع (Return)"
	ret.LocationCode = "ALX-DMG"
	run := func(rows []domain.SellInRecord) *domain.CPFRDashboardPayload {
		return cpfrDash(t, newCPFRTestClient(t, nil, rows), CPFRFilter{Year: 2026})
	}
	for name, rows := range map[string][]domain.SellInRecord{
		"return first": {ret, sale},
		"sale first":   {sale, ret},
	} {
		p := run(rows)
		if len(p.PromoAndReturns.TopReturnItems) != 1 {
			t.Fatalf("%s: want 1 returned item, got %+v", name, p.PromoAndReturns.TopReturnItems)
		}
		it := p.PromoAndReturns.TopReturnItems[0]
		if it.ReturnRatePct == nil || *it.ReturnRatePct != 10 {
			t.Fatalf("%s: returns 100 / gross 1000 = 10%%, got %v", name, it.ReturnRatePct)
		}
		if p.PromoAndReturns.OverallReturnPct == nil || *p.PromoAndReturns.OverallReturnPct != 10 {
			t.Fatalf("%s: overall rate must be 10%%, got %v", name, p.PromoAndReturns.OverallReturnPct)
		}
		if p.Summary.SellInNetEGP != 900 || p.Summary.SellInGrossEGP != 1000 || p.Summary.SellInReturnsEGP != 100 {
			t.Fatalf("%s: net 900 / gross 1000 / returns 100, got %+v", name, p.Summary)
		}
	}
	// A return with no sale in the period has no rate (UI shows «—»), not 100%.
	p := run([]domain.SellInRecord{ret})
	if len(p.PromoAndReturns.TopReturnItems) != 1 || p.PromoAndReturns.TopReturnItems[0].ReturnRatePct != nil {
		t.Fatalf("gross 0 must give a nil rate, got %+v", p.PromoAndReturns.TopReturnItems)
	}
	if p.PromoAndReturns.OverallReturnPct != nil {
		t.Fatalf("gross 0 overall rate must be nil")
	}
}

func TestCPFRPeriodDoesNotMixYears(t *testing.T) {
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{
			cpfrFact("o25", "fathalla", "2025-03-10", "فيبا 1 لتر", 100, 2000),
			cpfrFact("o26", "fathalla", "2026-03-10", "فيبا 1 لتر", 50, 1000),
		},
		[]domain.SellInRecord{
			cpfrSellIn("i25", "fathalla", 2025, 3, "ALX", "فيبا 1 لتر", 20, 4000),
			cpfrSellIn("i26", "fathalla", 2026, 3, "ALX", "فيبا 1 لتر", 10, 3000),
		},
	)
	p := cpfrDash(t, c, CPFRFilter{LatestYear: true})
	if p.Year != 2026 || p.Summary.SellInNetEGP != 3000 || p.YTD2026SellInEGP != 3000 {
		t.Fatalf("latest year must be 2026 only, got year %d sell-in %.2f ytd %.2f", p.Year, p.Summary.SellInNetEGP, p.YTD2026SellInEGP)
	}
	if len(p.MonthlyReconciliation) != 1 || p.MonthlyReconciliation[0].Year != 2026 {
		t.Fatalf("a year view lists that year's months only, got %+v", p.MonthlyReconciliation)
	}
	if p.Summary.YoYSellOutPct == nil || *p.Summary.YoYSellOutPct != -50 {
		t.Fatalf("YoY must compare Mar 2026 with Mar 2025 (1000 vs 2000 = −50%%), got %v", p.Summary.YoYSellOutPct)
	}
	p25 := cpfrDash(t, c, CPFRFilter{Year: 2025})
	if p25.Summary.SellInNetEGP != 4000 || p25.Summary.SellOutEGP == nil || *p25.Summary.SellOutEGP != 2000 {
		t.Fatalf("2025 view: sell-in 4000 / sell-out 2000, got %+v", p25.Summary)
	}
	if got := p25.AvailableYears; len(got) != 2 || got[0] != 2025 || got[1] != 2026 {
		t.Fatalf("available years from data, got %v", got)
	}
}

func TestCPFRChainFilterChangesKPIs(t *testing.T) {
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{
			cpfrFact("a", "fathalla", "2026-01-10", "فيبا 1 لتر", 50, 1000),
			cpfrFact("b", "kazyon", "2026-01-10", "فيبا 1 لتر", 20, 400),
		},
		[]domain.SellInRecord{
			cpfrSellIn("ia", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 10, 3000),
			cpfrSellIn("ib", "kazyon", 2026, 1, "ALX", "فيبا 1 لتر", 5, 1500),
		},
	)
	all := cpfrDash(t, c, CPFRFilter{Year: 2026})
	fat := cpfrDash(t, c, CPFRFilter{Year: 2026, RetailerChain: "fathalla"})
	kaz := cpfrDash(t, c, CPFRFilter{Year: 2026, RetailerChain: "kazyon"})
	if fat.Summary.SellInNetEGP != 3000 || kaz.Summary.SellInNetEGP != 1500 || all.Summary.SellInNetEGP != 4500 {
		t.Fatalf("chain filter must drive the KPI totals: all %.0f fathalla %.0f kazyon %.0f",
			all.Summary.SellInNetEGP, fat.Summary.SellInNetEGP, kaz.Summary.SellInNetEGP)
	}
	if *fat.Summary.SellOutEGP != 1000 || *kaz.Summary.SellOutEGP != 400 {
		t.Fatalf("chain filter must drive Sell-Out too")
	}
	if fat.YTD2026SellInEGP != fat.Summary.SellInNetEGP || fat.Jan2026SellInEGP != 3000 {
		t.Fatalf("legacy KPI fields must follow the chain filter, got ytd %.0f matched %.0f", fat.YTD2026SellInEGP, fat.Jan2026SellInEGP)
	}
	if len(all.ChainOptions) != 2 {
		t.Fatalf("chain options from data, got %+v", all.ChainOptions)
	}
}

func TestCPFRAllocationAddsUpAndUrgentCountIsBounded(t *testing.T) {
	// One SKU in two regions: 30 + 10 cases supplied, 20 cases (200 units) sold. Another SKU has
	// no Cashier Sell-Out at all.
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{cpfrFact("o", "fathalla", "2026-01-15", "فيبا 1 لتر", 200, 4000)},
		[]domain.SellInRecord{
			cpfrSellIn("alx", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 30, 3000),
			cpfrSellIn("brg", "fathalla", 2026, 1, "BRG", "فيبا 1 لتر", 10, 1000),
			cpfrSellIn("none", "fathalla", 2026, 1, "ALX", "ديفا بودرة 4 كجم", 8, 800),
		},
	)
	p := cpfrDash(t, c, CPFRFilter{Year: 2026, POLimit: -1})
	var allocated float64
	var noSales int
	for _, it := range p.InventoryAndPOItems {
		allocated += it.SellOutEstCases
		if it.SKUName == "ديفا بودرة 4 كجم" {
			noSales++
			if it.StockStatus != "no_sales" || it.DOIDefined || it.SuggestedPOCases != 0 {
				t.Fatalf("a SKU without Cashier Sell-Out is «no sales», not urgent: %+v", it)
			}
		}
		if it.EstimatedStockCases < 0 {
			t.Fatalf("stock is never negative in the list: %+v", it)
		}
	}
	if math.Abs(allocated-20) > 0.01 {
		t.Fatalf("allocated Sell-Out must add back up to the family's 20 cases, got %.2f", allocated)
	}
	if noSales != 1 || p.StockCounts.NoSales != 1 {
		t.Fatalf("want one no-sales row, got %d / %+v", noSales, p.StockCounts)
	}
	sc := p.StockCounts
	if sc.Urgent > sc.Rows || sc.Urgent+sc.Optimal+sc.Overstock+sc.NoSales != sc.Rows || sc.UrgentSKUs > sc.DistinctSKUs {
		t.Fatalf("counts must partition the rows: %+v", sc)
	}
	// The status filter narrows the list, never the counts.
	urgentOnly := cpfrDash(t, c, CPFRFilter{Year: 2026, StockStatus: "no_sales"})
	if urgentOnly.StockCounts != sc || urgentOnly.POTotalItems != 1 || len(urgentOnly.InventoryAndPOItems) != 1 {
		t.Fatalf("status filter must not change counts: %+v vs %+v (total %d)", urgentOnly.StockCounts, sc, urgentOnly.POTotalItems)
	}
	// Region view: BRG gets its supply share (10 / 40) of the family's Sell-Out.
	brg := cpfrDash(t, c, CPFRFilter{Year: 2026, RegionCode: "BRG"})
	if brg.Summary.SellOutCases == nil || math.Abs(*brg.Summary.SellOutCases-5) > 0.01 || !brg.IsEstimated {
		t.Fatalf("BRG Sell-Out must be 10/40 of 20 cases (estimated), got %v estimated=%v", brg.Summary.SellOutCases, brg.IsEstimated)
	}
}

func TestCPFRPOLimitAndTotal(t *testing.T) {
	var rows []domain.SellInRecord
	for i := 0; i < 5; i++ {
		rows = append(rows, cpfrSellIn(fmt.Sprintf("r%d", i), "fathalla", 2026, 1, "ALX", fmt.Sprintf("صنف رقم %d كيلو", i+1), 5, 500))
	}
	c := newCPFRTestClient(t, nil, rows)
	p := cpfrDash(t, c, CPFRFilter{Year: 2026, POLimit: 2})
	if len(p.InventoryAndPOItems) != 2 || p.POTotalItems != 5 {
		t.Fatalf("po_limit 2 of 5: got %d items, total %d", len(p.InventoryAndPOItems), p.POTotalItems)
	}
	if all := cpfrDash(t, c, CPFRFilter{Year: 2026, POLimit: -1}); len(all.InventoryAndPOItems) != 5 {
		t.Fatalf("po_limit all must return every row, got %d", len(all.InventoryAndPOItems))
	}
}

func TestCPFRRegionLabelsComeFromTheCode(t *testing.T) {
	for code, want := range map[string]string{
		"ALX": "الإسكندرية", "BRG": "برج العرب", "LXR": "الأقصر", "CIR": "القاهرة", "xyz": "فرع XYZ", "": "غير محدد",
	} {
		if got := CPFRRegionLabel(code); got != want {
			t.Errorf("%q: want %q got %q", code, want, got)
		}
	}
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{
		cpfrSellIn("a", "fathalla", 2026, 1, "BRG", "فيبا 1 لتر", 5, 500),
		cpfrSellIn("b", "fathalla", 2026, 1, "LXR", "فيبا 1 لتر", 5, 500),
	})
	p := cpfrDash(t, c, CPFRFilter{Year: 2026})
	got := map[string]string{}
	for _, r := range p.RegionPerformances {
		got[r.RegionCode] = r.RegionLabel
	}
	if got["BRG"] != "برج العرب" || got["LXR"] != "الأقصر" {
		t.Fatalf("region labels must not reuse the stored governorate «الاسكندرية»: %v", got)
	}
	if len(p.RegionOptions) != 2 || p.RegionOptions[0].Label == p.RegionOptions[1].Label {
		t.Fatalf("region options must be distinct: %+v", p.RegionOptions)
	}
	if p.SectorOptions[0].Label != "المنظفات والعناية المنزلية" {
		t.Fatalf("MT label, got %+v", p.SectorOptions)
	}
}

func TestCPFRSellThroughUndefinedWithoutSellOut(t *testing.T) {
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{cpfrSellIn("a", "fathalla", 2026, 4, "ALX", "فيبا 1 لتر", 5, 500)})
	p := cpfrDash(t, c, CPFRFilter{Year: 2026})
	if p.Summary.SellThroughPct != nil || p.Summary.SellOutEGP != nil || p.Summary.ClosingStockCases != nil {
		t.Fatalf("no Sell-Out: sell-through, Sell-Out and closing must be undefined, got %+v", p.Summary)
	}
	m := p.MonthlyReconciliation[0]
	if m.SellThroughDefined || m.ClosingKnown || m.StockHealthStatus != "awaiting_sell_out" {
		t.Fatalf("pending month: %+v", m)
	}
	if p.Summary.PendingMonths != 1 || len(p.PendingSellOutMonths) != 1 || p.PendingSellOutMonths[0] != 4 {
		t.Fatalf("pending months: %+v %v", p.Summary, p.PendingSellOutMonths)
	}
	if p.SellThroughThresholdPct != cpfrSellThroughThresholdPct {
		t.Fatalf("threshold must be sent")
	}
}

func TestCPFRForecastFollowsSelectedMonth(t *testing.T) {
	w1 := cpfrSellIn("w1", "fathalla", 2025, 10, "ALX", "فيبا 1 لتر", 10, 1400)
	w1.PeriodWeek = "W1"
	full := cpfrSellIn("jun", "fathalla", 2025, 6, "ALX", "فيبا 1 لتر", 20, 3000)
	exp := cpfrSellIn("aug", "fathalla", 2025, 8, "ALX", "فيبا 1 لتر", 10, 1000)
	exp.ExpectedValueEGP = 2500
	exp.ExpectedQtyCases = 25
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{w1, full, exp})

	oct := cpfrDash(t, c, CPFRFilter{Year: 2025, Month: CPFRMonthLatest})
	if oct.Month != 10 || oct.Forecast.Month != 10 || oct.Forecast.Basis != "run_rate" || !oct.Forecast.Partial {
		t.Fatalf("latest month is Oct with W1 rows: %+v", oct.Forecast)
	}
	if want := round2(1400 * 31 / cpfrW1W2Days); oct.Forecast.ProjectedEGP != want {
		t.Fatalf("W1+W2 run-rate: want %.2f got %.2f", want, oct.Forecast.ProjectedEGP)
	}
	if oct.Forecast.PeriodLabel != "أكتوبر 2025 (W1+W2)" {
		t.Fatalf("forecast must name its period, got %q", oct.Forecast.PeriodLabel)
	}
	aug := cpfrDash(t, c, CPFRFilter{Year: 2025, Month: 8})
	if aug.Forecast.Basis != "exp" || aug.Forecast.ProjectedEGP != 2500 || aug.OctProjectedMonthEndEGP != 2500 {
		t.Fatalf("Aug uses the sheet EXP: %+v", aug.Forecast)
	}
	jun := cpfrDash(t, c, CPFRFilter{Year: 2025, Month: 6})
	if jun.Forecast.Basis != "actual" || jun.Forecast.ProjectedEGP != 3000 || jun.Summary.SellInNetEGP != 3000 {
		t.Fatalf("a closed month projects its actual: %+v", jun.Forecast)
	}
	if got := oct.AvailableMonths; len(got) != 3 || got[0] != 6 || got[2] != 10 {
		t.Fatalf("available months come from data, got %v", got)
	}
}

func TestCPFRExcludesQATestChain(t *testing.T) {
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{cpfrFact("qa", "QA Test", "2026-01-10", "فيبا 1 لتر", 999, 99999)},
		[]domain.SellInRecord{
			cpfrSellIn("a", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 5, 500),
			cpfrSellIn("q", "qa-test", 2026, 1, "ALX", "فيبا 1 لتر", 500, 50000),
		},
	)
	p := cpfrDash(t, c, CPFRFilter{Year: 2026})
	if p.Summary.SellInNetEGP != 500 || p.Summary.SellOutEGP != nil {
		t.Fatalf("QA chain must not reach totals: %+v", p.Summary)
	}
	for _, o := range p.ChainOptions {
		if isQATestChain(o.Value) {
			t.Fatalf("QA chain listed: %+v", p.ChainOptions)
		}
	}
}

func TestCPFRScopeHidesFinancialsAndIsolatesCache(t *testing.T) {
	c := newCPFRTestClient(t,
		[]domain.SellOutFact{
			cpfrFact("a", "fathalla", "2026-01-10", "فيبا 1 لتر", 50, 1000),
			cpfrFact("b", "kazyon", "2026-01-10", "فيبا 1 لتر", 20, 400),
		},
		[]domain.SellInRecord{
			cpfrSellIn("ia", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 10, 3000),
			cpfrSellIn("ib", "kazyon", 2026, 1, "BRG", "فيبا 1 لتر", 5, 1500),
		},
	)
	ctx := context.Background()
	scoped, _, err := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, CPFRFilter{Year: 2026, ScopeChain: "kazyon", RetailerChain: "kazyon", HideFinancials: true})
	if err != nil {
		t.Fatal(err)
	}
	if len(scoped.ChainOptions) != 1 || scoped.ChainOptions[0].Value != "kazyon" || !scoped.Scope.ChainLocked || scoped.Scope.ShowFinancials {
		t.Fatalf("KAM scope: %+v %+v", scoped.ChainOptions, scoped.Scope)
	}
	if scoped.Summary.SellInNetEGP != 1500 || len(scoped.SalesRepScorecards) != 0 || scoped.SalesManagerName != "" {
		t.Fatalf("scoped totals / names: %+v reps=%d", scoped.Summary, len(scoped.SalesRepScorecards))
	}
	for _, it := range scoped.InventoryAndPOItems {
		if it.SalesRep != "" || it.FactoryCartonCost != 0 || it.ChainGrossMarginEGP != 0 {
			t.Fatalf("hidden financials leaked: %+v", it)
		}
	}
	if scoped.Summary.ChainMarginEGP != nil {
		t.Fatalf("margin must be hidden")
	}
	full, _, _ := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, CPFRFilter{Year: 2026})
	if full == scoped || full.Summary.SellInNetEGP != 4500 || len(full.SalesRepScorecards) == 0 || !full.Scope.ShowFinancials {
		t.Fatalf("an unscoped caller must not get the scoped cache entry: %+v", full.Summary)
	}
	region, _, _ := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, CPFRFilter{Year: 2026, ScopeRegion: "برج العرب"})
	if region.Summary.SellInNetEGP != 1500 || !region.Scope.RegionLocked || len(region.RegionOptions) != 1 {
		t.Fatalf("supervisor region scope (matched by label): %+v %+v", region.Summary, region.RegionOptions)
	}
}

func TestCPFRCacheIsBoundedAndSharesConcurrentWork(t *testing.T) {
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{cpfrSellIn("a", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 5, 500)})
	ctx := context.Background()
	for i := 0; i < maxCachedPayloads+40; i++ {
		if _, _, err := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, CPFRFilter{SearchQuery: fmt.Sprintf("q%d", i)}); err != nil {
			t.Fatal(err)
		}
	}
	if n := c.cachedPayloadCount(); n > maxCachedPayloads || n < maxCachedPayloads-1 {
		t.Fatalf("cache must stay bounded at %d without being wiped, got %d", maxCachedPayloads, n)
	}
	// The most recent entry survives (LRU, not a full wipe).
	last := CPFRFilter{SearchQuery: fmt.Sprintf("q%d", maxCachedPayloads+39)}
	p1, _, _ := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, last)
	p2, _, _ := c.GetCPFRDashboardCached(ctx, cpfrTestTenant, last)
	if p1 != p2 {
		t.Fatalf("recent entry must be served from cache")
	}

	var wg sync.WaitGroup
	got := make([]*domain.CPFRDashboardPayload, 8)
	f := CPFRFilter{Year: 2026, Month: 1}
	for i := range got {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			got[i], _, _ = c.GetCPFRDashboardCached(ctx, cpfrTestTenant, f)
		}(i)
	}
	wg.Wait()
	for i := range got {
		if got[i] == nil || got[i] != got[0] {
			t.Fatalf("concurrent identical requests must share one result")
		}
	}
}

func TestCPFRSnapshotReleasesReadLockBeforeAggregating(t *testing.T) {
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{cpfrSellIn("a", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 5, 500)})
	snap := c.cpfrSnapshot(cpfrTestTenant)
	done := make(chan struct{})
	go func() {
		c.mu.Lock()
		c.mu.Unlock()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("write lock must be free after the snapshot")
	}
	if p := buildCPFRDashboard(snap, CPFRFilter{Year: 2026}, domain.ChainDiscountProfile{}, false, time.Now()); p.Summary.SellInNetEGP != 500 {
		t.Fatalf("aggregation from the snapshot: %+v", p.Summary)
	}
}
