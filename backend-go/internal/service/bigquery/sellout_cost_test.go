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
	if uc, loaded := c.SellOutUnitCostExclVAT("tenant-adeco", "fgcl-0550-0001"); !loaded || uc != 9 {
		t.Fatalf("SellOutUnitCostExclVAT=%v loaded=%v", uc, loaded)
	}
}
