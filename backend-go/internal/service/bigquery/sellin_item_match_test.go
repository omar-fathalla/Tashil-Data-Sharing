package bigquery

import (
	"context"
	"path/filepath"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const (
	pmShrinkName   = "عرض شرنك فيبا بلس + 3 كجم - 3 مجموعة"
	pmShrinkCode   = "PRHC-0003-0009"
	pmShrinkBC     = "6223000239438"
	pmLookalike    = "PRHC-0004-0047"
	pmClorelCode   = "FGCL-0550-0001"
	pmClorelName   = "كلوريل أبيض 550 جم"
	unknownERPCode = "PRPC-0500-0099"
)

func sellInMatchClient(t *testing.T) *Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", filepath.Join(t.TempDir(), "pm"))
	c := NewClient("test-proj", "test-ds", true)
	item := func(code, bc, name, brand string, upc int, carton float64, typ string) domain.ProductMasterItem {
		return domain.ProductMasterItem{
			ItemCode: code, ItemCodePrefix: domain.ExtractItemCodePrefix(code), Barcode: bc, OfficialName: name,
			Brand: brand, Category: "منظفات", ItemType: typ, UnitsPerCarton: upc, VATRate: 0.14,
			CartonPriceExclVAT: carton, CartonPriceInclVAT: carton * 1.14,
			UnitPriceExclVAT: carton / float64(upc), UnitPriceInclVAT: carton / float64(upc) * 1.14,
			InvoiceDiscountPct: 0.10, NetCartonInvoiceCost: carton * 0.9 * 1.14,
		}
	}
	summary := &domain.ProductMasterSummaryResponse{
		TenantID: "tenant-adeco", DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		Items: []domain.ProductMasterItem{
			item(pmShrinkCode, pmShrinkBC, pmShrinkName, "فيبا (Viba)", 3, 600, "عرض"),
			item(pmLookalike, "6223000240001", "عرض شرنك فيبا بلس + 2 كجم - 2 مجموعة", "فيبا (Viba)", 2, 520.29, "عرض"),
			item("PRHC-0003-0007", "6223000240002", "عرض شرنك فيبا بلس + 4 كجم - 3 مجموعة", "فيبا (Viba)", 3, 520.29, "عرض"),
			item(pmClorelCode, "6223000231227", pmClorelName, "كلوريل (Clorel)", 20, 245.61, "عادي"),
		},
	}
	if _, err := c.SetProductMaster(context.Background(), "tenant-adeco", summary); err != nil {
		t.Fatal(err)
	}
	return c
}

func matchRow(id, code, group, barcode, name string, qty, value float64) domain.SellInRecord {
	return domain.SellInRecord{
		RecordID: id, TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 3,
		ItemCode: code, ItemGroup: group, Barcode: barcode, ItemName: name, PromotionType: "عادي",
		NetQtyCases: qty, NetValueEGP: value, TurnoverEGP: value, ExpectedQtyCases: qty, ExpectedValueEGP: value,
		SOPQtyConverted: true,
	}
}

func matchEnrichOne(c *Client, r domain.SellInRecord) domain.SellInRecord {
	c.ReplaceSellInRecords("tenant-adeco", []domain.SellInRecord{r})
	return c.SellInRecordsSnapshot("tenant-adeco")[0]
}

// The in26 failure: the code was only in item_group, and price scoring split one code across
// PRHC-0003-0007 / PRHC-0004-0047 / PRHC-0003-0001. An exact code must win whatever the price is.
func TestSellInExactCodeWinsOverPriceScoring(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", pmShrinkCode, pmShrinkCode, "", pmShrinkName, 2, 2*520.29))
	if got.ItemCode != pmShrinkCode {
		t.Fatalf("item_code %q, want %q", got.ItemCode, pmShrinkCode)
	}
	if got.UnitsPerCarton != 3 {
		t.Fatalf("units_per_carton %d, want 3 (not the 2/carton look-alike)", got.UnitsPerCarton)
	}
	if got.Barcode != pmShrinkBC {
		t.Fatalf("barcode %q, want %q", got.Barcode, pmShrinkBC)
	}
	if got.ItemMatchStatus != "exact" || got.OfficialItemName != pmShrinkName {
		t.Fatalf("status %q official %q", got.ItemMatchStatus, got.OfficialItemName)
	}
	if got.OfficialCartonExclVATEGP != 600 || got.NetCartonInvoiceCostEGP == 0 {
		t.Fatalf("official prices not taken from the exact item: %+v", got)
	}
	if got.Brand != "فيبا (Viba)" || got.SubCategory != "منظفات" {
		t.Fatalf("brand/category not filled from PM: %q / %q", got.Brand, got.SubCategory)
	}
	if got.SuggestedItemCode != "" {
		t.Fatalf("exact match must carry no suggestion, got %q", got.SuggestedItemCode)
	}
	if got.NetValueEGP != 2*520.29 || got.NetQtyCases != 2 {
		t.Fatalf("qty/value must not change: %v %v", got.NetQtyCases, got.NetValueEGP)
	}
}

