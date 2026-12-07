package bigquery

import (
	"context"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func scopeFact(id, chain, store, supplier, date, scope string, own bool) domain.SellOutFact {
	return domain.SellOutFact{
		RecordID: id, TenantID: "tenant-adeco", RetailerChain: chain, StoreID: store, StoreName: store,
		Barcode: "6223000000101", SKUName: "صنف مثال", Supplier: supplier, IsOwnBrand: own,
		CompetitorScope: scope, TransactionDate: date, QuantitySold: 2, NetRevenue: 20,
	}
}

func TestCompetitorScopeIndexIsPerChainMonthAndRebuiltOnNewData(t *testing.T) {
	c := NewClient("test-project", "test-dataset", true)
	c.records = []domain.SellOutFact{
		scopeFact("o1", "fathalla", "fat_smouha", "", "2026-01-10", "", true),
		scopeFact("c1", "fathalla", "fat_smouha", "مثال مورد", "2026-01-31", "branch", false),
		scopeFact("c2", "fathalla", "fat_stanley", "مثال مورد", "2026-01-31", "branch", false),
		scopeFact("c3", "fathalla", "fat_smouha", "مثال مورد", "2026-02-28", "", false),
		scopeFact("c4", "metro", "metro_a", "مثال مورد", "2026-01-31", "", false),
	}
	ix := c.CompetitorScopeIndex("tenant-adeco")
	if !ix.BranchLevel("fathalla", "2026-01") {
		t.Fatal("January holds branch rows only")
	}
	if ix.BranchLevel("fathalla", "2026-02") || ix.BranchLevel("metro", "2026-01") {
		t.Fatal("legacy months stay chain-level")
	}
	if ix.BranchLevelPeriod("fathalla", []string{"2026-01", "2026-02"}) {
		t.Fatal("a period with a legacy month is not branch-level")
	}
	if ix2 := c.CompetitorScopeIndex("tenant-adeco"); ix2 != ix {
		t.Fatal("the index is cached between requests")
	}

	// A competitor replay rewrites February; the version bump must rebuild the index.
	c.mu.Lock()
	c.records[3].CompetitorScope = "branch"
	c.mu.Unlock()
	c.precompute.sourceVersion.Add(1)
	if !c.CompetitorScopeIndex("tenant-adeco").BranchLevelPeriod("fathalla", []string{"2026-01", "2026-02"}) {
		t.Fatal("after the replay both months are branch-level")
	}
}

func TestSellOutRecordsBranchFilterServesOnlyBranchLevelCompetitorRows(t *testing.T) {
	c := NewClient("test-project", "test-dataset", true)
	c.records = []domain.SellOutFact{
		scopeFact("o1", "fathalla", "fat_smouha", "", "2026-01-10", "", true),
		scopeFact("legacy", "fathalla", "fat_smouha", "مثال مورد", "2026-02-28", "", false),
		scopeFact("b1", "fathalla", "fat_smouha", "مثال مورد", "2026-01-31", "branch", false),
		scopeFact("b2", "fathalla", "fat_stanley", "مثال مورد", "2026-01-31", "branch", false),
	}
	ids := func(f RecordFilter) string {
		recs, _, err := c.GetSellOutRecords(context.Background(), "tenant-adeco", f)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, r := range recs {
			out = append(out, r.RecordID)
		}
		return strings.Join(out, ",")
	}
	got := ids(RecordFilter{StoreID: "fat_smouha", Supplier: "all_market", Limit: 50})
	if !strings.Contains(got, "b1") || strings.Contains(got, "legacy") || strings.Contains(got, "b2") || !strings.Contains(got, "o1") {
		t.Fatalf("branch filter must serve own + that branch's branch-level competitors only, got %s", got)
	}
	if all := ids(RecordFilter{StoreID: "all", Supplier: "all_market", Limit: 50}); !strings.Contains(all, "legacy") {
		t.Fatalf("an all-branches query keeps legacy chain rows: %s", all)
	}
}

func TestSnapshotKeepsCompetitorScopeAndOldSnapshotsLoadAsLegacy(t *testing.T) {
	src := NewClient("test-project", "test-dataset", true)
	src.records = []domain.SellOutFact{
		scopeFact("b1", "fathalla", "fat_smouha", "مثال مورد", "2026-01-31", "branch", false),
		scopeFact("l1", "fathalla", "fat_smouha", "مثال مورد", "2026-02-28", "", false),
	}
	raw, err := src.ExportSnapshot()
	if err != nil {
		t.Fatal(err)
	}
	dst := NewClient("test-project", "test-dataset", true)
	if err := dst.ImportSnapshot(raw); err != nil {
		t.Fatal(err)
	}
	ix := dst.CompetitorScopeIndex("tenant-adeco")
	if !ix.BranchLevel("fathalla", "2026-01") || ix.BranchLevel("fathalla", "2026-02") {
		t.Fatal("the scope must survive a snapshot round trip")
	}

	// A snapshot written before TDS-10 has no competitor_scope key at all.
	old := strings.ReplaceAll(string(raw), `"competitor_scope":"branch",`, "")
	old = strings.ReplaceAll(old, `,"competitor_scope":"branch"`, "")
	if strings.Contains(old, "competitor_scope") {
		t.Fatal("test setup: the old snapshot must not carry the field")
	}
	legacy := NewClient("test-project", "test-dataset", true)
	if err := legacy.ImportSnapshot([]byte(old)); err != nil {
		t.Fatalf("an old snapshot must still load: %v", err)
	}
	if legacy.CompetitorScopeIndex("tenant-adeco").BranchLevel("fathalla", "2026-01") {
		t.Fatal("rows without the field are legacy chain-level rows")
	}
}

func TestInternSellOutFactsKeepsValues(t *testing.T) {
	facts := []domain.SellOutFact{
		scopeFact("a", "fathalla", "fat_smouha", "مثال مورد", "2026-01-31", "branch", false),
		scopeFact("b", "fathalla", "fat_smouha", "مثال مورد", "2026-01-31", "branch", false),
	}
	facts[1].StoreID = strings.Clone(facts[0].StoreID)
	internSellOutFacts(facts)
	if facts[0].StoreID != facts[1].StoreID || facts[1].Supplier != "مثال مورد" || facts[1].CompetitorScope != "branch" || facts[1].RecordID != "b" {
		t.Fatalf("interning must not change values: %+v", facts[1])
	}
}
