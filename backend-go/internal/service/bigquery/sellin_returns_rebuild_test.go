package bigquery

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func siRow(id string, year, month int, branch, product string, value, qty float64) domain.SellInRecord {
	return domain.SellInRecord{
		RecordID: id, TenantID: "t", RetailerChain: "fathalla", Year: year, MonthNum: month,
		CustomerName: "فرع " + branch, CustomerBranchCode: branch,
		ItemName: "صنف " + product, ItemCode: product, NetValueEGP: value, NetQtyCases: qty,
	}
}

func siReturn(id string, year, month int, branch, product string, value, qty float64) domain.SellInRecord {
	r := siRow(id, year, month, branch, product, value, qty)
	r.TransactionType = "مرتجع (Return)"
	return r
}

// endedNow is a clock after every fixture month so nothing is flagged partial.
var endedNow = time.Date(2030, 1, 15, 12, 0, 0, 0, time.UTC)

func TestReturnsNetIsGrossMinusReturnsEvenForPositiveReturnRows(t *testing.T) {
	// Live export: Al-Rehab gross 895,026.94, returns 4,878.05 showed net 899,904.99 (gross + returns).
	recs := []domain.SellInRecord{
		siRow("s", 2026, 3, "rehab", "P1", 895026.94, 900),
		siReturn("r", 2026, 3, "rehab", "P1", 4878.05, 5), // stored positive, typed «مرتجع»
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: endedNow})
	want := 890148.89
	if math.Abs(rep.KPIs.NetValueEGP-want) > 0.001 {
		t.Fatalf("KPI net %v, want %v", rep.KPIs.NetValueEGP, want)
	}
	if got := rep.Branches[0].Total.NetValueEGP; math.Abs(got-want) > 0.001 {
		t.Fatalf("branch net %v, want %v", got, want)
	}
	if got := rep.Branches[0].ByMonth["3"].NetValueEGP; math.Abs(got-want) > 0.001 {
		t.Fatalf("cell net %v, want %v", got, want)
	}
	if got := rep.Monthly[0].NetValueEGP; math.Abs(got-want) > 0.001 {
		t.Fatalf("monthly net %v, want %v", got, want)
	}
	if rep.KPIs.ReturnsValueEGP != 4878.05 {
		t.Fatalf("returns %v", rep.KPIs.ReturnsValueEGP)
	}

	// Returns larger than gross → negative (signed) net.
	neg := AggregateSellInReturns([]domain.SellInRecord{
		siRow("s", 2026, 3, "b", "P1", 100, 1),
		siReturn("r", 2026, 3, "b", "P1", -250, -2),
	}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if neg.KPIs.NetValueEGP != -150 {
		t.Fatalf("signed net %v, want -150", neg.KPIs.NetValueEGP)
	}
}

func TestReturnsFiltersAreExactKeysNotSubstrings(t *testing.T) {
	recs := []domain.SellInRecord{
		siRow("1", 2026, 1, "b-1", "P1", 100, 1),
		siReturn("2", 2026, 1, "b-1", "P1", -10, -1),
		siRow("3", 2026, 1, "b-10", "P10", 1000, 10),
		siReturn("4", 2026, 1, "b-10", "P10", -100, -1),
	}
	byBranch := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Branch: "b-1", Now: endedNow})
	if byBranch.KPIs.GrossValueEGP != 100 || len(byBranch.Branches) != 1 || byBranch.Branches[0].BranchKey != "b-1" {
		t.Fatalf("branch b-1 must not match b-10: gross=%v branches=%+v", byBranch.KPIs.GrossValueEGP, byBranch.Branches)
	}
	if byBranch.Applied.Branch != "b-1" {
		t.Fatalf("applied branch %q", byBranch.Applied.Branch)
	}
	byProduct := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Product: "P1", Now: endedNow})
	if byProduct.KPIs.GrossValueEGP != 100 {
		t.Fatalf("product P1 must not match P10: gross=%v", byProduct.KPIs.GrossValueEGP)
	}
	// A partial key is not an option → dropped, never substring-matched.
	partial := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Branch: "b-", Now: endedNow})
	if partial.Applied.Branch != "" || partial.KPIs.GrossValueEGP != 1100 {
		t.Fatalf("unknown branch key must be dropped: applied=%q gross=%v", partial.Applied.Branch, partial.KPIs.GrossValueEGP)
	}
}

