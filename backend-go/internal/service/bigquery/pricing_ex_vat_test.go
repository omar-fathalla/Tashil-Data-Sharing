package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestExVATPriceDeltaAndCompliance(t *testing.T) {
	ctx := context.Background()
	c := NewClient("", "", false)

	// Seed a Product Master SKU with RRP incl. 14% VAT = 114.00 (excl. VAT = 100.00).
	if _, err := c.SetProductMaster(ctx, "tenant-exvat", &domain.ProductMasterSummaryResponse{
		TenantID:       "tenant-exvat",
		DefaultVATRate: 0.14,
		Items: []domain.ProductMasterItem{
			{
				ItemCode:         "EXV-001",
				Barcode:          "6221155009999",
				OfficialName:     "Test Ex-VAT SKU",
				Category:         "زيوت طعام",
				VATRate:          0.14,
				UnitPriceExclVAT: 100.0,
				UnitPriceInclVAT: 114.0,
			},
		},
	}); err != nil {
		t.Fatal(err)
	}

	// 1. Stored PricingComplianceItem with ActualPrice=100 (ex-VAT) and RecommendedPrice=114 (incl-VAT)
	// must evaluate to 0.0% delta and "compliant" in GetPricingCompliance.
	c.mu.Lock()
	c.pricingItems = append(c.pricingItems, domain.PricingComplianceItem{
		TenantID:         "tenant-exvat",
		ItemCode:         "EXV-001",
		Barcode:          "6221155009999",
		SKUName:          "Test Ex-VAT SKU",
		Category:         "زيوت طعام",
		RetailerChain:    "fathalla",
		ActualPrice:      100.0,
		RecommendedPrice: 114.0,
		FactoryUnitCost:  70.0,
	})
	c.mu.Unlock()

	items, err := c.GetPricingCompliance(ctx, "tenant-exvat", PricingComplianceFilter{RetailerChain: "fathalla", SearchQuery: "EXV-001"})
	if err != nil || len(items) != 1 {
		t.Fatalf("expected 1 pricing item, got len=%d err=%v", len(items), err)
	}
	if items[0].RecommendedPrice != 114.0 {
		t.Fatalf("RecommendedPrice should stay incl-VAT RRP 114.0, got %v", items[0].RecommendedPrice)
	}
	if items[0].PriceDeltaPct != 0.0 || items[0].ViolationType != "compliant" {
		t.Fatalf("expected ex-VAT delta=0.0 compliant, got delta=%v violation=%s", items[0].PriceDeltaPct, items[0].ViolationType)
	}

	// 2. enrichSellOutFactLocked computes ex-VAT PriceDeltaPct against pm.UnitPriceExclVAT.
	fact := domain.SellOutFact{
		TenantID:      "tenant-exvat",
		RetailerChain: "fathalla",
		ItemCode:      "EXV-001",
		Barcode:       "6221155009999",
		QuantitySold:  10,
		NetRevenue:    1000,
		UnitPrice:     100.0,
	}
	c.mu.RLock()
	c.enrichSellOutFactLocked(&fact)
	c.mu.RUnlock()
	if fact.RecommendedPrice != 114.0 {
		t.Fatalf("fact.RecommendedPrice: want 114.0, got %v", fact.RecommendedPrice)
	}
	if fact.PriceDeltaPct != 0.0 {
		t.Fatalf("fact.PriceDeltaPct: want 0.0, got %v", fact.PriceDeltaPct)
	}

	// 3. TDS-22 Maxil example: ActualPrice=221.27 (ex-VAT) vs RRP=437.00 (incl-VAT -> 383.333 ex-VAT) => -42.3%
	if got := domain.CalculatePriceDeltaPctExVAT(221.27, 437.0, 0.14); got != -42.3 {
		t.Fatalf("Maxil ex-VAT delta: want -42.3, got %v", got)
	}
}
