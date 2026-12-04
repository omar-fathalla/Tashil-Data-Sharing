package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Months before the price list's effective date have no cost: no margin (not a negative one), no
// entry in the missing-cost item list, and the period margin says which months it covers.
func TestCPFRMarginExcludesMonthsBeforePriceList(t *testing.T) {
	const bc = "6223000231227"
	fact := func(id, date string) domain.SellOutFact {
		f := cpfrFact(id, "fathalla", date, "كلوريل 550", 100, 1200)
		f.Barcode = bc
		return f
	}
	c := newCPFRTestClient(t, nil, []domain.SellInRecord{
		cpfrSellIn("i1", "fathalla", 2026, 1, "ALX", "كلوريل 550", 20, 3000),
		cpfrSellIn("i8", "fathalla", 2026, 8, "ALX", "كلوريل 550", 20, 3000),
	})
	ctx := context.Background()
	if _, err := c.SetProductMaster(ctx, cpfrTestTenant, &domain.ProductMasterSummaryResponse{
		TenantID: cpfrTestTenant, SourceFilename: "product_master_2026_08_01.xlsx", SheetDateLabel: "تحديث 01-08-2026",
		DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		Items: []domain.ProductMasterItem{{
			SerialNo: 1, ItemCode: "FGCL-0550-0001", Barcode: bc, OfficialName: "كلوريل أبيض 550 جم",
			UnitsPerCarton: 10, VATRate: 0.14, UnitPriceExclVAT: 10, UnitPriceInclVAT: 11.4, InvoiceDiscountPct: 0.10,
		}},
	}); err != nil {
		t.Fatal(err)
	}
	if got := c.ProductMasterEffectiveFrom(cpfrTestTenant); got != "2026-08-01" {
		t.Fatalf("effective_from=%q", got)
	}
	if err := c.ReplaceTenantFacts(ctx, cpfrTestTenant, []domain.SellOutFact{fact("jan", "2026-01-15"), fact("aug", "2026-08-15")}); err != nil {
		t.Fatal(err)
	}
	p := cpfrDash(t, c, CPFRFilter{Year: 2026})
	var jan, aug *domain.ReconciliationMonthItem
	for i := range p.MonthlyReconciliation {
		switch m := &p.MonthlyReconciliation[i]; m.MonthNum {
		case 1:
			jan = m
		case 8:
			aug = m
		}
	}
	if jan == nil || aug == nil {
		t.Fatalf("missing months: %+v", p.MonthlyReconciliation)
	}
	if jan.CostAvailable || jan.ChainGrossMarginEGP != 0 || jan.SellOutFactoryCostExclVATEGP != 0 || jan.SellOutValueWithCostEGP != 0 {
		t.Fatalf("January predates the price list and must have no cost or margin: %+v", *jan)
	}
	if jan.MonthlyNetValueEGP != 0 || jan.InventoryGapEGP != 0 {
		t.Fatalf("Sell-In minus Sell-Out at cost is unknown without a cost: net %v gap %v", jan.MonthlyNetValueEGP, jan.InventoryGapEGP)
	}
	if !aug.CostAvailable || aug.SellOutValueWithCostEGP != 1200 || aug.ChainGrossMarginEGP <= 0 {
		t.Fatalf("August is priced: %+v", *aug)
	}
	s := p.Summary
	if s.ChainMarginEGP == nil || *s.ChainMarginEGP != aug.ChainGrossMarginEGP {
		t.Fatalf("period margin must equal the priced months only, got %v want %v", s.ChainMarginEGP, aug.ChainGrossMarginEGP)
	}
	if s.ChainMarginFrom != "2026-08" || s.ChainMarginTo != "2026-08" || s.ChainMarginMonths != 1 {
		t.Fatalf("margin coverage: %q..%q (%d)", s.ChainMarginFrom, s.ChainMarginTo, s.ChainMarginMonths)
	}
	for _, it := range p.MissingCostItems {
		if it.Barcode == bc {
			t.Fatalf("a month before the price list is not a missing-cost item: %+v", it)
		}
	}
}