func TestReturnsRateIsNullWhenGrossIsZero(t *testing.T) {
	recs := []domain.SellInRecord{
		siReturn("1", 2026, 2, "b", "P1", -40, -4), // returns only, no sales
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if rep.KPIs.ReturnPctOfGross != nil {
		t.Fatalf("KPI rate must be nil, got %v", *rep.KPIs.ReturnPctOfGross)
	}
	if rep.Branches[0].Total.ReturnPctOfGross != nil || rep.Monthly[0].ReturnPctOfGross != nil {
		t.Fatal("branch / monthly rate must be nil when gross is 0")
	}
	if rep.TopReturnedProducts[0].ReturnPctOfGross != nil {
		t.Fatal("product rate must be nil when gross is 0")
	}
	raw, _ := json.Marshal(rep.KPIs)
	if !strings.Contains(string(raw), `"return_pct_of_gross":null`) {
		t.Fatalf("JSON must carry null rate: %s", raw)
	}
}

func TestReturnsMoMComparesPreviousCalendarMonthAcrossYear(t *testing.T) {
	recs := []domain.SellInRecord{
		siRow("d1", 2025, 12, "b", "P1", 1000, 10),
		siReturn("d2", 2025, 12, "b", "P1", -50, -1),
		siRow("j1", 2026, 1, "b", "P1", 1000, 10),
		siReturn("j2", 2026, 1, "b", "P1", -75, -1),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{LatestYear: true, Now: endedNow})
	if rep.Year != 2026 {
		t.Fatalf("year %d", rep.Year)
	}
	k := rep.KPIs
	if k.FocusYear != 2026 || k.FocusMonth != 1 || k.PrevYear != 2025 || k.PrevMonth != 12 || !k.PrevHasData {
		t.Fatalf("focus/prev %+v", k)
	}
	if k.MomChangePct == nil || *k.MomChangePct != 50 || k.MomDirection != "up" {
		t.Fatalf("MoM Jan vs Dec: %v %s", k.MomChangePct, k.MomDirection)
	}
	// December 2025 must not leak into the 2026 totals.
	if k.ReturnsValueEGP != 75 || k.GrossValueEGP != 1000 {
		t.Fatalf("2026 totals polluted by prior December: %+v", k.SellInReturnsCell)
	}

	// Previous month with zero returns → no percentage (not +100%).
	zero := AggregateSellInReturns([]domain.SellInRecord{
		siRow("a", 2026, 4, "b", "P1", 500, 5),
		siRow("b", 2026, 5, "b", "P1", 500, 5),
		siReturn("c", 2026, 5, "b", "P1", -20, -1),
	}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if zero.KPIs.MomChangePct != nil || !zero.KPIs.PrevHasData {
		t.Fatalf("prev 0 returns must yield nil MoM, got %v", zero.KPIs.MomChangePct)
	}
	// No previous month at all.
	none := AggregateSellInReturns([]domain.SellInRecord{
		siRow("a", 2026, 5, "b", "P1", 500, 5),
		siReturn("c", 2026, 5, "b", "P1", -20, -1),
	}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if none.KPIs.MomChangePct != nil || none.KPIs.PrevHasData {
		t.Fatalf("missing prev month must yield nil MoM, got %v", none.KPIs.MomChangePct)
	}
}

func TestReturnsFlagsUnfinishedMonthAsPartial(t *testing.T) {
	recs := []domain.SellInRecord{
		siRow("1", 2026, 6, "b", "P1", 100, 1),
		siRow("2", 2026, 7, "b", "P1", 100, 1),
		siReturn("3", 2026, 7, "b", "P1", -5, -1),
	}
	now := time.Date(2026, 7, 10, 9, 0, 0, 0, time.UTC)
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: now})
	if !rep.KPIs.FocusPartial || rep.KPIs.FocusMonth != 7 {
		t.Fatalf("July must be partial on 10 July: %+v", rep.KPIs)
	}
	if rep.Monthly[0].Partial || !rep.Monthly[1].Partial {
		t.Fatalf("monthly partial flags: %+v", rep.Monthly)
	}
	after := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: time.Date(2026, 8, 1, 9, 0, 0, 0, time.UTC)})
	if after.KPIs.FocusPartial || after.Monthly[1].Partial {
		t.Fatal("July has ended on 1 August")
	}
}

