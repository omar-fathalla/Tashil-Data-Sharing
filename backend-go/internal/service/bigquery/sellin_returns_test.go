package bigquery

import (
	"math"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestAggregateSellInReturns_MonthlyNettingAndNegativesKept(t *testing.T) {
	recs := []domain.SellInRecord{
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: 100, NetQtyCases: 10, TransactionType: "مسحوبات بيع (Sale)"},
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: -20, NetQtyCases: -2, TransactionType: "مرتجع (Return)"},
		{Year: 2026, MonthNum: 2, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: 50, NetQtyCases: 5, TransactionType: "مسحوبات بيع (Sale)"},
		{Year: 2026, MonthNum: 2, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "صنف2", ItemCode: "P2", ItemGroup: "مجموعة2", NetValueEGP: 40, NetQtyCases: 4, TransactionType: "مسحوبات بيع (Sale)"},
		{Year: 2026, MonthNum: 3, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "صنف2", ItemCode: "P2", ItemGroup: "مجموعة2", NetValueEGP: -10, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
		// Return in March for product with no March invoice → net-negative month (kept + advisory)
		{Year: 2026, MonthNum: 3, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: -30, NetQtyCases: -3, TransactionType: "مرتجع (Return)"},
	}

	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	if len(rep.Months) != 3 || rep.Months[0] != 1 || rep.Months[2] != 3 {
		t.Fatalf("dynamic months: got %v", rep.Months)
	}
	// Yearly returns = 20+10+30 = 60; gross = 100+50+40 = 190; net = 190-60 = 130
	if math.Abs(rep.KPIs.ReturnsValueEGP-60) > 0.01 {
		t.Fatalf("returns value: got %v want 60", rep.KPIs.ReturnsValueEGP)
	}
	if math.Abs(rep.KPIs.ReturnsQty-6) > 0.01 {
		t.Fatalf("returns qty: got %v want 6", rep.KPIs.ReturnsQty)
	}
	if math.Abs(rep.KPIs.GrossValueEGP-190) > 0.01 {
		t.Fatalf("gross: got %v want 190", rep.KPIs.GrossValueEGP)
	}
	if math.Abs(rep.KPIs.NetValueEGP-130) > 0.01 {
		t.Fatalf("net: got %v want 130", rep.KPIs.NetValueEGP)
	}
	wantPct := round2((60.0 / 190.0) * 100)
	if math.Abs(rep.KPIs.ReturnPctOfGross-wantPct) > 0.01 {
		t.Fatalf("return %%: got %v want %v", rep.KPIs.ReturnPctOfGross, wantPct)
	}

	// Monthly chart has gross/returns/net for each month; Jan net = 80
	var jan, mar *SellInReturnsMonthPoint
	for i := range rep.Monthly {
		if rep.Monthly[i].MonthNum == 1 {
			jan = &rep.Monthly[i]
		}
		if rep.Monthly[i].MonthNum == 3 {
			mar = &rep.Monthly[i]
		}
	}
	if jan == nil || math.Abs(jan.NetValueEGP-80) > 0.01 || math.Abs(jan.ReturnsValueEGP-20) > 0.01 {
		t.Fatalf("jan monthly: %+v", jan)
	}
	if mar == nil || math.Abs(mar.ReturnsValueEGP-40) > 0.01 || math.Abs(mar.GrossValueEGP) > 0.01 {
		t.Fatalf("mar monthly (returns only): %+v", mar)
	}

	// Branch A March cell is return-only (30) and net negative
	var branchA *SellInReturnsBranchRow
	for i := range rep.Branches {
		if rep.Branches[i].BranchKey == "b-a" {
			branchA = &rep.Branches[i]
			break
		}
	}
	if branchA == nil {
		t.Fatal("missing branch A")
	}
	m3 := branchA.ByMonth["3"]
	if math.Abs(m3.ReturnsValueEGP-30) > 0.01 || m3.NetValueEGP >= 0 {
		t.Fatalf("branch A Mar cell: %+v", m3)
	}

	// Monthly sums add to yearly
	var sumRet float64
	for _, p := range rep.Monthly {
		sumRet += p.ReturnsValueEGP
	}
	if math.Abs(sumRet-rep.KPIs.ReturnsValueEGP) > 0.01 {
		t.Fatalf("monthly returns sum %v != yearly %v", sumRet, rep.KPIs.ReturnsValueEGP)
	}

	// Advisories / alerts intentionally empty (UI cards removed; JSON keys kept).
	if len(rep.Advisories) != 0 || len(rep.Alerts) != 0 {
		t.Fatalf("expected empty advisories/alerts, got advisories=%+v alerts=%+v", rep.Advisories, rep.Alerts)
	}

	if len(rep.FilterOptions.Branches) != 2 || len(rep.FilterOptions.ProductGroups) != 2 {
		t.Fatalf("filter options: %+v", rep.FilterOptions)
	}
}

