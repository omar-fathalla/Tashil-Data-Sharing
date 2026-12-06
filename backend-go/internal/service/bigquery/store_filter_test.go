package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func smouhaFacts() []domain.SellOutFact {
	mk := func(id, store, name string, rev float64) domain.SellOutFact {
		return domain.SellOutFact{
			RecordID: id, TenantID: "tenant-adeco", RetailerChain: "fathalla", StoreID: store, StoreName: name,
			Barcode: "111", SKUName: "Item", TransactionDate: "2026-03-05", QuantitySold: 1, NetRevenue: rev, IsOwnBrand: true,
		}
	}
	return []domain.SellOutFact{
		mk("r1", "fat_smouha", "فرع سموحة", 100),
		mk("r2", "fat_smouha_mini", "فرع سموحة ميني", 10),
		mk("r3", "2", "Two", 5),
		mk("r4", "12", "Twelve", 7),
		mk("r5", "mall", "Mall", 3),
		mk("r6", "city_mall", "City Mall", 4),
		mk("r7", "outlet", "Outlet", 1),
		mk("r8", "city_outlet", "City Outlet", 2),
	}
}

func TestGetSellOutRecordsBranchFilterIsExact(t *testing.T) {
	c := NewClient("test-project", "test-dataset", true)
	c.records = smouhaFacts()
	cases := map[string][]string{
		"fat_smouha":      {"r1"},
		"fat_smouha_mini": {"r2"},
		"فرع سموحة":       {"r1"},
		"فرع سموحة ميني":  {"r2"},
		"2":               {"r3"},
		"mall":            {"r5"},
		"outlet":          {"r7"},
		"سموحة":           {},
	}
	for filter, want := range cases {
		recs, total, err := c.GetSellOutRecords(context.Background(), "tenant-adeco", RecordFilter{StoreID: filter, Limit: 50})
		if err != nil {
			t.Fatal(err)
		}
		if total != len(want) || len(recs) != len(want) {
			t.Fatalf("filter %q: got %d rows, want %v", filter, total, want)
		}
		for i, id := range want {
			if recs[i].RecordID != id {
				t.Errorf("filter %q: row %d = %s, want %s", filter, i, recs[i].RecordID, id)
			}
		}
	}
	if _, total, _ := c.GetSellOutRecords(context.Background(), "tenant-adeco", RecordFilter{StoreID: "all", Limit: 50}); total != len(smouhaFacts()) {
		t.Fatalf("all must keep every branch, got %d", total)
	}
}

func TestTargetActualsBranchScopeIsolatesSmouhaFromMini(t *testing.T) {
	c := NewClient("test-project", "test-dataset", true)
	c.records = smouhaFacts()
	tgt := domain.TargetRecord{TargetType: "sell_out", RetailerChain: "fathalla", Year: 2026, Month: 3, BranchName: "فرع سموحة"}
	c.mu.RLock()
	rev, _, rows := c.computeActualForTargetLocked("tenant-adeco", tgt)
	c.mu.RUnlock()
	if rows != 1 || rev != 100 {
		t.Fatalf("target on Smouha must not include Smouha Mini: rev=%v rows=%d", rev, rows)
	}
	tgt.BranchName = "رحاب"
	c.mu.RLock()
	_, _, rows = c.computeActualForTargetLocked("tenant-adeco", tgt)
	c.mu.RUnlock()
	if rows != 0 {
		t.Fatalf("unknown area label with no matching store has no rows, got %d", rows)
	}
}
