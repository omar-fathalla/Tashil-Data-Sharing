package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func decodeStoreMatrix(t *testing.T, rec *httptest.ResponseRecorder) domain.StoreMatrixResult {
	t.Helper()
	if rec.Code != http.StatusOK {
		t.Fatalf("expected HTTP 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var res domain.StoreMatrixResult
	if err := json.NewDecoder(rec.Body).Decode(&res); err != nil {
		t.Fatalf("failed to decode store matrix envelope: %v", err)
	}
	return res
}

func decodeStoreMatrixStores(t *testing.T, rec *httptest.ResponseRecorder) []domain.StoreBenchmarkItem {
	t.Helper()
	return decodeStoreMatrix(t, rec).Stores
}

func TestStoreMatrixEnvelopeShape(t *testing.T) {
	handler, bq := setupTestAnalyticsHandler()
	tn := "tenant-sm-envelope"
	facts := []domain.SellOutFact{
		{RecordID: "1", TenantID: tn, RetailerChain: "fathalla", StoreID: "fat_smouha", StoreName: "سموحة",
			SKUName: "x", QuantitySold: 31, NetRevenue: 700000, TransactionDate: "2026-01-05", IsOwnBrand: true},
		{RecordID: "2", TenantID: tn, RetailerChain: "fathalla", StoreID: "fat_unallocated", StoreName: domain.UnallocatedBranchName,
			SKUName: "x", QuantitySold: 3, NetRevenue: 900, TransactionDate: "2026-01-05", IsOwnBrand: true},
		{RecordID: "3", TenantID: tn, RetailerChain: "fathalla", StoreID: "fat_smouha", StoreName: "سموحة",
			SKUName: "x", QuantitySold: 1, NetRevenue: 10, TransactionDate: "2025-06-05", IsOwnBrand: true},
	}
	if err := bq.ReplaceTenantFacts(context.Background(), tn, facts); err != nil {
		t.Fatal(err)
	}

	rec := httptest.NewRecorder()
	handler.HandleStoreMatrix(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/store-matrix?year=latest", tn))
	raw := rec.Body.Bytes()
	var keys map[string]json.RawMessage
	if err := json.Unmarshal(raw, &keys); err != nil {
		t.Fatalf("response must be a JSON object: %v", err)
	}
	for _, k := range []string{"stores", "unallocated", "period", "total", "chains", "tiers", "tier_rule"} {
		if _, ok := keys[k]; !ok {
			t.Errorf("missing envelope key %q", k)
		}
	}
	res := decodeStoreMatrix(t, rec)
	if res.Total != 1 || len(res.Stores) != 1 || res.Stores[0].StoreID != "fat_smouha" {
		t.Fatalf("stores: %+v", res.Stores)
	}
	s := res.Stores[0]
	if s.Rank != 1 || s.Tier != "Tier A" || s.DaysCovered != 31 || s.VelocityUnitsPerDay != 1 || s.RetailerChainName == "" {
		t.Fatalf("store row: %+v", s)
	}
	if res.Unallocated.TotalRevenue != 900 {
		t.Fatalf("unallocated: %+v", res.Unallocated)
	}
	if res.Period.Year != 2026 || len(res.Period.AvailableYears) != 2 {
		t.Fatalf("period: %+v", res.Period)
	}
}

func TestStoreMatrixRejectsInvalidPeriod(t *testing.T) {
	handler, _ := setupTestAnalyticsHandler()
	for _, q := range []string{
		"month=13", "month=0x", "year=abc", "year=99", "same_months_as=1", "start_date=2026/01/01", "end_date=2026-02-31",
	} {
		rec := httptest.NewRecorder()
		handler.HandleStoreMatrix(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/store-matrix?"+q, "tenant-adeco"))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s: expected 400, got %d", q, rec.Code)
			continue
		}
		var body map[string]string
		if err := json.NewDecoder(rec.Body).Decode(&body); err != nil || body["error"] == "" {
			t.Errorf("%s: expected a JSON error body, got %v", q, err)
		}
	}
	for _, q := range []string{"", "year=2026", "year=2026&month=2", "month=12", "year=latest&month=1"} {
		rec := httptest.NewRecorder()
		handler.HandleStoreMatrix(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/store-matrix?"+q, "tenant-adeco"))
		if rec.Code != http.StatusOK {
			t.Errorf("%s: expected 200, got %d", q, rec.Code)
		}
	}
}
