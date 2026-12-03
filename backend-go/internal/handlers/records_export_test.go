package handlers

import (
	"context"
	"encoding/csv"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func seedManyRecords(t *testing.T, tenantID string, n int) *AnalyticsHandler {
	t.Helper()
	handler, bqClient := setupTestAnalyticsHandler()
	facts := make([]domain.SellOutFact, 0, n)
	for i := 0; i < n; i++ {
		facts = append(facts, domain.SellOutFact{
			RecordID: fmt.Sprintf("r%04d", i), TenantID: tenantID, RetailerChain: "fathalla", StoreID: "s1", StoreName: "فرع 1",
			Barcode: fmt.Sprintf("62211%08d", i), SKUName: "صنف", QuantitySold: 1, NetRevenue: 10, TransactionDate: "2026-10-31",
		})
	}
	if err := bqClient.InsertSellOutFacts(context.Background(), facts); err != nil {
		t.Fatal(err)
	}
	return handler
}

func TestHandleRecordsClampsLimitTo500(t *testing.T) {
	tenantID := "tenant-records-limit-test"
	handler := seedManyRecords(t, tenantID, 620)
	for _, c := range []struct {
		q    string
		want int
	}{{"limit=1000", 500}, {"limit=500", 500}, {"limit=0", 50}, {"", 50}, {"limit=20", 20}} {
		rec := httptest.NewRecorder()
		handler.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?supplier=all&"+c.q, tenantID))
		resp := decodeRecords(t, rec)
		raw, _ := json.Marshal(resp.Records)
		var page []domain.SellOutFact
		_ = json.Unmarshal(raw, &page)
		if resp.Limit != c.want || len(page) != c.want || resp.TotalCount != 620 {
			t.Errorf("%q: limit=%d rows=%d total=%d, want %d rows of 620", c.q, resp.Limit, len(page), resp.TotalCount, c.want)
		}
	}
}

func TestHandleRecordsExportReturnsEveryFilteredRow(t *testing.T) {
	tenantID := "tenant-records-export-test"
	handler := seedManyRecords(t, tenantID, 620)
	rec := httptest.NewRecorder()
	handler.HandleRecordsExport(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records/export?supplier=all&year=2026&month=10", tenantID))
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body.String())
	}
	if ct := rec.Header().Get("Content-Type"); !strings.HasPrefix(ct, "text/csv") {
		t.Fatalf("content type %q", ct)
	}
	if cd := rec.Header().Get("Content-Disposition"); !strings.Contains(cd, `filename="sell_out_2026-10-01_2026-10-31.csv"`) {
		t.Fatalf("content disposition %q", cd)
	}
	body := rec.Body.String()
	if !strings.HasPrefix(body, "\uFEFF") {
		t.Fatal("missing UTF-8 BOM for Excel")
	}
	rows, err := csv.NewReader(strings.NewReader(strings.TrimPrefix(body, "\uFEFF"))).ReadAll()
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != 621 || rows[0][0] != "التاريخ" || len(rows[1]) != len(recordsExportHeader) {
		t.Fatalf("rows=%d header=%v", len(rows), rows[0])
	}
	if last := rows[1]; last[14] != "" || last[17] != "" {
		t.Fatalf("cost columns must be blank without a price-list cost: %v", last)
	}
}
