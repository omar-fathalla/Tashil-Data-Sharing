package domain

import (
	"strings"
	"testing"
)

func TestDaysInMonth(t *testing.T) {
	cases := []struct {
		year, month, want int
	}{
		{2026, 1, 31}, {2026, 2, 28}, {2024, 2, 29}, {2100, 2, 28}, {2000, 2, 29},
		{2026, 4, 30}, {2026, 12, 31}, {2026, 0, 0}, {2026, 13, 0},
	}
	for _, c := range cases {
		if got := DaysInMonth(c.year, c.month); got != c.want {
			t.Errorf("DaysInMonth(%d,%d)=%d want %d", c.year, c.month, got, c.want)
		}
	}
}

func TestCalendarDaysCovered(t *testing.T) {
	if got := CalendarDaysCovered([]string{"2026-01", "2026-02", "2026-03"}, "", ""); got != 31+28+31 {
		t.Fatalf("Jan-Mar 2026 = %d want 90", got)
	}
	if got := CalendarDaysCovered([]string{"2024-02"}, "", ""); got != 29 {
		t.Fatalf("leap Feb = %d want 29", got)
	}
	if got := CalendarDaysCovered([]string{"2026-03"}, "2026-03-10", "2026-03-19"); got != 10 {
		t.Fatalf("clipped March = %d want 10", got)
	}
	if got := CalendarDaysCovered([]string{"2026-03", "2026-04"}, "2026-03-25", ""); got != 7+30 {
		t.Fatalf("start-clipped = %d want 37", got)
	}
	if got := CalendarDaysCovered([]string{"bad", "2026-05"}, "", "2026-04-30"); got != 0 {
		t.Fatalf("months outside end date contribute 0, got %d", got)
	}
}

func TestVelocityPerDay(t *testing.T) {
	if got := VelocityPerDay(280, 28); got != 10 {
		t.Fatalf("got %v", got)
	}
	if got := VelocityPerDay(100, 0); got != 0 {
		t.Fatalf("zero days must give 0, got %v", got)
	}
	if got := VelocityPerDay(100, 31); got != 3.2 {
		t.Fatalf("got %v want 3.2", got)
	}
}

func TestDetermineStoreTierMonthly(t *testing.T) {
	cases := []struct {
		total  float64
		months int
		want   string
	}{
		{600000, 1, "Tier A"},
		{1200000, 3, "Tier B"}, // 400k / month: a 3-month total of 1.2M is not Tier A
		{1800000, 3, "Tier A"},
		{899999, 3, "Tier C"},
		{900000, 3, "Tier B"},
		{5000000, 12, "Tier B"}, // ~416k / month over a full year, not Tier A
		{3000000, 12, "Tier C"},
		{100, 0, "Tier C"},
	}
	for _, c := range cases {
		if got := DetermineStoreTierMonthly(c.total, c.months); got != c.want {
			t.Errorf("DetermineStoreTierMonthly(%v,%d)=%s want %s", c.total, c.months, got, c.want)
		}
	}
	rule := StoreTierRule()
	if rule.Basis != "monthly_average_revenue" || rule.TierAMin != 600000 || rule.TierBMin != 300000 {
		t.Fatalf("rule = %+v", rule)
	}
	if !strings.Contains(rule.DescribeAR, "متوسط") {
		t.Fatalf("rule description must name the monthly average: %s", rule.DescribeAR)
	}
}

func TestIsUnallocatedStore(t *testing.T) {
	yes := [][2]string{
		{"fat_unallocated", "غير موزع على فرع"},
		{"bet_unallocated", ""},
		{"", "غير موزع علي فرع"},
		{"x", " غير  موزع على فرع "},
	}
	for _, c := range yes {
		if !IsUnallocatedStore(c[0], c[1]) {
			t.Errorf("IsUnallocatedStore(%q,%q) = false", c[0], c[1])
		}
	}
	no := [][2]string{
		{"fat_smouha", "سموحة"},
		{"unallocated_branch_1", "فرع عادي"},
		{"", ""},
	}
	for _, c := range no {
		if IsUnallocatedStore(c[0], c[1]) {
			t.Errorf("IsUnallocatedStore(%q,%q) = true", c[0], c[1])
		}
	}
}

