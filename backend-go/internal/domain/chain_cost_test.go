package domain

import (
	"math"
	"testing"
)

func vatPct(v float64) *float64 { return &v }

func nearEq(a, b float64) bool { return math.Abs(a-b) < 1e-9 }

func TestChainCostTermsDefaults(t *testing.T) {
	terms := ChainCostTermsFor(ChainDiscountProfile{}, false)
	if terms.InvoicePct != DefaultChainInvoiceDiscountPct || terms.ExtraPct != DefaultChainAdditionalDiscountPct || !nearEq(terms.VATRate, DefaultChainVATRatePct/100) {
		t.Fatalf("defaults: %+v", terms)
	}
	// One SKU, K = 100: invoice 90, net 90, no rebate.
	if inv, net, reb := terms.InvoiceUnitPriceExclVAT(100), terms.NetUnitCostExclVAT(100), terms.OffInvoiceRebateUnit(100); !nearEq(inv, 90) || !nearEq(net, 90) || !nearEq(reb, 0) {
		t.Fatalf("defaults: invoice=%v net=%v rebate=%v", inv, net, reb)
	}
}

func TestChainCostTermsSavedProfile(t *testing.T) {
	prof := ChainDiscountProfile{Chain: "مثال", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10, VATRatePct: vatPct(14)}
	terms := ChainCostTermsFor(prof, true)
	inv, net, reb := terms.InvoiceUnitPriceExclVAT(100), terms.NetUnitCostExclVAT(100), terms.OffInvoiceRebateUnit(100)
	if !nearEq(inv, 90) || !nearEq(net, 81) || !nearEq(reb, 9) || !nearEq(inv-net, reb) {
		t.Fatalf("10/10/14: invoice=%v net=%v rebate=%v", inv, net, reb)
	}
	if got := terms.WithVAT(net); !nearEq(got, 92.34) {
		t.Fatalf("net cost with VAT: %v, want 92.34", got)
	}
	// A profile without VAT keeps the default 14%.
	if v := ChainCostTermsFor(ChainDiscountProfile{InvoiceDiscountPct: 10}, true).VATRate; !nearEq(v, 0.14) {
		t.Fatalf("profile without VAT: %v", v)
	}
}

func TestChainCostTermsIgnoresInvalidPercents(t *testing.T) {
	for _, extra := range []float64{100, 150, -5} {
		terms := ChainCostTerms{InvoicePct: 10, ExtraPct: extra}
		if got := terms.NetUnitCostExclVAT(100); !nearEq(got, 90) {
			t.Errorf("extra=%v must be ignored: net=%v", extra, got)
		}
	}
	if got := (ChainCostTerms{InvoicePct: 1, ExtraPct: 1}).NetUnitCostExclVAT(100); !nearEq(got, 98.01) {
		t.Errorf("1%% / 1%% are whole-number percents: net=%v", got)
	}
	if got := (ChainCostTerms{InvoicePct: 10, ExtraPct: 10}).NetUnitCostExclVAT(0); got != 0 {
		t.Errorf("no price, no cost: %v", got)
	}
}

func TestListUnitPriceExclVAT(t *testing.T) {
	for _, c := range []struct {
		name string
		pm   ProductMasterItem
		want float64
	}{
		{"excl. column wins", ProductMasterItem{UnitPriceExclVAT: 100, UnitPriceInclVAT: 120, VATRate: 0.14}, 100},
		{"derived from incl. with the item VAT", ProductMasterItem{UnitPriceInclVAT: 110, VATRate: 0.10}, 100},
		{"VAT stored as percent", ProductMasterItem{UnitPriceInclVAT: 114, VATRate: 14}, 100},
		{"unset VAT is 14%", ProductMasterItem{UnitPriceInclVAT: 114}, 100},
		{"no price", ProductMasterItem{NetUnitInvoiceCost: 50}, 0},
	} {
		if got := c.pm.ListUnitPriceExclVAT(); !nearEq(got, c.want) {
			t.Errorf("%s: K=%v want %v", c.name, got, c.want)
		}
	}
}

func TestChainItemCostRoundsAtTheEnd(t *testing.T) {
	// K = 188.57 → 152.7417 → 152.742 (rounded once, not per step).
	terms := ChainCostTermsFor(ChainDiscountProfile{InvoiceDiscountPct: 10, AdditionalDiscountPct: 10}, true)
	pm := ProductMasterItem{UnitPriceExclVAT: 188.57}
	if got := terms.ChainNetUnitCostExclVAT(pm); got != 152.742 {
		t.Fatalf("net=%v want 152.742", got)
	}
	if got := terms.ChainInvoiceUnitPriceExclVAT(pm); got != 169.713 {
		t.Fatalf("invoice=%v want 169.713", got)
	}
}