func TestReturnsLatestYearDefaultAndNoYearMerge(t *testing.T) {
	recs := []domain.SellInRecord{
		siRow("1", 2024, 1, "b", "P1", 100, 1),
		siRow("2", 2026, 1, "b", "P1", 300, 3),
		siRow("3", 0, 1, "b", "P1", 999, 9), // invalid year is skipped, never a bucket
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{LatestYear: true, Now: endedNow})
	if rep.Year != 2026 || rep.KPIs.GrossValueEGP != 300 {
		t.Fatalf("latest year: year=%d gross=%v", rep.Year, rep.KPIs.GrossValueEGP)
	}
	if fmt.Sprint(rep.AvailableYears) != "[2024 2026]" {
		t.Fatalf("available years %v", rep.AvailableYears)
	}
	empty := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2025, Now: endedNow})
	if empty.KPIs.GrossValueEGP != 0 || len(empty.Branches) != 0 || len(empty.AvailableYears) != 2 {
		t.Fatalf("a year without data must be empty and keep the year list: %+v", empty)
	}
}

func TestReturnsUnallocatedRowsAreSeparateAndOrdered(t *testing.T) {
	recs := []domain.SellInRecord{
		siRow("1", 2026, 1, "b2", "P1", 100, 1),
		siRow("2", 2026, 1, "b1", "P1", 100, 1),
		{RecordID: "3", TenantID: "t", Year: 2026, MonthNum: 1, ItemCode: "P1", NetValueEGP: 40, NetQtyCases: 1},
		{RecordID: "4", TenantID: "t", Year: 2026, MonthNum: 1, CustomerName: "غير موزع على فرع", ItemCode: "P1", NetValueEGP: -10, NetQtyCases: -1, TransactionType: "مرتجع"},
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if len(rep.Branches) != 2 {
		t.Fatalf("blank branches must not be pivot rows: %+v", rep.Branches)
	}
	if rep.Unallocated.Rows != 2 || rep.Unallocated.Total.GrossValueEGP != 40 || rep.Unallocated.Total.ReturnsValueEGP != 10 {
		t.Fatalf("unallocated %+v", rep.Unallocated)
	}
	if rep.GrandTotal.GrossValueEGP != 200 {
		t.Fatalf("pivot grand total is branches only: %v", rep.GrandTotal.GrossValueEGP)
	}
	if rep.KPIs.GrossValueEGP != 240 {
		t.Fatalf("KPIs include unallocated: %v", rep.KPIs.GrossValueEGP)
	}
	for i := 0; i < 5; i++ {
		again := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: endedNow})
		if again.Branches[0].BranchKey != rep.Branches[0].BranchKey || again.Branches[1].BranchKey != rep.Branches[1].BranchKey {
			t.Fatal("branch order must be deterministic")
		}
	}
}

func TestReturnsStaleFiltersAreDroppedAndProductsFollowGroup(t *testing.T) {
	a := siRow("1", 2026, 1, "b1", "P1", 100, 1)
	a.ItemGroup = "منظفات"
	b := siRow("2", 2026, 2, "b2", "P2", 100, 1)
	b.ItemGroup = "عناية"
	recs := []domain.SellInRecord{a, b}

	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, ProductGroup: "منظفات", Product: "P2", Month: 9, Now: endedNow})
	if rep.Applied.ProductGroup != "منظفات" {
		t.Fatalf("group %q", rep.Applied.ProductGroup)
	}
	if rep.Applied.Product != "" || rep.Applied.Month != 0 {
		t.Fatalf("product outside the group and month without data must be dropped: %+v", rep.Applied)
	}
	if len(rep.ProductOptions) != 1 || rep.ProductOptions[0].Key != "P1" {
		t.Fatalf("product options limited by group: %+v", rep.ProductOptions)
	}
	if fmt.Sprint(rep.AvailableMonths) != "[1 2]" {
		t.Fatalf("available months %v", rep.AvailableMonths)
	}
}