func TestSellInExactCodeIsCaseAndSpaceInsensitive(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", " prhc-0003-0009 ", "", "", pmShrinkName, 1, 520.29))
	if got.ItemCode != pmShrinkCode || got.UnitsPerCarton != 3 {
		t.Fatalf("got %q / %d", got.ItemCode, got.UnitsPerCarton)
	}
}

// Rows stored before the parser fix: item_code empty or fuzzy-assigned, raw code only in item_group.
func TestSellInLegacyItemGroupFallbackCorrectsStoredRows(t *testing.T) {
	c := sellInMatchClient(t)
	fuzzyAssigned := matchRow("r2", pmLookalike, pmShrinkCode, "6223000240001", pmShrinkName, 1, 520.29)
	fuzzyAssigned.UnitsPerCarton = 2
	cases := map[string]domain.SellInRecord{
		"empty item_code":          matchRow("r1", "", pmShrinkCode, "", pmShrinkName, 1, 520.29),
		"fuzzy-assigned item_code": fuzzyAssigned,
	}
	for name, rec := range cases {
		got := matchEnrichOne(c, rec)
		if got.ItemCode != pmShrinkCode || got.UnitsPerCarton != 3 || got.Barcode != pmShrinkBC || got.ItemMatchStatus != "exact" {
			t.Fatalf("%s: got code %q upc %d barcode %q status %q", name, got.ItemCode, got.UnitsPerCarton, got.Barcode, got.ItemMatchStatus)
		}
	}
	again := matchEnrichOne(c, c.SellInRecordsSnapshot("tenant-adeco")[0])
	if again.ItemCode != pmShrinkCode || again.UnitsPerCarton != 3 {
		t.Fatalf("re-enrich is not stable: %q / %d", again.ItemCode, again.UnitsPerCarton)
	}
}

// A barcode in item_group (guided template) is a barcode, not a code.
func TestSellInItemGroupBarcodeIsUsedAsBarcode(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", "", pmShrinkBC, "", "اسم مختلف تماما", 1, 600))
	if got.ItemCode != pmShrinkCode || got.ItemMatchStatus != "exact" {
		t.Fatalf("got %q / %q", got.ItemCode, got.ItemMatchStatus)
	}
}

// Fuzzy matching is only for rows with no code of their own; it stays visibly unconfirmed.
func TestSellInFuzzyOnlyWhenCodeMissingAndIsFlagged(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", "", "", "", "كلوريل ابيض 550 جم عبوة", 1, 245.61))
	if got.ItemCode != pmClorelCode {
		t.Fatalf("a row with no code may take the fuzzy candidate, got %q", got.ItemCode)
	}
	if got.ItemMatchStatus != "suggested" || got.SuggestedItemCode != pmClorelCode {
		t.Fatalf("fuzzy match must be flagged: status %q suggested %q", got.ItemMatchStatus, got.SuggestedItemCode)
	}
	if got.OfficialItemName != "" {
		t.Fatalf("an unconfirmed match has no official name, got %q", got.OfficialItemName)
	}
}

// A code that is not in Product Master is kept as the row's code; a similar-looking item is only suggested.
func TestSellInFuzzyNeverOverwritesRawCode(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", unknownERPCode, unknownERPCode, "", "كلوريل ابيض 550 جم عبوة", 1, 245.61))
	if got.ItemCode != unknownERPCode {
		t.Fatalf("raw code replaced by %q", got.ItemCode)
	}
	if got.ItemMatchStatus != "suggested" || got.SuggestedItemCode != pmClorelCode || got.SuggestedItemName != pmClorelName {
		t.Fatalf("suggestion missing: %q %q %q", got.ItemMatchStatus, got.SuggestedItemCode, got.SuggestedItemName)
	}
	if got.PricingWaveStatus != "unmatched" || got.OfficialCartonExclVATEGP != 0 || got.OfficialItemName != "" {
		t.Fatalf("an unconfirmed candidate must not price the row: %+v", got)
	}
	if got.Barcode != "" {
		t.Fatalf("barcode taken from the unconfirmed candidate: %q", got.Barcode)
	}
}

func TestSellInUnknownCodeWithoutCandidateStaysUnmatched(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", unknownERPCode, unknownERPCode, "", "صنف مجهول تماما", 1, 100))
	if got.ItemCode != unknownERPCode || got.ItemMatchStatus != "unmatched" || got.SuggestedItemCode != "" {
		t.Fatalf("got %q %q %q", got.ItemCode, got.ItemMatchStatus, got.SuggestedItemCode)
	}
}

// Legacy row whose raw code is not in Product Master: the fuzzy code written earlier is replaced by the raw one.
func TestSellInLegacyFuzzyCodeRestoredToRawWhenRawNotInProductMaster(t *testing.T) {
	c := sellInMatchClient(t)
	got := matchEnrichOne(c, matchRow("r1", pmClorelCode, unknownERPCode, pmShrinkBC, "كلوريل ابيض 550 جم عبوة", 1, 245.61))
	if got.ItemCode != unknownERPCode {
		t.Fatalf("raw item_group code not restored, got %q", got.ItemCode)
	}
}
