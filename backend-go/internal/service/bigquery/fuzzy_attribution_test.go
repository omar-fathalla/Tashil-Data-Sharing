package bigquery

import (
	"context"
	"path/filepath"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// TDS-21: a name-score guess must never put another product's code, cost, margin or price on a row.
// Everything here is synthetic.

const (
	faGuardCode  = "FGPC-0500-0101"
	faGuardBC    = "6223000000011"
	faGuardName  = "ديفا 500 مل منظف ايدي جارد اقتصادي"
	faLemonCode  = "FGPC-0500-0102"
	faLemonBC    = "6223000000028"
	faLemonName  = "ديفا 500 مل منظف ايدي ليمون"
	faForeignBC  = "6223009999990"
	faNourishRaw = "ديفا 500 مل منظف ايدى الترا نوريش"
)

func faClient(t *testing.T) *Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", filepath.Join(t.TempDir(), "pm"))
	c := NewClient("p", "d", true)
	item := func(serial int, code, bc, name string) domain.ProductMasterItem {
		return domain.ProductMasterItem{
			SerialNo: serial, ItemCode: code, ItemCodePrefix: domain.ExtractItemCodePrefix(code), Barcode: bc,
			OfficialName: name, Brand: "ديفا (Diva)", Category: "منظفات", ItemType: "عادي", UnitsPerCarton: 24,
			VATRate: 0.14, UnitPriceExclVAT: 10, UnitPriceInclVAT: 11.4, CartonPriceExclVAT: 240, CartonPriceInclVAT: 273.6,
			InvoiceDiscountPct: 0.10, IsPrimaryForBarcode: true,
		}
	}
	if _, err := c.SetProductMaster(context.Background(), "tenant-adeco", &domain.ProductMasterSummaryResponse{
		TenantID: "tenant-adeco", DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		SourceFilename: "pm.xlsx", SheetDateLabel: "تحديث 01-01-2026",
		Items: []domain.ProductMasterItem{item(1, faGuardCode, faGuardBC, faGuardName), item(2, faLemonCode, faLemonBC, faLemonName)},
	}); err != nil {
		t.Fatal(err)
	}
	return c
}

func faFact(barcode, name string) domain.SellOutFact {
	return domain.SellOutFact{RecordID: "f1", TenantID: "tenant-adeco", RetailerChain: "fathalla", StoreID: "fat_1",
		Barcode: barcode, SKUName: name, QuantitySold: 10, NetRevenue: 150, UnitPrice: 15, TransactionDate: "2026-09-10", IsOwnBrand: true}
}

func faEnrichFact(t *testing.T, c *Client, f domain.SellOutFact) domain.SellOutFact {
	t.Helper()
	if err := c.ReplaceTenantFacts(context.Background(), "tenant-adeco", []domain.SellOutFact{f}); err != nil {
		t.Fatal(err)
	}
	recs, _, err := c.GetSellOutRecords(context.Background(), "tenant-adeco", RecordFilter{})
	if err != nil {
		t.Fatal(err)
	}
	for _, r := range recs {
		if r.RecordID == f.RecordID {
			return r
		}
	}
	t.Fatal("fact not stored")
	return domain.SellOutFact{}
}

func faEnrichPricing(c *Client, p domain.PricingComplianceItem) domain.PricingComplianceItem {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.enrichPricingItemLocked(&p)
	return p
}

func faPricing(barcode, name string) domain.PricingComplianceItem {
	return domain.PricingComplianceItem{TenantID: "tenant-adeco", RetailerChain: "fathalla", Barcode: barcode, SKUName: name,
		ActualPrice: 15, RecommendedPrice: 0, TransactionDate: "2026-09-10"}
}

func TestSellOutFuzzyGuessDoesNotAttributeAnotherItem(t *testing.T) {
	c := faClient(t)
	for name, barcode := range map[string]string{"no barcode": "", "foreign barcode": faForeignBC} {
		t.Run(name, func(t *testing.T) {
			r := faEnrichFact(t, c, faFact(barcode, faNourishRaw))
			if r.ItemCode != "" || r.FactoryUnitCost != 0 || r.TotalFactoryCost != 0 || r.RetailerMarginPct != 0 || r.RecommendedPrice != 0 || r.PriceDeltaPct != 0 {
				t.Fatalf("a guessed item must not be applied: %+v", r)
			}
			if r.SKUName != faNourishRaw {
				t.Fatalf("the row keeps its own name, got %q", r.SKUName)
			}
		})
	}
}