func TestCanonicalChainKeyAndArabicLabel(t *testing.T) {
	for _, raw := range []string{"beet-elgomla", "beet_elgomla", "Beet_ElGomla ", "beet elgomla", "beet--elgomla"} {
		if got := CanonicalChainKey(raw); got != "beet-elgomla" {
			t.Errorf("CanonicalChainKey(%q)=%q", raw, got)
		}
	}
	if CanonicalChainKey("all") != "" || CanonicalChainKey("الكل") != "" {
		t.Fatal("sentinels must map to empty")
	}
	if got := CanonicalChainKey("chain-1080314"); got != "chain-1080314" {
		t.Fatalf("got %q", got)
	}
	if got := ArabicChainLabel("بيت الجملة (Beet El Gomla)"); got != "بيت الجملة" {
		t.Fatalf("got %q", got)
	}
	if got := ArabicChainLabel("أسواق فتح الله (Fathalla)"); got != "أسواق فتح الله" {
		t.Fatalf("got %q", got)
	}
	if got := ArabicChainLabel("Metro"); got != "Metro" {
		t.Fatalf("Latin-only labels stay: %q", got)
	}
	if got := ArabicChainLabel("سلسلة (فرع ٢)"); got != "سلسلة (فرع ٢)" {
		t.Fatalf("Arabic parentheticals stay: %q", got)
	}
}

func TestRankStoresStableTieBreak(t *testing.T) {
	stores := []StoreBenchmarkItem{
		{StoreID: "c", TotalRevenue: 100, TotalUnits: 5},
		{StoreID: "b", TotalRevenue: 100, TotalUnits: 9},
		{StoreID: "a", TotalRevenue: 100, TotalUnits: 5},
		{StoreID: "z", TotalRevenue: 300, TotalUnits: 1},
	}
	for round := 0; round < 3; round++ {
		cp := append([]StoreBenchmarkItem(nil), stores...)
		if round == 1 {
			cp[0], cp[3] = cp[3], cp[0]
		}
		if round == 2 {
			cp[1], cp[2] = cp[2], cp[1]
		}
		RankStores(cp)
		got := []string{}
		for i, s := range cp {
			got = append(got, s.StoreID)
			if s.Rank != i+1 {
				t.Fatalf("rank %d at index %d", s.Rank, i)
			}
		}
		if strings.Join(got, ",") != "z,b,a,c" {
			t.Fatalf("round %d order %v want z,b,a,c", round, got)
		}
	}
}

func TestSummarizeTiers(t *testing.T) {
	got := SummarizeTiers([]StoreBenchmarkItem{
		{Tier: "Tier A", TotalRevenue: 10}, {Tier: "Tier A", TotalRevenue: 5},
		{Tier: "Tier C", TotalRevenue: 1},
	})
	if len(got) != 3 || got[0].Stores != 2 || got[0].TotalRevenue != 15 || got[1].Stores != 0 || got[2].Stores != 1 {
		t.Fatalf("got %+v", got)
	}
}

func TestValidateStoreMatrixPeriod(t *testing.T) {
	ok := []struct {
		y, m, sm   int
		start, end string
	}{
		{0, 0, 0, "", ""}, {2026, 2, 0, "", ""}, {0, 12, 0, "", ""},
		{2026, 0, 2025, "2026-01-01", "2026-03-31"},
	}
	for _, c := range ok {
		if err := ValidateStoreMatrixPeriod(c.y, c.m, c.sm, c.start, c.end); err != nil {
			t.Errorf("%+v: unexpected %v", c, err)
		}
	}
	bad := []struct {
		y, m, sm   int
		start, end string
	}{
		{2026, 13, 0, "", ""}, {2026, -1, 0, "", ""}, {26, 1, 0, "", ""},
		{3000, 0, 0, "", ""}, {2026, 0, 99, "", ""}, {2026, 0, 0, "2026-1-1", ""},
		{2026, 0, 0, "", "2026-02-30"},
	}
	for _, c := range bad {
		if err := ValidateStoreMatrixPeriod(c.y, c.m, c.sm, c.start, c.end); err == nil {
			t.Errorf("%+v: expected an error", c)
		}
	}
}
