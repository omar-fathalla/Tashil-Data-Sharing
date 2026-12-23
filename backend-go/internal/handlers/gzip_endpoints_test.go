package handlers

import (
	"compress/gzip"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
	"github.com/tashil/data-sharing/backend/internal/service/ingestion"
	"github.com/tashil/data-sharing/backend/internal/service/monthlysummary"
)

// Verifies that CORS -> Gzip -> ETag -> mux compresses all large (>= 1 KB) JSON
// responses across executive-summary, cpfr, ingest/archive, stores, store-matrix,
// and analytics/records when Accept-Encoding: gzip is sent (TDS-28).
func TestGzipMiddlewareCompressesAllDashboardAndExplorerEndpoints(t *testing.T) {
	ctx := context.Background()
	bqClient := bigquery.NewClient("test-project", "test-dataset", true)
	fsClient := firestore.NewClient("test-db", true)
	agent := gemini.NewAgent("", "gemini-3.8-flash", true)
	proc := ingestion.NewProcessor(agent, bqClient, fsClient)

	const tenantID = "tenant-gzip-test"

	var stores []domain.Store
	var facts []domain.SellOutFact
	for i := 0; i < 40; i++ {
		storeID := fmt.Sprintf("store-%02d", i)
		storeName := fmt.Sprintf("فرع رقم %02d - سلسلة اختبار كبيرة", i)
		stores = append(stores, domain.Store{
			ID:         storeID,
			TenantID:   tenantID,
			Chain:      "fathalla",
			BranchName: storeName,
		})
		facts = append(facts, domain.SellOutFact{
			RecordID:        fmt.Sprintf("so-%02d", i),
			TenantID:        tenantID,
			RetailerChain:   "fathalla",
			StoreID:         storeID,
			StoreName:       storeName,
			Barcode:         fmt.Sprintf("622115500%04d", i),
			SKUName:         fmt.Sprintf("صنف تجريبي رقم %02d", i),
			Category:        "زيوت طعام",
			QuantitySold:    10 + i,
			NetRevenue:      float64(1000 + i*100),
			UnitPrice:       100,
			TransactionDate: "2026-10-15",
		})
		_ = proc.SaveArchivedFile(
			tenantID,
			fmt.Sprintf("batch-%02d", i),
			fmt.Sprintf("upload_%02d.xlsx", i),
			[]byte("a,b\n1,2\n"),
			"fathalla",
			"2026",
			"10",
			10,
			100,
			5000,
		)
	}
	if _, err := fsClient.UpsertStoresByTenant(ctx, tenantID, stores, true); err != nil {
		t.Fatal(err)
	}
	if err := bqClient.InsertSellOutFacts(ctx, facts); err != nil {
		t.Fatal(err)
	}

	analyticsHandler := NewAnalyticsHandler(bqClient)
	analyticsHandler.WithMonthlySummary(monthlysummary.Options{UseMock: true})
	storeHandler := NewStoreHandler(fsClient)
	uploadHandler := NewUploadHandler(proc)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v1/analytics/executive-summary", analyticsHandler.HandleExecutiveSummary)
	mux.HandleFunc("GET /api/v1/analytics/cpfr", analyticsHandler.HandleCPFRDashboard)
	mux.HandleFunc("GET /api/v1/analytics/store-matrix", analyticsHandler.HandleStoreMatrix)
	mux.HandleFunc("GET /api/v1/analytics/records", analyticsHandler.HandleRecords)
	mux.HandleFunc("GET /api/v1/ingest/archive", uploadHandler.HandleListArchive)
	mux.HandleFunc("GET /api/v1/stores", storeHandler.HandleGetStores)

	// Same middleware order as cmd/server/main.go: CORS -> Gzip -> ETag -> mux
	handler := middleware.CORS(middleware.Gzip(middleware.ETag(mux)))

	endpoints := []string{
		"/api/v1/analytics/executive-summary?year=2026&month=10",
		"/api/v1/analytics/cpfr?year=2026",
		"/api/v1/analytics/store-matrix?year=2026",
		"/api/v1/analytics/records?year=2026&limit=25",
		"/api/v1/ingest/archive",
		"/api/v1/stores",
	}

	for _, ep := range endpoints {
		t.Run(ep, func(t *testing.T) {
			req := authenticatedRequestAs(http.MethodGet, ep, tenantID, domain.RoleVendorAdmin)
			req.Header.Set("Origin", "https://www.data.sw-point.com")
			req.Header.Set("Accept-Encoding", "gzip, deflate, br, zstd")

			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)

			if rec.Code != http.StatusOK {
				t.Fatalf("status=%d body=%s", rec.Code, rec.Body.String())
			}
			if got := rec.Header().Get("Content-Encoding"); got != "gzip" {
				t.Fatalf("expected Content-Encoding: gzip, got %q (raw len=%d)", got, rec.Body.Len())
			}
			vary := strings.Join(rec.Header().Values("Vary"), ", ")
			if !strings.Contains(strings.ToLower(vary), "accept-encoding") {
				t.Fatalf("expected Vary to contain Accept-Encoding, got %q", vary)
			}
			if ao := rec.Header().Get("Access-Control-Allow-Origin"); ao != "https://www.data.sw-point.com" {
				t.Fatalf("expected CORS origin preserved, got %q", ao)
			}

			zr, err := gzip.NewReader(rec.Body)
			if err != nil {
				t.Fatalf("invalid gzip stream: %v", err)
			}
			plain, err := io.ReadAll(zr)
			_ = zr.Close()
			if err != nil {
				t.Fatalf("gzip read: %v", err)
			}
			if len(plain) < 1024 {
				t.Fatalf("test fixture too small (%d bytes); expected >= 1024", len(plain))
			}
			if !json.Valid(plain) {
				t.Fatalf("decompressed body is not valid JSON")
			}
		})
	}
}
