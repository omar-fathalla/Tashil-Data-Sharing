package domain

import (
	"math"
	"testing"
)

// The Product Master per-item discount columns no longer drive cost: only the chain terms do.
func TestItemCostIgnoresProductMasterDiscountColumns(t *testing.T) {
	p := ProductMasterItem{UnitPriceExclVAT: 100, UnitPriceInclVAT: 114, VATRate: 0.14, InvoiceDiscountPct: 0.25, ExtraDiscountPct: 0.05, NetUnitInvoiceCost: 102.6}
	terms := ChainCostTermsFor(ChainDiscountProfile{}, false)
	if got := terms.ChainNetUnitCostExclVAT(p); math.Abs(got-90) > 1e-9 {
		t.Fatalf("cost=%v, want 90 (default terms, PM columns ignored)", got)
	}
	if got := terms.ChainNetUnitCostExclVAT(ProductMasterItem{UnitPriceInclVAT: 114}); math.Abs(got-90) > 1e-9 {
		t.Fatalf("derived from incl.: cost=%v, want 90", got)
	}
	// No list price: the sheet's incl.-VAT invoice price converted with the item's VAT.
	if got := terms.ChainNetUnitCostExclVAT(ProductMasterItem{NetUnitInvoiceCost: 102.6}); math.Abs(got-90) > 1e-9 {
		t.Fatalf("derived from invoice cost: cost=%v, want 90", got)
	}
	fat := ChainCostTermsFor(ChainDiscountProfile{InvoiceDiscountPct: 10, AdditionalDiscountPct: 10}, true)
	if got := fat.ChainNetUnitCostExclVAT(ProductMasterItem{NetUnitInvoiceCost: 102.6}); math.Abs(got-81) > 1e-9 {
		t.Fatalf("sheet invoice price after the rebate: cost=%v, want 81", got)
	}
}

func TestApplySellOutCostWithRebatedCost(t *testing.T) {
	f := SellOutFact{TransactionDate: "2026-09-30", QuantitySold: 1, NetRevenue: 100}
	ApplySellOutCost(&f, 81, "2026-08-01")
	if f.FactoryUnitCost != 81 || f.TotalFactoryCost != 81 || f.RetailerGrossProfit != 19 || f.RetailerMarginPct != 19 {
		t.Fatalf("net cost 81 on revenue 100 must give a 19%% margin: %+v", f)
	}
	before := SellOutFact{TransactionDate: "2026-07-31", QuantitySold: 1, NetRevenue: 100}
	ApplySellOutCost(&before, 81, "2026-08-01")
	if before.FactoryUnitCost != 0 || before.TotalFactoryCost != 0 || before.RetailerMarginPct != 0 {
		t.Fatalf("a month before the price list stays «cost unavailable»: %+v", before)
	}
}

func TestPriceListEffectiveFrom(t *testing.T) {
	for _, c := range []struct{ file, sheet, want string }{
		{"adeco_product_master_2026_08_01.xlsx", "", "2026-08-01"},
		{"", "تحديث 01-08-2026", "2026-08-01"},
		{"price list.xlsx", "تحديث 15/03/2025", "2025-03-15"},
		{"price list.xlsx", "تحديث", ""},
	} {
		if got := PriceListEffectiveFrom(c.file, c.sheet); got != c.want {
			t.Errorf("%q/%q = %q, want %q", c.file, c.sheet, got, c.want)
		}
	}
}

func TestApplySellOutCostEffectiveDating(t *testing.T) {
	before := SellOutFact{TransactionDate: "2026-07-31", QuantitySold: 10, NetRevenue: 1200, FactoryUnitCost: 102.6, TotalFactoryCost: 1026}
	ApplySellOutCost(&before, 90, "2026-08-01")
	if before.FactoryUnitCost != 0 || before.TotalFactoryCost != 0 || before.RetailerGrossProfit != 0 || before.RetailerMarginPct != 0 {
		t.Fatalf("month before the price list must have no cost: %+v", before)
	}
	after := SellOutFact{TransactionDate: "2026-08-31", QuantitySold: 10, NetRevenue: 1200}
	ApplySellOutCost(&after, 90, "2026-08-01")
	if after.TotalFactoryCost != 900 || after.RetailerGrossProfit != 300 || after.RetailerMarginPct != 25 {
		t.Fatalf("cost after the price list: %+v", after)
	}
	undated := SellOutFact{TransactionDate: "2025-01-31", QuantitySold: 1, NetRevenue: 100}
	ApplySellOutCost(&undated, 90, "")
	if undated.TotalFactoryCost != 90 {
		t.Fatalf("an undated list applies to every month: %+v", undated)
	}
}

func TestActiveStoreKey(t *testing.T) {
	for _, c := range []struct{ id, name, want string }{
		{"fat_001", "فرع 1", "fat_001"},
		{"fat_unallocated", "غير موزع على فرع", ""},
		{"", "غير موزع علي فرع", ""},
		{"", "", ""},
		{"  ", "فرع 2", "فرع 2"},
	} {
		if got := ActiveStoreKey(c.id, c.name); got != c.want {
			t.Errorf("ActiveStoreKey(%q,%q)=%q, want %q", c.id, c.name, got, c.want)
		}
	}
}
