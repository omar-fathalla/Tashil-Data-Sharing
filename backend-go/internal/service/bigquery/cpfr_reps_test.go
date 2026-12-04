package bigquery

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestCPFRPlaceholderRepIsNotARep(t *testing.T) {
	rows := []domain.SellInRecord{
		cpfrSellIn("a", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 10, 1000),
		cpfrSellIn("b", "fathalla", 2026, 1, "CIR", "فيبا 1 لتر", 5, 500),
		cpfrSellIn("c", "fathalla", 2026, 1, "ALX", "فيبا 2 لتر", 5, 500),
	}
	for i := range rows {
		rows[i].SalesRep = domain.ChainSalesTeamPlaceholder
	}
	rows[2].SalesRep = ""
	p := cpfrDash(t, newCPFRTestClient(t, nil, rows), CPFRFilter{Year: 2026})
	if len(p.SalesRepScorecards) != 0 || p.ActiveRepsCount != 0 || p.RepDataAvailable {
		t.Fatalf("placeholder / blank reps must not be listed: reps=%d active=%d available=%v",
			len(p.SalesRepScorecards), p.ActiveRepsCount, p.RepDataAvailable)
	}
	if p.Summary.SellInNetEGP != 2000 || len(p.RegionPerformances) != 2 {
		t.Fatalf("rows without a rep must still count in totals and regions: %+v", p.Summary)
	}
}

func TestCPFRRealRepsAreListed(t *testing.T) {
	rows := []domain.SellInRecord{
		cpfrSellIn("a", "fathalla", 2026, 1, "ALX", "فيبا 1 لتر", 10, 1000),
		cpfrSellIn("b", "fathalla", 2026, 1, "CIR", "فيبا 1 لتر", 5, 500),
		cpfrSellIn("c", "fathalla", 2026, 1, "CIR", "فيبا 2 لتر", 5, 500),
	}
	rows[2].SalesRep = domain.ChainSalesTeamPlaceholder
	p := cpfrDash(t, newCPFRTestClient(t, nil, rows), CPFRFilter{Year: 2026})
	if !p.RepDataAvailable || len(p.SalesRepScorecards) != 2 || p.ActiveRepsCount != 2 {
		t.Fatalf("two real reps expected: reps=%d active=%d available=%v",
			len(p.SalesRepScorecards), p.ActiveRepsCount, p.RepDataAvailable)
	}
	for _, r := range p.SalesRepScorecards {
		if !domain.IsRealSalesRep(r.SalesRep) {
			t.Fatalf("placeholder leaked into scorecards: %q", r.SalesRep)
		}
	}
}

func TestIsRealSalesRep(t *testing.T) {
	for name, want := range map[string]bool{
		"": false, "  ": false, domain.ChainSalesTeamPlaceholder: false, " فريق مبيعات السلاسل ": false,
		"غير محدد": false, "أحمد علي": true,
	} {
		if got := domain.IsRealSalesRep(name); got != want {
			t.Errorf("IsRealSalesRep(%q)=%v want %v", name, got, want)
		}
	}
}
