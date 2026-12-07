package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

// BigQuery still holds incl.-VAT cost columns until the backfill runs; the explorer reprices from
// the price list and only costs months the list covers.
func TestRecordsFromBQRepricesExVATWithEffectiveDate(t *testing.T) {
	res := &bqsink.RecordsResult{
		Totals: bqsink.RecordsTotals{TotalCount: 3, NetRevenue: 3000, UnitsSold: 30, FactoryCost: 9999, GrossProfit: -1, MatchedRevForMargin: 3000},
		SKUs: []bqsink.RecordsSKU{
			{ItemCode: "A1", SKUName: "صنف أ", UnitsSold: 20, NetRevenue: 2400, FactoryUnitCost: 102.6, FactoryCost: 2052, CostedUnits: 10, CostedRevenue: 1200},
			{ItemCode: "B1", SKUName: "صنف ب", UnitsSold: 10, NetRevenue: 600, FactoryUnitCost: 50, FactoryCost: 500},
		},
		Page: []domain.SellOutFact{
			{RecordID: "r1", ItemCode: "A1", TransactionDate: "2026-08-31", QuantitySold: 10, NetRevenue: 1200, FactoryUnitCost: 102.6, TotalFactoryCost: 1026},
			{RecordID: "r2", ItemCode: "A1", TransactionDate: "2026-07-31", QuantitySold: 10, NetRevenue: 1200, FactoryUnitCost: 102.6, TotalFactoryCost: 1026},
		},
	}
	cost := recordsCost{effectiveFrom: "2026-08-01", unitCost: func(_, code string) (float64, bool) {
		if code == "A1" {
			return 90, true
		}
		return 0, true
	}}
	resp := buildRecordsResponseFromBQ(res, 50, 0, cost)
	byCode := map[string]domain.SellOutSKUSummary{}
	for _, s := range resp.SKUSummaries {
		byCode[s.ItemCode] = s
	}
	a, b := byCode["A1"], byCode["B1"]
	if !a.CostAvailable || a.TotalFactoryCost != 900 || a.RetailerGrossProfit != 300 || a.RetailerMarginPct != 25 {
		t.Fatalf("A1 must cost only the August units at 90 ex-VAT: %+v", a)
	}
	if b.CostAvailable || b.TotalFactoryCost != 0 || b.RetailerMarginPct != 0 {
		t.Fatalf("B1 has no price-list cost and must read as unavailable: %+v", b)
	}
	if resp.TotalFactoryCost != 900 || resp.TotalRetailerGrossProfit != 300 || resp.AvgRetailerMarginPct != 25 {
		t.Fatalf("totals must come from the repriced SKUs: cost=%v gp=%v margin=%v", resp.TotalFactoryCost, resp.TotalRetailerGrossProfit, resp.AvgRetailerMarginPct)
	}
	if resp.CostAvailableFrom != "2026-08-01" {
		t.Fatalf("cost_available_from=%q", resp.CostAvailableFrom)
	}
	page, _ := resp.Records.([]domain.SellOutFact)
	if len(page) != 2 {
		t.Fatalf("page=%v", resp.Records)
	}
	if r1, r2 := page[0], page[1]; r1.TotalFactoryCost != 900 || r2.TotalFactoryCost != 0 || r2.FactoryUnitCost != 0 {
		t.Fatalf("page rows not repriced: %+v / %+v", r1, r2)
	}
}

