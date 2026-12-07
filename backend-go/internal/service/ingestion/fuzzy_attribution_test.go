package ingestion

import (
	"context"
	"path/filepath"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
)

// TDS-21: an upload row whose name only fuzzy-matches another item gets no item code, cost or margin.
func TestUploadFuzzyNameDoesNotAttributeAnotherItem(t *testing.T) {
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", filepath.Join(t.TempDir(), "pm"))
	ctx := context.Background()
	bqRepo := bigquery.NewClient("test-proj", "test-dataset", true)
	processor := NewProcessor(gemini.NewAgent("", "gemini-3.8-flash", true), bqRepo, firestore.NewClient("test-db", true))

	const tenantID = "tenant-fuzzy-attribution"
	if err := processor.ClearTenantData(ctx, tenantID); err != nil {
		t.Fatal(err)
	}
	if _, err := bqRepo.SetProductMaster(ctx, tenantID, &domain.ProductMasterSummaryResponse{
		TenantID: tenantID, DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		SourceFilename: "pm.xlsx", SheetDateLabel: "تحديث 01-01-2026",
		Items: []domain.ProductMasterItem{{
			SerialNo: 1, ItemCode: "FGPC-0500-0101", Barcode: "6223000000011", OfficialName: "ديفا 500 مل منظف ايدي جارد اقتصادي",
			Brand: "ديفا (Diva)", Category: "منظفات", ItemType: "عادي", UnitsPerCarton: 24, VATRate: 0.14,
			UnitPriceExclVAT: 10, UnitPriceInclVAT: 11.4, CartonPriceExclVAT: 240, CartonPriceInclVAT: 273.6,
			InvoiceDiscountPct: 0.10, IsPrimaryForBarcode: true,
		}},
	}); err != nil {
		t.Fatal(err)
	}

	header := "المجموعة,المورد,الباركود,الصنف,سموحة,ستانلى,الاجمالى,MONTH,كمية سموحة,كمية ستانلى,اجمالى كميات,YEAR\n"
	file := []byte(header +
		"منظف ايدي,ادكو (1),6223009999990,ديفا 500 مل منظف ايدى الترا نوريش,1500,0,1500,SEP,100,0,100,2026\n" +
		"منظف ايدي,ادكو (1),6223000000011,اسم تاجر مختلف,1500,0,1500,SEP,100,0,100,2026\n")
	if _, err := processor.ProcessUpload(ctx, tenantID, "out26-fathalla.csv", file, "fathalla"); err != nil {
		t.Fatalf("upload: %v", err)
	}
	recs, _, err := bqRepo.GetSellOutRecords(ctx, tenantID, bigquery.RecordFilter{Limit: 50, Supplier: "all_market"})
	if err != nil {
		t.Fatal(err)
	}
	byBarcode := map[string]domain.SellOutFact{}
	for _, r := range recs {
		byBarcode[r.Barcode] = r
	}
	nourish := byBarcode["6223009999990"]
	if nourish.RecordID == "" {
		t.Fatalf("the row with its own barcode must keep it, got %+v", recs)
	}
	if nourish.ItemCode != "" || nourish.FactoryUnitCost != 0 || nourish.RetailerMarginPct != 0 || nourish.UnitsPerCarton != 0 {
		t.Fatalf("a guessed item must not be applied at upload: %+v", nourish)
	}
	if nourish.ItemMatchStatus != "suggested" || nourish.SuggestedItemCode != "FGPC-0500-0101" {
		t.Fatalf("the refused guess is kept as a suggestion: %+v", nourish)
	}
	if known := byBarcode["6223000000011"]; known.ItemCode != "FGPC-0500-0101" || known.FactoryUnitCost == 0 || known.ItemMatchStatus != "" {
		t.Fatalf("an exact barcode match is unchanged: %+v", known)
	}
}
