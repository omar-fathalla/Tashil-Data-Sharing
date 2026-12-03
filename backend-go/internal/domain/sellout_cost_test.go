package domain

import (
	"math"
	"testing"
)

func TestNetUnitCostExclVAT(t *testing.T) {
	// 100 excl. VAT, 10% invoice, 5% extra → 85.5; the incl.-VAT invoice cost would be 102.6.
	p := ProductMasterItem{UnitPriceExclVAT: 100, UnitPriceInclVAT: 114, VATRate: 0.14, InvoiceDiscountPct: 0.10, ExtraDiscountPct: 0.05, NetUnitInvoiceCost: 102.6}
	if got := p.NetUnitCostExclVAT(); math.Abs(got-85.5) > 1e-9 {
		t.Fatalf("cost=%v, want 85.5", got)
	}
	p.InvoiceDiscountPct, p.ExtraDiscountPct = 10, 0
	if got := p.NetUnitCostExclVAT(); math.Abs(got-90) > 1e-9 {
		t.Fatalf("percent-form discount: cost=%v, want 90", got)
	}
	if got := (ProductMasterItem{UnitPriceInclVAT: 114, InvoiceDiscountPct: 0.1}).NetUnitCostExclVAT(); math.Abs(got-90) > 1e-9 {
		t.Fatalf("derived from incl.: cost=%v, want 90", got)
	}
	if got := (ProductMasterItem{NetUnitInvoiceCost: 102.6}).NetUnitCostExclVAT(); math.Abs(got-90) > 1e-9 {
		t.Fatalf("derived from invoice cost: cost=%v, want 90", got)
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