// Each chain's units are priced with that chain's own terms (synthetic K = 100: one chain with a
// 10/10 profile at 81, one with no profile at 90).
func TestRecordsFromBQPricesEachChainWithItsOwnTerms(t *testing.T) {
	unit := map[string]float64{"chain-a": 81, "chain-b": 90}
	cost := recordsCost{unitCost: func(chain, _ string) (float64, bool) { return unit[chain], true }}
	res := &bqsink.RecordsResult{
		Totals: bqsink.RecordsTotals{TotalCount: 2, NetRevenue: 2000, UnitsSold: 20},
		SKUs: []bqsink.RecordsSKU{{ItemCode: "A1", SKUName: "مثال", UnitsSold: 20, NetRevenue: 2000, CostedUnits: 20, CostedRevenue: 2000,
			Chains: []bqsink.RecordsSKUChain{{Chain: "chain-a", CostedUnits: 10}, {Chain: "chain-b", CostedUnits: 10}}}},
		Page: []domain.SellOutFact{
			{RecordID: "a", RetailerChain: "chain-a", ItemCode: "A1", TransactionDate: "2026-09-01", QuantitySold: 10, NetRevenue: 1000},
			{RecordID: "b", RetailerChain: "chain-b", ItemCode: "A1", TransactionDate: "2026-09-01", QuantitySold: 10, NetRevenue: 1000},
		},
	}
	resp := buildRecordsResponseFromBQ(res, 50, 0, cost)
	if resp.TotalFactoryCost != 1710 || resp.AvgRetailerMarginPct != 14.5 {
		t.Fatalf("all-chains total must sum each chain at its own cost (810 + 900): cost=%v margin=%v", resp.TotalFactoryCost, resp.AvgRetailerMarginPct)
	}
	page, _ := resp.Records.([]domain.SellOutFact)
	if page[0].RetailerMarginPct != 19 || page[1].RetailerMarginPct != 10 {
		t.Fatalf("row margins: %v / %v, want 19 / 10", page[0].RetailerMarginPct, page[1].RetailerMarginPct)
	}
	if got := recordsViewChains(res, ""); len(got) != 4 {
		t.Fatalf("all-chains view lists the result's chains: %v", got)
	}
	if got := recordsViewChains(res, "chain-a"); len(got) != 1 || got[0] != "chain-a" {
		t.Fatalf("a chain filter is the view: %v", got)
	}
}

// The explorer names the chains with no saved profile (priced with the defaults).
func TestHandleRecordsListsChainsWithoutDiscountProfile(t *testing.T) {
	handler, bqClient := setupTestAnalyticsHandler()
	tenantID := "tenant-records-chain-profile-test"
	fact := func(id, chain string) domain.SellOutFact {
		return domain.SellOutFact{RecordID: id, TenantID: tenantID, RetailerChain: chain, StoreID: chain + "_1", StoreName: "فرع مثال",
			Barcode: "6221155001111", SKUName: "مثال", QuantitySold: 1, NetRevenue: 10, TransactionDate: "2026-10-31"}
	}
	if err := bqClient.InsertSellOutFacts(context.Background(), []domain.SellOutFact{fact("a", "fathalla"), fact("b", "kazyon")}); err != nil {
		t.Fatal(err)
	}
	bqClient.SetChainDiscountProfiles(tenantID, []domain.ChainDiscountProfile{{Chain: "Fathalla", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10}})
	rec := httptest.NewRecorder()
	handler.HandleRecords(rec, authenticatedRequestAs(http.MethodGet, "/api/v1/analytics/records?supplier=all", tenantID, domain.RoleVendorAdmin))
	resp := decodeRecords(t, rec)
	if got := resp.ChainsWithoutDiscountProfile; len(got) != 1 || got[0] != "kazyon" {
		t.Fatalf("chains without a profile: %v, want [kazyon]", got)
	}
	rec = httptest.NewRecorder()
	handler.HandleRecords(rec, authenticatedRequestAs(http.MethodGet, "/api/v1/analytics/records?supplier=all&chain=fathalla", tenantID, domain.RoleVendorAdmin))
	if got := decodeRecords(t, rec).ChainsWithoutDiscountProfile; len(got) != 0 {
		t.Fatalf("a chain with a saved profile needs no note: %v", got)
	}
}

func TestHandleRecordsActiveStoresExcludeUnallocated(t *testing.T) {
	handler, bqClient := setupTestAnalyticsHandler()
	tenantID := "tenant-records-active-stores-test"
	fact := func(id, storeID, storeName string) domain.SellOutFact {
		return domain.SellOutFact{RecordID: id, TenantID: tenantID, RetailerChain: "fathalla", StoreID: storeID, StoreName: storeName,
			Barcode: "6221155001111", SKUName: "Adeco 1L", QuantitySold: 1, NetRevenue: 10, TransactionDate: "2026-10-31"}
	}
	if err := bqClient.InsertSellOutFacts(context.Background(), []domain.SellOutFact{
		fact("a", "fat_001", "فرع 1"), fact("b", "fat_002", "فرع 2"), fact("c", "fat_unallocated", "غير موزع على فرع"),
	}); err != nil {
		t.Fatal(err)
	}
	rec := httptest.NewRecorder()
	handler.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?supplier=all", tenantID))
	resp := decodeRecords(t, rec)
	if resp.TotalCount != 3 || resp.ActiveStoresCount != 2 {
		t.Fatalf("rows=%d active stores=%d, want 3 rows / 2 branches", resp.TotalCount, resp.ActiveStoresCount)
	}
}
