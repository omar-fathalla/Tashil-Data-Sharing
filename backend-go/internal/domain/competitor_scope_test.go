package domain

import "testing"

func compFact(chain, date, scope string) SellOutFact {
	return SellOutFact{RetailerChain: chain, TransactionDate: date, Supplier: "مثال مورد", CompetitorScope: scope}
}

func ownFact(chain, date string) SellOutFact {
	return SellOutFact{RetailerChain: chain, TransactionDate: date, IsOwnBrand: true, Supplier: "ادكو (1)"}
}

func TestCompetitorBranchLevelPerChainMonth(t *testing.T) {
	facts := []SellOutFact{
		// 2026-01: legacy rows only.
		compFact("fathalla", "2026-01-31", ""),
		compFact("fathalla", "2026-01-31", ""),
		// 2026-02: branch rows only.
		compFact("fathalla", "2026-02-28", "branch"),
		compFact("fathalla", "2026-02-28", "branch"),
		// 2026-03: mixed.
		compFact("fathalla", "2026-03-31", "branch"),
		compFact("fathalla", "2026-03-31", ""),
		// own rows never count, a month with own rows only has no competitor data.
		ownFact("fathalla", "2026-04-30"),
		// another chain, branch-level.
		compFact("gomla", "2026-01-31", "branch"),
		// a blank supplier is an own row, whatever its scope.
		{RetailerChain: "fathalla", TransactionDate: "2026-02-28", Supplier: " ", CompetitorScope: ""},
	}
	cases := []struct {
		chain, month string
		want         bool
	}{
		{"fathalla", "2026-01", false},
		{"fathalla", "2026-02", true},
		{"fathalla", "2026-03", false},
		{"fathalla", "2026-04", false},
		{"fathalla", "2026-05", false},
		{"gomla", "2026-01", true},
		{"FATHALLA", "2026-02", true},
	}
	for _, c := range cases {
		if got := CompetitorBranchLevel(facts, c.chain, c.month); got != c.want {
			t.Errorf("CompetitorBranchLevel(%s, %s) = %v, want %v", c.chain, c.month, got, c.want)
		}
	}
}

func TestCompetitorBranchLevelPeriodSpanningMonths(t *testing.T) {
	ix := NewCompetitorScopeIndex([]SellOutFact{
		compFact("fathalla", "2026-01-31", ""),
		compFact("fathalla", "2026-02-28", "branch"),
		compFact("fathalla", "2026-03-31", "branch"),
		ownFact("fathalla", "2026-04-30"),
	})
	if ix.BranchLevelPeriod("fathalla", []string{"2026-01", "2026-02"}) {
		t.Error("a period spanning a legacy and a branch month is not branch-level")
	}
	if !ix.BranchLevelPeriod("fathalla", []string{"2026-02", "2026-03"}) {
		t.Error("two branch months are branch-level")
	}
	if !ix.BranchLevelPeriod("fathalla", []string{"2026-02", "2026-04"}) {
		t.Error("a month without competitor rows does not count against the period")
	}
	if ix.BranchLevelPeriod("fathalla", []string{"2026-04"}) {
		t.Error("a period without any competitor row is not branch-level")
	}
	if ix.BranchLevelPeriod("fathalla", nil) {
		t.Error("every month on record includes the legacy month")
	}
	if ix.BranchLevelPeriod("", []string{"2026-01", "2026-02"}) {
		t.Error("an empty chain means every chain: the legacy month still counts")
	}
	var nilIx *CompetitorScopeIndex
	if nilIx.BranchLevel("fathalla", "2026-02") || nilIx.BranchLevelPeriod("fathalla", []string{"2026-02"}) {
		t.Error("a nil index is legacy")
	}
}

func TestMonthsBetween(t *testing.T) {
	got := MonthsBetween("2025-11-15", "2026-02-01")
	want := []string{"2025-11", "2025-12", "2026-01", "2026-02"}
	if len(got) != len(want) {
		t.Fatalf("got %v want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("got %v want %v", got, want)
		}
	}
	if MonthsBetween("2026-13-01", "") != nil {
		t.Error("a malformed month must return nil")
	}
	if n := len(MonthsBetween("", "")); n != 101*12 {
		t.Errorf("open period = %d months", n)
	}
}
