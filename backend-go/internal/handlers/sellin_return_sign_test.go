package handlers

import (
	"math"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

// signFixture mixes the two stored return styles seen in production: 2025 «مرتجع» rows with a
// positive value and positive cases, and 2026 rows with positive cases but a negative value.
func signFixture() []domain.SellInRecord {
	sale := func(month int, v, q float64) domain.SellInRecord {
		return domain.SellInRecord{Year: 2025, MonthNum: month, RetailerChain: "fathalla", CustomerName: "فرع 1", CustomerBranchCode: "B1",
			ItemCode: "P1", ItemName: "صنف 1", NetValueEGP: v, NetQtyCases: q, TransactionType: "مسحوبات بيع (Sale)"}
	}
	positiveReturn := sale(1, 30, 3)
	positiveReturn.TransactionType = "مرتجع (Return)"
	mixedReturn := sale(2, -20, 2)
	mixedReturn.TransactionType = ""
	return []domain.SellInRecord{sale(1, 100, 10), positiveReturn, sale(2, 80, 8), mixedReturn}
}

func TestSellInTotalsSignReturns(t *testing.T) {
	tot, groups := sellInTotalsAndChainsFromRecords(signFixture(), "")
	// net = 100 − 30 + 80 − 20 = 130; cases = 10 − 3 + 8 − 2 = 13
	if math.Abs(tot.NetValue-130) > 1e-9 || math.Abs(tot.Cases-13) > 1e-9 {
		t.Fatalf("net=%v cases=%v, want 130 / 13", tot.NetValue, tot.Cases)
	}
	if len(groups) != 1 || math.Abs(groups[0].NetValue-130) > 1e-9 || math.Abs(groups[0].Cases-13) > 1e-9 {
		t.Fatalf("by-chain = %+v, want fathalla 130 / 13", groups)
	}
	assertCardReconciles(t, "signed returns", buildSellInRecordsResponse(tot, nil, int(tot.Count), 50, 0))
}

func TestSellInMonthlySignsReturns(t *testing.T) {
	pts := aggregateSellInMonthly(signFixture())
	want := map[string]float64{"2025-01": 70, "2025-02": 60}
	if len(pts) != 2 {
		t.Fatalf("points=%+v", pts)
	}
	for _, p := range pts {
		if p.NetValueEGP != want[p.MonthKey] {
			t.Errorf("%s net=%v, want %v", p.MonthKey, p.NetValueEGP, want[p.MonthKey])
		}
	}
}

// Returns, Sell-In and the Returns page net must agree on the same rows.
func TestSellInNetMatchesReturnsReport(t *testing.T) {
	recs := signFixture()
	tot := sellInTotalsFromRecords(recs)
	rep := bigquery.AggregateSellInReturns(recs, bigquery.SellInReturnsFilter{Year: 2025})
	if math.Abs(rep.KPIs.NetValueEGP-round2(tot.NetValue)) > 0.005 {
		t.Fatalf("returns page net %v != sell-in net %v", rep.KPIs.NetValueEGP, tot.NetValue)
	}
	if math.Abs(rep.KPIs.ReturnsValueEGP-50) > 0.005 {
		t.Fatalf("returns %v, want 50", rep.KPIs.ReturnsValueEGP)
	}
}

func TestSellInTotalsSQLSignsReturns(t *testing.T) {
	totals, groups, _, _ := bqsink.SellInTotalsSQL("`p.d.t`", bqsink.SellInTotalsQuery{TenantID: "tenant-adeco"})
	signedNet := bqsink.SignedSellInSQL("net_value_egp") + " AS net0"
	signedQty := bqsink.SignedSellInSQL("net_qty_cases") + " AS q0"
	for _, sql := range []string{totals, groups} {
		if !strings.Contains(sql, signedNet) || !strings.Contains(sql, signedQty) {
			t.Fatalf("totals SQL does not sign returns:\n%s", sql)
		}
		if !strings.Contains(sql, "STRPOS(IFNULL(transaction_type, ''), 'مرتجع') > 0") {
			t.Fatalf("return predicate missing the «مرتجع» type")
		}
	}
	if strings.Contains(totals, "SUM(IFNULL(weight_tons, 0))") {
		t.Fatalf("tons are summed unsigned")
	}
}