func TestPricingFuzzyGuessDoesNotAttributeAnotherItem(t *testing.T) {
	c := faClient(t)
	for name, barcode := range map[string]string{"no barcode": "", "foreign barcode": faForeignBC} {
		t.Run(name, func(t *testing.T) {
			p := faEnrichPricing(c, faPricing(barcode, faNourishRaw))
			if p.ItemCode != "" || p.FactoryUnitCost != 0 || p.RetailerMarginPct != 0 || p.RecommendedPrice != 0 || p.PriceDeltaPct != 0 {
				t.Fatalf("a guessed item must not be applied: %+v", p)
			}
			if p.SKUName != faNourishRaw {
				t.Fatalf("the row keeps its own name, got %q", p.SKUName)
			}
		})
	}
}

func TestFuzzyGuessIsKeptAsSuggestion(t *testing.T) {
	c := faClient(t)
	r := faEnrichFact(t, c, faFact("", faNourishRaw))
	if r.ItemMatchStatus != "suggested" || r.SuggestedItemCode == "" || r.SuggestedItemName == "" {
		t.Fatalf("the refused guess must be flagged with its candidate: %+v", r)
	}
	p := faEnrichPricing(c, faPricing(faForeignBC, faNourishRaw))
	if p.ItemMatchStatus != "suggested" || p.SuggestedItemCode == "" {
		t.Fatalf("the refused pricing guess must be flagged with its candidate: %+v", p)
	}
	att := c.AttributeProductMaster("tenant-adeco", "", faForeignBC, faNourishRaw)
	if att.Applied || att.Suggested == nil || att.Item.ItemCode != "" {
		t.Fatalf("AttributeProductMaster must not apply the guess: %+v", att)
	}
}

func TestSpellingVariantOfARealItemStillMatches(t *testing.T) {
	c := faClient(t)
	// Same item, different spelling (ى/ي, a stuck unit) and no barcode: a name guess that is safe to apply,
	// kept flagged so it can be reviewed.
	variant := "ديفا 500مل منظف ايدى جارد اقتصادى"
	r := faEnrichFact(t, c, faFact("", variant))
	if r.ItemCode != faGuardCode || r.FactoryUnitCost != 9 || r.ItemMatchStatus != "suggested" || r.SuggestedItemCode != "" {
		t.Fatalf("a safe spelling variant maps to its item and stays flagged: %+v", r)
	}
	p := faEnrichPricing(c, faPricing("", variant))
	if p.ItemCode != faGuardCode || p.FactoryUnitCost != 9 || p.ItemMatchStatus != "suggested" {
		t.Fatalf("pricing variant: %+v", p)
	}
}

func TestIdentityMatchesAreUnchanged(t *testing.T) {
	c := faClient(t)
	cases := map[string]domain.SellOutFact{
		"barcode wins over an unrelated raw name": faFact(faLemonBC, faNourishRaw),
		"same name, other spelling":               faFact("", "ديفا 500 مل منظف ايدى ليمون"),
	}
	for name, f := range cases {
		t.Run(name, func(t *testing.T) {
			r := faEnrichFact(t, c, f)
			if r.ItemCode != faLemonCode || r.FactoryUnitCost != 9 || r.ItemMatchStatus != "" || r.SuggestedItemCode != "" {
				t.Fatalf("an identity match is applied without a flag: %+v", r)
			}
		})
	}
	f := faFact("", faNourishRaw)
	f.ItemCode = faLemonCode
	if r := faEnrichFact(t, c, f); r.ItemCode != faLemonCode || r.FactoryUnitCost != 9 || r.ItemMatchStatus != "" {
		t.Fatalf("a row that already carries an item code keeps it: %+v", r)
	}
}

func TestFuzzyGuessWithMissingFlavourWordIsRefused(t *testing.T) {
	c := faClient(t)
	r := faEnrichFact(t, c, faFact("", "ديفا 500 مل منظف ايدي ورد"))
	if r.ItemCode != "" || r.FactoryUnitCost != 0 || r.ItemMatchStatus != "suggested" {
		t.Fatalf("a flavour the item lacks must not be attributed: %+v", r)
	}
}
