package bigquery

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestUnitIndexRowsMapsFacts(t *testing.T) {
	rows := UnitIndexRows([]domain.SellOutFact{
		{Barcode: " 622 ", SKUName: "فيبا 4 كجم", RetailerRawSKUName: "فيبا 4ك", RetailerChain: "Fathalla (فتح الله)",
			StoreID: "fat_rehab_city", StoreName: "الرحاب", TransactionDate: "2026-10-01", IsOwnBrand: true,
			QuantitySold: 3, NetRevenue: 128.46, UnitPrice: 42.82, Category: " صابون "},
		{Barcode: "999", SKUName: "بريل 3 كجم", Supplier: "هنكل", RetailerChain: "fathalla", StoreID: "fat_unallocated",
			StoreName: "غير موزع على فرع", TransactionDate: "2026-10-01", QuantitySold: 0},
	})
	r := rows[0]
	if r.Barcode != "622" || r.Chain != domain.CanonicalChainKey("Fathalla (فتح الله)") || r.ChainLabel != "Fathalla (فتح الله)" || !r.IsOwn || r.Units != 3 ||
		r.Revenue != 128.46 || r.UnitPrice != 42.82 || r.Name != "فيبا 4 كجم" || r.RawName != "فيبا 4ك" || r.Category != "صابون" {
		t.Fatalf("own row = %+v", r)
	}
	if rows[1].IsOwn || !rows[1].Unallocated {
		t.Fatalf("competitor unallocated row = %+v", rows[1])
	}
}

func TestUnitIndexDatasetCachedUntilSourceChanges(t *testing.T) {
	c := NewClient("p", "d", true)
	tenant := "tenant-adeco"
	facts := []domain.SellOutFact{
		{TenantID: tenant, Barcode: "own4", SKUName: "فيبا 4 كجم", RetailerChain: "fathalla", StoreID: "s1", StoreName: "s1",
			TransactionDate: "2026-10-01", IsOwnBrand: true, QuantitySold: 2, NetRevenue: 80, UnitPrice: 40, Category: "صابون"},
	}
	c.ReplaceSellOutFacts(tenant, facts)
	a := c.UnitIndexDataset(tenant)
	if b := c.UnitIndexDataset(tenant); a != b {
		t.Fatal("dataset rebuilt without a source change")
	}
	if a.Items["own4"] == nil || !a.Items["own4"].IsOwn {
		t.Fatalf("own SKU missing: %+v", a.Items)
	}
	facts = append(facts, domain.SellOutFact{TenantID: tenant, Barcode: "c3", SKUName: "بريل 3 كجم", Supplier: "هنكل",
		RetailerChain: "fathalla", StoreID: "s1", StoreName: "s1", TransactionDate: "2026-10-01", QuantitySold: 1,
		NetRevenue: 30, UnitPrice: 30, Category: "صابون"})
	c.ReplaceSellOutFacts(tenant, facts)
	if d := c.UnitIndexDataset(tenant); d == a || d.Items["c3"] == nil {
		t.Fatal("dataset not rebuilt after the facts changed")
	}
}
