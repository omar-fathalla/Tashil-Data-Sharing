package bigquery

import (
	"context"
	"fmt"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func smFact(tenant, chain, storeID, storeName, id, date string, rev float64, units int) domain.SellOutFact {
	return domain.SellOutFact{
		RecordID: id, TenantID: tenant, RetailerChain: chain, StoreID: storeID,
		StoreName: storeName, Barcode: "6220000000001", SKUName: "Item 1",
		QuantitySold: units, NetRevenue: rev, TransactionDate: date, IsOwnBrand: true,
	}
}

func loadMatrix(t *testing.T, facts []domain.SellOutFact, tn string, f StoreMatrixFilter) *domain.StoreMatrixResult {
	t.Helper()
	ctx := context.Background()
	c := NewClient("p", "d", true)
	if err := c.ReplaceTenantFacts(ctx, tn, facts); err != nil {
		t.Fatal(err)
	}
	res, err := c.GetStoreMatrix(ctx, tn, f)
	if err != nil {
		t.Fatal(err)
	}
	return res
}

func storeByID(res *domain.StoreMatrixResult, id string) *domain.StoreBenchmarkItem {
	for i := range res.Stores {
		if res.Stores[i].StoreID == id {
			return &res.Stores[i]
		}
	}
	return nil
}

// Velocity uses the calendar days of the months the store has data in — not the
// number of distinct transaction dates and not a fixed 30.
func TestStoreMatrixVelocityUsesCalendarDays(t *testing.T) {
	tn := "tenant-sm-velocity"
	facts := []domain.SellOutFact{
		// Monthly upload: one row per month, dated the 1st.
		smFact(tn, "gomla", "s_feb", "فرع فبراير", "f1", "2026-02-01", 1000, 280),
		smFact(tn, "gomla", "s_two", "فرع شهرين", "t1", "2026-01-01", 1000, 310),
		smFact(tn, "gomla", "s_two", "فرع شهرين", "t2", "2026-03-01", 1000, 310),
		smFact(tn, "gomla", "s_leap", "فرع كبيس", "l1", "2024-02-15", 1000, 290),
	}
	res := loadMatrix(t, facts, tn, StoreMatrixFilter{})

	feb := storeByID(res, "s_feb")
	if feb == nil || feb.DaysCovered != 28 || feb.VelocityUnitsPerDay != 10 {
		t.Fatalf("feb 2026: %+v", feb)
	}
	two := storeByID(res, "s_two")
	if two == nil || two.DaysCovered != 62 || two.VelocityUnitsPerDay != 10 || two.MonthsWithData != 2 {
		t.Fatalf("jan+mar: %+v", two)
	}
	leap := storeByID(res, "s_leap")
	if leap == nil || leap.DaysCovered != 29 || leap.VelocityUnitsPerDay != 10 {
		t.Fatalf("feb 2024: %+v", leap)
	}

	clipped := loadMatrix(t, facts, tn, StoreMatrixFilter{StartDate: "2026-02-01", EndDate: "2026-02-14"})
	feb = storeByID(clipped, "s_feb")
	if feb == nil || feb.DaysCovered != 14 || feb.VelocityUnitsPerDay != 20 {
		t.Fatalf("clipped feb: %+v", feb)
	}
}

// Tiers use monthly average revenue: a 3-month total of 1.2M EGP (400k / month)
// is Tier B even though the total is above the 600k threshold.
func TestStoreMatrixTierUsesMonthlyAverage(t *testing.T) {
	tn := "tenant-sm-tier"
	var facts []domain.SellOutFact
	for m := 1; m <= 3; m++ {
		d := fmt.Sprintf("2026-%02d-05", m)
		facts = append(facts,
			smFact(tn, "gomla", "s_b", "فرع ب", fmt.Sprintf("b%d", m), d, 400000, 10),
			smFact(tn, "gomla", "s_a", "فرع أ", fmt.Sprintf("a%d", m), d, 700000, 10),
			smFact(tn, "gomla", "s_c", "فرع ج", fmt.Sprintf("c%d", m), d, 200000, 10),
		)
	}
	// A store with one 650k month in the quarter is Tier A (650k / 1 month).
	facts = append(facts, smFact(tn, "gomla", "s_one", "فرع شهر", "o1", "2026-02-05", 650000, 1))

	res := loadMatrix(t, facts, tn, StoreMatrixFilter{Year: 2026})
	want := map[string]string{"s_a": "Tier A", "s_b": "Tier B", "s_c": "Tier C", "s_one": "Tier A"}
	for id, tier := range want {
		s := storeByID(res, id)
		if s == nil || s.Tier != tier {
			t.Fatalf("%s: want %s got %+v", id, tier, s)
		}
	}
	if s := storeByID(res, "s_b"); s.MonthlyAvgRevenue != 400000 || s.TotalRevenue != 1200000 {
		t.Fatalf("s_b avg/total: %+v", s)
	}
	if res.TierRule.Basis != "monthly_average_revenue" {
		t.Fatalf("tier rule: %+v", res.TierRule)
	}
	if len(res.Tiers) != 3 || res.Tiers[0].Stores != 2 || res.Tiers[1].Stores != 1 || res.Tiers[2].Stores != 1 {
		t.Fatalf("tier summary: %+v", res.Tiers)
	}

	// The chain filter must not change a store's tier.
	chained := loadMatrix(t, facts, tn, StoreMatrixFilter{Year: 2026, RetailerChain: "gomla"})
	if s := storeByID(chained, "s_b"); s == nil || s.Tier != "Tier B" {
		t.Fatalf("chain filtered s_b: %+v", s)
	}

	// Tier filter narrows the list but not the tier summary; ranks restart at 1.
	onlyA := loadMatrix(t, facts, tn, StoreMatrixFilter{Year: 2026, Tier: "Tier A"})
	if onlyA.Total != 2 || onlyA.Stores[0].Rank != 1 || onlyA.Stores[1].Rank != 2 {
		t.Fatalf("tier A list: %+v", onlyA.Stores)
	}
	if onlyA.Tiers[1].Stores != 1 {
		t.Fatalf("tier summary must ignore the tier filter: %+v", onlyA.Tiers)
	}
}

func TestStoreMatrixExcludesUnallocated(t *testing.T) {
	tn := "tenant-sm-unalloc"
	facts := []domain.SellOutFact{
		smFact(tn, "fathalla", "fat_smouha", "سموحة", "r1", "2026-01-05", 1000, 10),
		smFact(tn, "fathalla", "fat_unallocated", domain.UnallocatedBranchName, "u1", "2026-01-05", 5000, 50),
		smFact(tn, "beet-elgomla", "bet_unallocated", "غير موزع علي فرع", "u2", "2026-01-05", 250, 3),
	}
	res := loadMatrix(t, facts, tn, StoreMatrixFilter{})
	if res.Total != 1 || len(res.Stores) != 1 || res.Stores[0].StoreID != "fat_smouha" || res.Stores[0].Rank != 1 {
		t.Fatalf("stores: %+v", res.Stores)
	}
	if res.Unallocated.TotalRevenue != 5250 || res.Unallocated.TotalUnits != 53 || len(res.Unallocated.Items) != 2 {
		t.Fatalf("unallocated: %+v", res.Unallocated)
	}
	for _, it := range res.Unallocated.Items {
		if it.Tier != "" || it.Rank != 0 || it.Region != "" {
			t.Fatalf("unallocated rows carry no tier/rank/region: %+v", it)
		}
	}
	for _, tier := range res.Tiers {
		if tier.Tier == "Tier C" && tier.Stores != 1 {
			t.Fatalf("unallocated must not be counted in tiers: %+v", res.Tiers)
		}
	}
	regional := loadMatrix(t, facts, tn, StoreMatrixFilter{Region: "شرق الإسكندرية"})
	if regional.Unallocated.TotalRevenue != 0 || len(regional.Unallocated.Items) != 0 || regional.Total != 1 {
		t.Fatalf("a region view must not report the unallocated bucket: %+v", regional.Unallocated)
	}
	legacy, err := func() ([]domain.StoreBenchmarkItem, error) {
		c := NewClient("p", "d", true)
		_ = c.ReplaceTenantFacts(context.Background(), tn, facts)
		return c.GetStoreBenchmarkMatrix(context.Background(), tn, StoreMatrixFilter{})
	}()
	if err != nil || len(legacy) != 1 {
		t.Fatalf("legacy list must exclude unallocated: %v %+v", err, legacy)
	}
}

func TestStoreMatrixStableRankingWithinFilter(t *testing.T) {
	tn := "tenant-sm-rank"
	facts := []domain.SellOutFact{
		smFact(tn, "gomla", "s_c", "سموحة", "1", "2026-01-05", 500, 5),
		smFact(tn, "gomla", "s_a", "جاردينيا", "2", "2026-01-05", 500, 5),
		smFact(tn, "gomla", "s_b", "فلمنج", "3", "2026-01-05", 500, 9),
		smFact(tn, "gomla", "s_top", "طنطا", "4", "2026-01-05", 9000, 1),
	}
	for i := 0; i < 5; i++ {
		res := loadMatrix(t, facts, tn, StoreMatrixFilter{})
		order := ""
		for _, s := range res.Stores {
			order += s.StoreID + fmt.Sprintf("#%d,", s.Rank)
		}
		if order != "s_top#1,s_b#2,s_a#3,s_c#4," {
			t.Fatalf("order %s", order)
		}
	}
	// Region filter re-ranks from 1: طنطا is Delta, the rest are East Alexandria.
	east := loadMatrix(t, facts, tn, StoreMatrixFilter{Region: "شرق الإسكندرية"})
	if east.Total != 3 || east.Stores[0].StoreID != "s_b" || east.Stores[0].Rank != 1 {
		t.Fatalf("east: %+v", east.Stores)
	}
}

func TestStoreMatrixCanonicalChainKeysAndOptions(t *testing.T) {
	tn := "tenant-sm-chain"
	facts := []domain.SellOutFact{
		smFact(tn, "beet_elgomla", "bet_1", "سموحة", "1", "2025-11-05", 100, 1),
		smFact(tn, "beet-elgomla", "bet_2", "جاردينيا", "2", "2026-02-05", 100, 1),
		smFact(tn, "fathalla", "fat_1", "فلمنج", "3", "2026-03-05", 100, 1),
	}
	for _, key := range []string{"beet-elgomla", "beet_elgomla", "Beet_ElGomla"} {
		res := loadMatrix(t, facts, tn, StoreMatrixFilter{RetailerChain: key})
		if res.Total != 2 {
			t.Fatalf("chain %q: want both beet stores, got %+v", key, res.Stores)
		}
		for _, s := range res.Stores {
			if s.RetailerChain != "beet-elgomla" {
				t.Fatalf("chain key must be canonical: %q", s.RetailerChain)
			}
			if s.RetailerChainName == "" || containsLatinParen(s.RetailerChainName) {
				t.Fatalf("chain label must be Arabic-only: %q", s.RetailerChainName)
			}
		}
	}

	res := loadMatrix(t, facts, tn, StoreMatrixFilter{LatestYear: true})
	if res.Period.Year != 2026 {
		t.Fatalf("latest year: %+v", res.Period)
	}
	if fmt.Sprint(res.Period.AvailableYears) != "[2025 2026]" || fmt.Sprint(res.Period.AvailableMonths) != "[2 3]" {
		t.Fatalf("options: %+v", res.Period)
	}
	if res.Total != 2 {
		t.Fatalf("latest year rows: %+v", res.Stores)
	}
	if len(res.Chains) != 2 {
		t.Fatalf("chains must be de-duplicated by canonical key: %+v", res.Chains)
	}
	for _, ch := range res.Chains {
		if containsLatinParen(ch.DisplayName) {
			t.Fatalf("chain option label: %q", ch.DisplayName)
		}
	}

	scoped := loadMatrix(t, facts, tn, StoreMatrixFilter{ScopeChain: "fathalla", RetailerChain: "fathalla", LatestYear: true})
	if len(scoped.Chains) != 1 || scoped.Chains[0].Key != "fathalla" || fmt.Sprint(scoped.Period.AvailableYears) != "[2026]" {
		t.Fatalf("KAM scope must limit options: %+v %+v", scoped.Chains, scoped.Period)
	}
}

func containsLatinParen(s string) bool {
	return domain.ArabicChainLabel(s) != s
}

func TestStoreMatrixRegionPrefersBranchCatalog(t *testing.T) {
	tn := "tenant-sm-region"
	facts := []domain.SellOutFact{
		// The ID guess would say Cairo ("cairo"), the catalog says Tanta (Delta).
		smFact(tn, "gomla", "cairo_tanta", "طنطا", "1", "2026-01-05", 100, 1),
		smFact(tn, "gomla", "fat_agamy_star", "عجمي ستار", "2", "2026-01-05", 100, 1),
		smFact(tn, "gomla", "fat_amwaj", "أمواج - الساحل الشمالي", "3", "2026-01-05", 100, 1),
		smFact(tn, "gomla", "fat_october", "أكتوبر", "4", "2026-01-05", 100, 1),
		smFact(tn, "gomla", "fat_smouha", "سموحة", "5", "2026-01-05", 100, 1),
	}
	res := loadMatrix(t, facts, tn, StoreMatrixFilter{})
	want := map[string]string{
		"cairo_tanta":    "الدلتا والبحيرة",
		"fat_agamy_star": "غرب الإسكندرية",
		"fat_amwaj":      "غرب الإسكندرية",
		"fat_october":    "القاهرة الكبرى",
		"fat_smouha":     "شرق الإسكندرية",
	}
	for id, region := range want {
		if s := storeByID(res, id); s == nil || s.Region != region {
			t.Fatalf("%s: want %s got %+v", id, region, s)
		}
	}
}
