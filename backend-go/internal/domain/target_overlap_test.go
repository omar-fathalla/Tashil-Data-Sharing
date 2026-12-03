package domain

import "testing"

func TestTargetOverlapWarnings(t *testing.T) {
	targets := []TargetRecord{
		{ID: "all", TargetType: "sell_out", RetailerChain: "fathalla", Year: 2026, TargetRevenueEGP: 200_000_000},
		{ID: "share", TargetType: "sell_out", RetailerChain: "Fathalla", Year: 2026, BranchName: "فتح الله - الرحاب", Origin: "market_share", TargetRevenueEGP: 235_098_977.57},
		{ID: "monthly", TargetType: "sell_out", RetailerChain: "fathalla", Year: 2026, Month: 3, TargetRevenueEGP: 10},
		{ID: "next", TargetType: "sell_out", RetailerChain: "fathalla", Year: 2027, TargetRevenueEGP: 190_000_000},
		{ID: "other-chain", TargetType: "sell_out", RetailerChain: "beet_elgomla", Year: 2026, TargetRevenueEGP: 1},
		{ID: "b1", TargetType: "sell_out", RetailerChain: "carrefour", Year: 2026, BranchName: "A"},
		{ID: "b2", TargetType: "sell_out", RetailerChain: "carrefour", Year: 2026, BranchName: "B"},
		{ID: "derived", TargetType: "sell_in", RetailerChain: "fathalla", Year: 2026, Derived: true},
		{ID: "derived2", TargetType: "sell_in", RetailerChain: "fathalla", Year: 2026, Derived: true},
	}
	w := TargetOverlapWarnings(targets)
	if len(w) != 1 {
		t.Fatalf("only the Fathalla 2026 yearly pair overlaps: %+v", w)
	}
	got := w[0]
	if got.Year != 2026 || len(got.TargetIDs) != 2 || got.TargetIDs[0] != "all" || got.TargetIDs[1] != "share" {
		t.Fatalf("warning = %+v", got)
	}
	if got.TotalTargetRevenueEGP != 435_098_977.57 || got.Message == "" {
		t.Fatalf("warning carries the double-counted total and a message: %+v", got)
	}
}

func TestTargetOverlapWarningsCategoryScopes(t *testing.T) {
	w := TargetOverlapWarnings([]TargetRecord{
		{ID: "c1", TargetType: "sell_out", RetailerChain: "x", Year: 2026, Category: "عناية"},
		{ID: "c2", TargetType: "sell_out", RetailerChain: "x", Year: 2026, Category: "منظفات"},
	})
	if len(w) != 0 {
		t.Fatalf("disjoint categories do not overlap: %+v", w)
	}
	w = TargetOverlapWarnings([]TargetRecord{
		{ID: "c1", TargetType: "sell_out", RetailerChain: "x", Year: 2026, Category: "عناية"},
		{ID: "c3", TargetType: "sell_out", RetailerChain: "x", Year: 2026, Category: "كل الفئات"},
	})
	if len(w) != 1 {
		t.Fatalf("an all-categories target overlaps a category target: %+v", w)
	}
}