func TestReturnsProductGroupUsesNameNotItemCode(t *testing.T) {
	r := siRow("1", 2026, 1, "b", "FGCC-0001-0002", 100, 1)
	r.ItemGroup = "FGCC-0001-0002"
	r.DepartmentAr = "منظفات الأرضيات"
	plain := siRow("2", 2026, 1, "b", "P2", 50, 1)
	plain.ItemGroup = "FGCC-0009-0001"
	rep := AggregateSellInReturns([]domain.SellInRecord{r, plain}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	names := map[string]bool{}
	for _, g := range rep.ProductGroups {
		names[g.Name] = true
		if g.Key != g.Name {
			t.Fatalf("group key/name mismatch %+v", g)
		}
	}
	if !names["منظفات الأرضيات"] {
		t.Fatalf("department name expected, got %+v", rep.ProductGroups)
	}
	for n := range names {
		if isCodeLike(n) {
			t.Fatalf("item-code prefix has a department name; raw code %q must not be shown", n)
		}
	}
	// No name source at all → the raw code is the last fallback.
	bare := siRow("3", 2026, 1, "b", "ZZ9", 10, 1)
	bare.ItemGroup = "ZZ-0001-0002"
	only := AggregateSellInReturns([]domain.SellInRecord{bare}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if len(only.ProductGroups) != 1 || only.ProductGroups[0].Name == "" {
		t.Fatalf("fallback group %+v", only.ProductGroups)
	}
}

func TestReturnsChainFilterAndDefaultChain(t *testing.T) {
	k := siRow("k", 2026, 1, "kz", "P1", 70, 1)
	k.RetailerChain = "kazyon"
	blank := siRow("f", 2026, 1, "fb", "P1", 30, 1)
	blank.RetailerChain = ""
	recs := []domain.SellInRecord{k, blank}
	all := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if all.KPIs.GrossValueEGP != 100 || len(all.Chains) != 2 {
		t.Fatalf("all chains: gross=%v chains=%+v", all.KPIs.GrossValueEGP, all.Chains)
	}
	fat := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Chain: "fathalla", Now: endedNow})
	if fat.KPIs.GrossValueEGP != 30 || fat.Applied.Chain != "fathalla" {
		t.Fatalf("blank chain rows belong to fathalla: gross=%v applied=%q", fat.KPIs.GrossValueEGP, fat.Applied.Chain)
	}
}

func TestReturnsHighRateUsesOneScale(t *testing.T) {
	if ReturnRateWarningPct >= ReturnRateErrorPct || ReturnRateErrorPct != 10 {
		t.Fatalf("thresholds %v / %v", ReturnRateWarningPct, ReturnRateErrorPct)
	}
	rep := AggregateSellInReturns([]domain.SellInRecord{siRow("1", 2026, 1, "b", "P1", 1, 1)}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if rep.Thresholds.ErrorPct != ReturnRateErrorPct || rep.Thresholds.WarningPct != ReturnRateWarningPct {
		t.Fatalf("thresholds payload %+v", rep.Thresholds)
	}
}

func TestReturnsQuantitiesRoundToTwoDecimals(t *testing.T) {
	rep := AggregateSellInReturns([]domain.SellInRecord{
		siRow("1", 2026, 1, "b", "P1", 1000, 10),
		siReturn("2", 2026, 1, "b", "P1", -434, -0.004),
		siReturn("3", 2026, 1, "b", "P1", -1, -9.006),
	}, SellInReturnsFilter{Year: 2026, Now: endedNow})
	if rep.KPIs.ReturnsQty != 9.01 {
		t.Fatalf("qty %v, want 9.01 (rounded once, not per row)", rep.KPIs.ReturnsQty)
	}
}

func TestGetSellInReturnsCached_NotLoadedAndBounded(t *testing.T) {
	c := NewClient("tashil-test", "retail", true)
	_ = c.ClearTenantData(context.Background(), "all")
	if _, err := c.GetSellInReturnsCached(context.Background(), "tenant-empty", SellInReturnsFilter{LatestYear: true}); !errors.Is(err, ErrSellInNotLoaded) {
		t.Fatalf("want ErrSellInNotLoaded, got %v", err)
	}
	c.returnsCacheMu.RLock()
	n := len(c.returnsCache)
	c.returnsCacheMu.RUnlock()
	if n != 0 {
		t.Fatalf("not-ready result must not be cached, cache has %d", n)
	}

	c.ReplaceSellInRecords("tenant-a", []domain.SellInRecord{siRow("1", 2026, 1, "b", "P1", 10, 1)})
	for i := 0; i < sellInReturnsCacheMax+20; i++ {
		if _, err := c.GetSellInReturnsCached(context.Background(), "tenant-a", SellInReturnsFilter{Year: 2026, Branch: fmt.Sprintf("x%d", i)}); err != nil {
			t.Fatal(err)
		}
	}
	c.returnsCacheMu.RLock()
	n, order := len(c.returnsCache), len(c.returnsCacheOrder)
	c.returnsCacheMu.RUnlock()
	if n > sellInReturnsCacheMax || order != n {
		t.Fatalf("cache must stay bounded: entries=%d order=%d max=%d", n, order, sellInReturnsCacheMax)
	}
}
