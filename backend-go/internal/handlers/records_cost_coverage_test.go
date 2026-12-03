package handlers

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestRepricedCoverageStartsAtThePriceList(t *testing.T) {
	cases := []struct {
		eff, min, max string
		cost          bool
		want          domain.CostCoverage
	}{
		{"2026-08-01", "2026-01-03", "2026-10-30", true, domain.CostCoverage{From: "2026-08", To: "2026-10"}},
		{"", "2026-01-03", "2026-10-30", true, domain.CostCoverage{From: "2026-01", To: "2026-10"}},
		{"2026-08-01", "2026-09-01", "2026-10-30", true, domain.CostCoverage{From: "2026-09", To: "2026-10"}},
		{"2026-08-01", "2026-01-03", "2026-07-30", true, domain.CostCoverage{}},
		{"2026-08-01", "2026-01-03", "2026-10-30", false, domain.CostCoverage{}},
	}
	for _, c := range cases {
		if got := repricedCoverage(c.eff, c.min, c.max, c.cost); got != c.want {
			t.Fatalf("repricedCoverage(%q,%q,%q,%v) = %+v, want %+v", c.eff, c.min, c.max, c.cost, got, c.want)
		}
	}
	var cov domain.CostCoverage
	for _, d := range []string{"2026-09-15", "2026-08-02", "", "2026-10-01"} {
		cov.Add(d)
	}
	if cov != (domain.CostCoverage{From: "2026-08", To: "2026-10"}) {
		t.Fatalf("CostCoverage.Add = %+v", cov)
	}
}
