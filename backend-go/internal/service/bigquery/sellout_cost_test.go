package bigquery

import (
	"context"
	"path/filepath"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestSellOutCostIsExVATAndEffectiveDated(t *testing.T) {
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", filepath.Join(t.TempDir(), "pm"))
	ctx := context.Background()
	c := NewClient("p", "d", true)
	if _, err := c.SetProductMaster(ctx, "tenant-adeco", &domain.ProductMasterSummaryResponse{
		TenantID: "tenant-adeco", SourceFilename: "adeco_product_master_2026_08_01.xlsx", SheetDateLabel: "تحديث 01-08-2026",
		DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		Items: []domain.ProductMasterItem{{
			SerialNo: 1, ItemCode: "FGCL-0550-0001", Barcode: "6223000231227", OfficialName: "كلوريل أبيض 550 جم",
			UnitsPerCarton: 20, VATRate: 0.14, UnitPriceExclVAT: 10, UnitPriceInclVAT: 11.4, InvoiceDiscountPct: 0.10,
		}},
	}); err != nil {
		t.Fatal(err)
	}
	if got := c.ProductMasterEffectiveFrom("tenant-adeco"); got != "2026-08-01" {
		t.Fatalf("effective_from=%q", got)
	}
	fact := func(id, date string) domain.SellOutFact {
		return domain.SellOutFact{RecordID: id, TenantID: "tenant-adeco", RetailerChain: "fathalla", StoreID: "fat_1",
			Barcode: "6223000231227", SKUName: "كلوريل 550", QuantitySold: 100, NetRevenue: 1200, TransactionDate: date, IsOwnBrand: true}
	}
	if err := c.ReplaceTenantFacts(ctx, "tenant-adeco", []domain.SellOutFact{fact("jul", "2026-07-31"), fact("aug", "2026-08-31")}); err != nil {
		t.Fatal(err)
	}
	recs, _, err := c.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{})
	if err != nil {
		t.Fatal(err)
	}
	byID := map[string]domain.SellOutFact{}
	for _, r := range recs {
		byID[r.RecordID] = r
	}
	// 10 × 0.9 = 9 per piece excl. VAT (the old incl.-VAT basis gave 10.26).
	if aug := byID["aug"]; aug.FactoryUnitCost != 9 || aug.TotalFactoryCost != 900 || aug.RetailerGrossProfit != 300 || aug.RetailerMarginPct != 25 {
		t.Fatalf("August cost: %+v", aug)
	}
	if jul := byID["jul"]; jul.FactoryUnitCost != 0 || jul.TotalFactoryCost != 0 || jul.RetailerMarginPct != 0 {
		t.Fatalf("July predates the price list and must have no cost: %+v", jul)
	}
	if uc, loaded := c.SellOutUnitCostExclVAT("tenant-adeco", "fathalla", "fgcl-0550-0001"); !loaded || uc != 9 {
		t.Fatalf("SellOutUnitCostExclVAT=%v loaded=%v", uc, loaded)
	}

	// Saving the chain profile (invoice 10%, extra 10%) reprices the stored rows to K × 0.81 with no
	// re-upload; another chain keeps the defaults.
	c.SetChainDiscountProfiles("tenant-adeco", []domain.ChainDiscountProfile{{Chain: "Fathalla", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10}})
	recs, _, err = c.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{})
	if err != nil {
		t.Fatal(err)
	}
	for _, r := range recs {
		byID[r.RecordID] = r
	}
	if aug := byID["aug"]; aug.FactoryUnitCost != 8.1 || aug.TotalFactoryCost != 810 || aug.RetailerGrossProfit != 390 || aug.RetailerMarginPct != 32.5 {
		t.Fatalf("August cost under the Fathalla profile: %+v", aug)
	}
	if jul := byID["jul"]; jul.FactoryUnitCost != 0 || jul.TotalFactoryCost != 0 {
		t.Fatalf("July still predates the price list: %+v", jul)
	}
	if uc, _ := c.SellOutUnitCostExclVAT("tenant-adeco", "", "fgcl-0550-0001"); uc != 8.1 {
		t.Fatalf("an unnamed chain is Fathalla: %v", uc)
	}
	if uc, _ := c.SellOutUnitCostExclVAT("tenant-adeco", "kazyon", "fgcl-0550-0001"); uc != 9 {
		t.Fatalf("a chain with no profile keeps the defaults: %v", uc)
	}
	c.SetChainDiscountProfiles("tenant-adeco", nil)
	recs, _, _ = c.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{})
	for _, r := range recs {
		if r.RecordID == "aug" && r.FactoryUnitCost != 9 {
			t.Fatalf("removing the profile restores K × 0.90: %+v", r)
		}
	}
}

// Margin 19% at K × 0.81 when the shelf price equals K (synthetic numbers), on every chain with the
// same profile, and per chain when profiles differ.
func TestSellOutCostPerChainProfiles(t *testing.T) {
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", filepath.Join(t.TempDir(), "pm"))
	ctx := context.Background()
	c := NewClient("p", "d", true)
	if _, err := c.SetProductMaster(ctx, "tenant-adeco", &domain.ProductMasterSummaryResponse{
		TenantID: "tenant-adeco",
		Items:    []domain.ProductMasterItem{{SerialNo: 1, ItemCode: "FGCL-0001", OfficialName: "مثال", UnitsPerCarton: 12, VATRate: 0.14, UnitPriceExclVAT: 100}},
	}); err != nil {
		t.Fatal(err)
	}
	c.SetChainDiscountProfiles("tenant-adeco", []domain.ChainDiscountProfile{
		{Chain: "fathalla", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10},
		{Chain: "kazyon", InvoiceDiscountPct: 20, AdditionalDiscountPct: 5},
	})
	fact := func(id, chain string) domain.SellOutFact {
		return domain.SellOutFact{RecordID: id, TenantID: "tenant-adeco", RetailerChain: chain, StoreID: chain + "_1",
			ItemCode: "FGCL-0001", SKUName: "مثال", QuantitySold: 10, NetRevenue: 1000, TransactionDate: "2026-09-10", IsOwnBrand: true}
	}
	if err := c.ReplaceTenantFacts(ctx, "tenant-adeco", []domain.SellOutFact{fact("f", "fathalla"), fact("k", "kazyon"), fact("o", "other")}); err != nil {
		t.Fatal(err)
	}
	recs, _, err := c.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{})
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]struct{ cost, margin float64 }{"f": {81, 19}, "k": {76, 24}, "o": {90, 10}}
	for _, r := range recs {
		w := want[r.RecordID]
		if r.FactoryUnitCost != w.cost || r.RetailerMarginPct != w.margin {
			t.Errorf("%s (%s): cost=%v margin=%v, want %v / %v", r.RecordID, r.RetailerChain, r.FactoryUnitCost, r.RetailerMarginPct, w.cost, w.margin)
		}
	}
}