func TestAggregateSellInReturns_MonthFilterAndMoM(t *testing.T) {
	recs := []domain.SellInRecord{
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", NetValueEGP: 100, NetQtyCases: 10},
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", NetValueEGP: -10, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
		{Year: 2026, MonthNum: 2, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", NetValueEGP: 80, NetQtyCases: 8},
		{Year: 2026, MonthNum: 2, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", NetValueEGP: -25, NetQtyCases: -2, TransactionType: "مرتجع (Return)"},
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Month: 2})
	if len(rep.Months) != 1 || rep.Months[0] != 2 {
		t.Fatalf("months: %v", rep.Months)
	}
	if math.Abs(rep.KPIs.ReturnsValueEGP-25) > 0.01 {
		t.Fatalf("Feb KPI returns: %v", rep.KPIs.ReturnsValueEGP)
	}
	if rep.KPIs.MomChangePct == nil {
		t.Fatal("expected MoM pct")
	}
	// (25-10)/10 * 100 = 150
	if math.Abs(*rep.KPIs.MomChangePct-150) > 0.01 || rep.KPIs.MomDirection != "up" {
		t.Fatalf("MoM: pct=%v dir=%s", *rep.KPIs.MomChangePct, rep.KPIs.MomDirection)
	}
	// Chart still has both months
	if len(rep.Monthly) != 2 {
		t.Fatalf("chart months: %d", len(rep.Monthly))
	}
}

func TestAggregateSellInReturns_ProductGroupFilter(t *testing.T) {
	recs := []domain.SellInRecord{
		{Year: 2026, MonthNum: 4, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف1", ItemGroup: "منظفات", NetValueEGP: -5, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
		{Year: 2026, MonthNum: 4, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف2", ItemGroup: "عناية", NetValueEGP: -7, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, ProductGroup: "منظفات"})
	if math.Abs(rep.KPIs.ReturnsValueEGP-5) > 0.01 {
		t.Fatalf("group filter returns: %v", rep.KPIs.ReturnsValueEGP)
	}
}

func TestAggregateSellInReturns_NetsByStableIdentityNotDisplayName(t *testing.T) {
	// Same branch + ItemCode; return carries a renamed ItemName — KPIs must still
	// net +80 (top products roll up by ItemCode, not display name).
	recs := []domain.SellInRecord{
		{
			Year: 2026, MonthNum: 1,
			CustomerName: "فرع أ", CustomerBranchCode: "b-a",
			ItemName: "صنف أ", ItemCode: "FG-1",
			NetValueEGP: 100, NetQtyCases: 10,
			TransactionType: "مسحوبات بيع (Sale)",
		},
		{
			Year: 2026, MonthNum: 1,
			CustomerName: "فرع أ", CustomerBranchCode: "b-a",
			ItemName: "صنف أ الجديد", ItemCode: "FG-1",
			NetValueEGP: -20, NetQtyCases: -2,
			TransactionType: "مرتجع (Return)",
		},
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	if math.Abs(rep.KPIs.NetValueEGP-80) > 0.01 {
		t.Fatalf("net: got %v want 80", rep.KPIs.NetValueEGP)
	}
	if math.Abs(rep.KPIs.ReturnsValueEGP-20) > 0.01 {
		t.Fatalf("returns: got %v want 20", rep.KPIs.ReturnsValueEGP)
	}
	if len(rep.TopReturnedProducts) != 1 || rep.TopReturnedProducts[0].ProductCode != "FG-1" {
		t.Fatalf("expected one top product FG-1, got %+v", rep.TopReturnedProducts)
	}
	if len(rep.Advisories) != 0 || len(rep.Alerts) != 0 {
		t.Fatalf("advisories/alerts must stay empty: %+v / %+v", rep.Advisories, rep.Alerts)
	}

	// Barcode-only identity (no ItemCode) should also net across renamed names.
	byBarcode := []domain.SellInRecord{
		{Year: 2026, MonthNum: 2, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "قديم", Barcode: "6220001", NetValueEGP: 50, NetQtyCases: 5},
		{Year: 2026, MonthNum: 2, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "جديد", Barcode: "6220001", NetValueEGP: -10, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
	}
	rep2 := AggregateSellInReturns(byBarcode, SellInReturnsFilter{Year: 2026, Month: 2})
	if math.Abs(rep2.KPIs.NetValueEGP-40) > 0.01 {
		t.Fatalf("barcode identity: net=%v", rep2.KPIs.NetValueEGP)
	}
	if len(rep2.TopReturnedProducts) != 1 || rep2.TopReturnedProducts[0].ReturnsValueEGP != 10 {
		t.Fatalf("barcode top product: %+v", rep2.TopReturnedProducts)
	}
}

func TestIsSellInReturn(t *testing.T) {
	if !IsSellInReturn(domain.SellInRecord{NetValueEGP: -1}) {
		t.Fatal("negative value")
	}
	if !IsSellInReturn(domain.SellInRecord{TransactionType: "مرتجع (Return)", NetValueEGP: 0}) {
		t.Fatal("return type")
	}
	if IsSellInReturn(domain.SellInRecord{NetValueEGP: 10, NetQtyCases: 1}) {
		t.Fatal("invoice")
	}
}

func TestAggregateSellInReturns_TopProductsNoAlerts(t *testing.T) {
	recs := []domain.SellInRecord{
		// P1: heavy returns → top #1
		{Year: 2026, MonthNum: 4, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف ثقيل", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: 100, NetQtyCases: 10},
		{Year: 2026, MonthNum: 4, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف ثقيل", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: -20, NetQtyCases: -2, TransactionType: "مرتجع (Return)"},
		// P2: smaller returns
		{Year: 2026, MonthNum: 4, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "صنف خفيف", ItemCode: "P2", ItemGroup: "مجموعة2", NetValueEGP: 200, NetQtyCases: 20},
		{Year: 2026, MonthNum: 4, CustomerName: "فرع ب", CustomerBranchCode: "b-b", ItemName: "صنف خفيف", ItemCode: "P2", ItemGroup: "مجموعة2", NetValueEGP: -5, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
		// Prior month smaller returns → MoM still computed on KPIs
		{Year: 2026, MonthNum: 3, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف ثقيل", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: 50, NetQtyCases: 5},
		{Year: 2026, MonthNum: 3, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف ثقيل", ItemCode: "P1", ItemGroup: "مجموعة1", NetValueEGP: -2, NetQtyCases: -1, TransactionType: "مرتجع (Return)"},
	}

	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Month: 4})
	if len(rep.TopReturnedProducts) < 2 {
		t.Fatalf("expected >=2 top products, got %+v", rep.TopReturnedProducts)
	}
	top := rep.TopReturnedProducts[0]
	if top.Rank != 1 || top.ProductCode != "P1" || math.Abs(top.ReturnsValueEGP-20) > 0.01 {
		t.Fatalf("top product: %+v", top)
	}
	if top.ShareOfReturns < 70 {
		t.Fatalf("P1 should dominate share of returns: %+v", top)
	}

	// Overall return % for April: returns 25 / gross 300 ≈ 8.3%
	if math.Abs(rep.KPIs.ReturnPctOfGross-round2(25.0/300.0*100)) > 0.05 {
		t.Fatalf("kpi return pct: %v", rep.KPIs.ReturnPctOfGross)
	}
	if rep.KPIs.MomChangePct == nil || *rep.KPIs.MomChangePct < 100 {
		t.Fatalf("expected MoM spike on KPI, got %+v", rep.KPIs)
	}
	if len(rep.Alerts) != 0 || len(rep.Advisories) != 0 {
		t.Fatalf("alerts/advisories must be empty (cards removed), got alerts=%+v advisories=%+v", rep.Alerts, rep.Advisories)
	}
}

func TestAggregateSellInReturns_HighReturnPctNoAlertPayload(t *testing.T) {
	recs := []domain.SellInRecord{
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف", ItemCode: "X1", NetValueEGP: 100, NetQtyCases: 10},
		{Year: 2026, MonthNum: 1, CustomerName: "فرع أ", CustomerBranchCode: "b-a", ItemName: "صنف", ItemCode: "X1", NetValueEGP: -15, NetQtyCases: -2, TransactionType: "مرتجع (Return)"},
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026, Month: 1})
	if math.Abs(rep.KPIs.ReturnPctOfGross-15) > 0.05 {
		t.Fatalf("expected 15%% return pct on KPI, got %v", rep.KPIs.ReturnPctOfGross)
	}
	if len(rep.Alerts) != 0 {
		t.Fatalf("threshold alerts omitted from payload, got %+v", rep.Alerts)
	}
}

func avocadoRow(month int, val, qty float64, tx, loc string) domain.SellInRecord {
	return domain.SellInRecord{
		Year: 2026, MonthNum: month, CustomerName: "مخزن الافوجادو", CustomerBranchCode: "fat_auto_671c5cca",
		ItemCode: "FG-AVO-1", ItemName: "صنف", NetValueEGP: val, NetQtyCases: qty, TransactionType: tx, LocationCode: loc,
	}
}

const (
	txSale   = "مسحوبات بيع (Sale)"
	txReturn = "مرتجع (Return)"
)

func TestAggregateSellInReturns_AvocadoDuplicateInvoiceReversal(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(6, 985836.4, 100, txSale, "AL-SHIP DT"),
		avocadoRow(6, 985836.4, 100, txSale, "AL-SHIP DT"),
		avocadoRow(6, -985836.4, -100, txReturn, "AL-SHIP DT"),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	k := rep.KPIs
	if k.ReturnsValueEGP != 0 || k.ReturnsQty != 0 {
		t.Fatalf("reversal must not count as return: %+v", k)
	}
	if math.Abs(k.NetValueEGP-985836.4) > 0.01 {
		t.Fatalf("net must stay one sale: %v", k.NetValueEGP)
	}
	if math.Abs(k.GrossValueEGP-985836.4) > 0.01 {
		t.Fatalf("gross must be one sale (duplicate netted out): %v", k.GrossValueEGP)
	}
	if math.Abs(k.ReversalsValueEGP-985836.4) > 0.01 || math.Abs(k.ReversalsQty-100) > 0.01 {
		t.Fatalf("reversal reported separately: %+v", k)
	}
	cell := rep.Branches[0].ByMonth["6"]
	if cell.ReturnsValueEGP != 0 || math.Abs(cell.ReversalsValueEGP-985836.4) > 0.01 || math.Abs(cell.NetValueEGP-985836.4) > 0.01 {
		t.Fatalf("cell: %+v", cell)
	}
	if rep.GrandTotal.ReversalsValueEGP != k.ReversalsValueEGP || rep.ColumnTotals["6"].ReversalsValueEGP != k.ReversalsValueEGP {
		t.Fatalf("totals: %+v %+v", rep.GrandTotal, rep.ColumnTotals["6"])
	}
	if len(rep.Monthly) != 1 || rep.Monthly[0].ReversalsValueEGP != k.ReversalsValueEGP || rep.Monthly[0].ReturnsValueEGP != 0 {
		t.Fatalf("monthly: %+v", rep.Monthly)
	}
	if len(rep.TopReturnedProducts) != 0 {
		t.Fatalf("reversals must not appear as returned products: %+v", rep.TopReturnedProducts)
	}
}

func TestAggregateSellInReturns_AvocadoRealDamageReturnStillCounts(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(6, 985836.4, 100, txSale, "AL-SHIP DT"),
		avocadoRow(6, 985836.4, 100, txSale, "AL-SHIP DT"),
		avocadoRow(6, -985836.4, -100, txReturn, "al-ship dt"),
		avocadoRow(6, 7132.7, 7, txSale, "AL-FG"),
		avocadoRow(6, -7132.7, -7, txReturn, "AL-DMG"),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	k := rep.KPIs
	if math.Abs(k.ReturnsValueEGP-7132.7) > 0.01 || math.Abs(k.ReturnsQty-7) > 0.01 {
		t.Fatalf("DMG return must count: %+v", k)
	}
	if math.Abs(k.ReversalsValueEGP-985836.4) > 0.01 {
		t.Fatalf("reversals: %+v", k)
	}
	if math.Abs(k.NetValueEGP-985836.4) > 0.01 {
		t.Fatalf("net: %v", k.NetValueEGP)
	}
	if math.Abs(k.GrossValueEGP-(985836.4+7132.7)) > 0.01 {
		t.Fatalf("gross: %v", k.GrossValueEGP)
	}
}

func TestAggregateSellInReturns_ShipDTReversalWithoutDuplicateSale(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(7, 575196.8, 50, txSale, "AL-SHIP DT"),
		avocadoRow(7, -575196.8, -50, txReturn, "AL-SHIP DT"),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	k := rep.KPIs
	if k.ReturnsValueEGP != 0 || k.GrossValueEGP != 0 || k.NetValueEGP != 0 || math.Abs(k.ReversalsValueEGP-575196.8) > 0.01 {
		t.Fatalf("invoice and its cancellation must net out: %+v", k)
	}
}

func TestAggregateSellInReturns_ValueMatchRuleOnLegacyRowsWithoutLocation(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(6, 1000, 10, txSale, ""),
		avocadoRow(6, 1000, 10, txSale, ""),
		avocadoRow(6, -1000, -10, txReturn, ""),
		// Different value: a genuine return even though location is unknown.
		avocadoRow(6, -250, -2, txReturn, ""),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	k := rep.KPIs
	if math.Abs(k.ReturnsValueEGP-250) > 0.01 || math.Abs(k.ReturnsQty-2) > 0.01 {
		t.Fatalf("only the non-matching credit note is a return: %+v", k)
	}
	if math.Abs(k.ReversalsValueEGP-1000) > 0.01 {
		t.Fatalf("reversals: %+v", k)
	}
	if math.Abs(k.GrossValueEGP-1000) > 0.01 || math.Abs(k.NetValueEGP-750) > 0.01 {
		t.Fatalf("gross/net: %+v", k)
	}
}

func TestAggregateSellInReturns_ValueMatchNeedsDuplicatedSaleSameMonthAndBranch(t *testing.T) {
	cases := map[string][]domain.SellInRecord{
		"single sale": {
			avocadoRow(6, 1000, 10, txSale, ""),
			avocadoRow(6, -1000, -10, txReturn, ""),
		},
		"other month": {
			avocadoRow(5, 1000, 10, txSale, ""),
			avocadoRow(5, 1000, 10, txSale, ""),
			avocadoRow(6, -1000, -10, txReturn, ""),
		},
		"other qty": {
			avocadoRow(6, 1000, 10, txSale, ""),
			avocadoRow(6, 1000, 10, txSale, ""),
			avocadoRow(6, -1000, -9, txReturn, ""),
		},
	}
	for name, recs := range cases {
		rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
		if rep.KPIs.ReversalsValueEGP != 0 || math.Abs(rep.KPIs.ReturnsValueEGP-1000) > 0.01 {
			t.Fatalf("%s: must stay a real return: %+v", name, rep.KPIs)
		}
	}
	other := avocadoRow(6, 1000, 10, txSale, "")
	other.CustomerBranchCode, other.CustomerName = "other", "فرع آخر"
	rep := AggregateSellInReturns([]domain.SellInRecord{
		avocadoRow(6, 1000, 10, txSale, ""), other, avocadoRow(6, -1000, -10, txReturn, ""),
	}, SellInReturnsFilter{Year: 2026})
	if rep.KPIs.ReversalsValueEGP != 0 || math.Abs(rep.KPIs.ReturnsValueEGP-1000) > 0.01 {
		t.Fatalf("different branches are not duplicates: %+v", rep.KPIs)
	}
}

func TestAggregateSellInReturns_ValueMatchKeepsOneCopyOfSale(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(6, 1000, 10, txSale, ""),
		avocadoRow(6, 1000, 10, txSale, ""),
		avocadoRow(6, -1000, -10, txReturn, ""),
		avocadoRow(6, -1000, -10, txReturn, ""),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	if math.Abs(rep.KPIs.ReversalsValueEGP-1000) > 0.01 || math.Abs(rep.KPIs.ReturnsValueEGP-1000) > 0.01 {
		t.Fatalf("second credit note stays a return: %+v", rep.KPIs)
	}
	if math.Abs(rep.KPIs.NetValueEGP) > 0.01 {
		t.Fatalf("net unchanged: %v", rep.KPIs.NetValueEGP)
	}
}

func TestAggregateSellInReturns_DMGReturnMatchingDuplicatedSaleStaysReturnWhenLocationKnown(t *testing.T) {
	recs := []domain.SellInRecord{
		avocadoRow(6, 1000, 10, txSale, "AL-FG"),
		avocadoRow(6, 1000, 10, txSale, "AL-FG"),
		avocadoRow(6, -1000, -10, txReturn, "AL-DMG"),
	}
	rep := AggregateSellInReturns(recs, SellInReturnsFilter{Year: 2026})
	if rep.KPIs.ReversalsValueEGP != 0 || math.Abs(rep.KPIs.ReturnsValueEGP-1000) > 0.01 {
		t.Fatalf("explicit DMG location is a real return: %+v", rep.KPIs)
	}
}

func TestIsInvoiceReversalLocation(t *testing.T) {
	for code, want := range map[string]bool{
		"AL-SHIP DT": true, "al-ship dt": true, " ALX-SHIP  DT ": true, "AL-DMG": false, "AL-FG": false, "": false, "SHIP DT": false,
	} {
		if got := IsInvoiceReversalLocation(code); got != want {
			t.Errorf("%q: got %v want %v", code, got, want)
		}
	}
}
