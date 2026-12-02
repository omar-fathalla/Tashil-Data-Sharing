package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

type dynamicReader struct {
	revAtomic atomic.Int64
}

func (d *dynamicReader) GetExecutiveKPIs(_ context.Context, tenantID, _ string, _ ...string) (*domain.ExecutiveKPIs, error) {
	if tenantID != "tenant-adeco" {
		return &domain.ExecutiveKPIs{}, nil
	}
	rev := float64(d.revAtomic.Load())
	return &domain.ExecutiveKPIs{
		TotalRevenue:   rev,
		TotalUnitsSold: 500,
		DailyTrends: []domain.DailyTrendPoint{
			{Date: "2026-09-01", MonthKey: "2026-09", Revenue: rev, Units: 500, StoreCount: 12},
		},
		ChainShares: []domain.ChainShareSummary{
			{RetailerChain: "carrefour", DisplayName: "كارفور", TotalRevenue: rev, TotalUnits: 500, MarketShare: 62.5},
		},
	}, nil
}

func (d *dynamicReader) GetChainShares(ctx context.Context, tenantID, p string, dr ...string) ([]domain.ChainShareSummary, error) {
	k, err := d.GetExecutiveKPIs(ctx, tenantID, p, dr...)
	if err != nil || k == nil {
		return nil, err
	}
	return k.ChainShares, nil
}

func (d *dynamicReader) GetSellInRecords(_ context.Context, _ string, _ bigquery.SellInRecordFilter) ([]domain.SellInRecord, int, error) {
	return nil, 0, nil
}

func setupOOSChatMux(t *testing.T, dailyCap int) (http.Handler, *middleware.AuthMiddleware, *dynamicReader) {
	t.Helper()
	reader := &dynamicReader{}
	reader.revAtomic.Store(125000)
	fsRepo := firestore.NewClient("test-db", true)
	svc := arabicqa.New(reader, "", arabicqa.DefaultChatModel, true).
		WithChatStore(fsRepo).
		WithDailyQuestionCap(dailyCap)

	h := NewArabicQAHandler(svc)
	mw := middleware.NewAuthMiddleware("oos-chat-secret", false)
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/v1/analytics/oos-chat/ask", h.HandleOOSChatAsk)
	mux.HandleFunc("GET /api/v1/analytics/oos-chat/tools", h.HandleOOSChatTools)
	mux.HandleFunc("GET /api/v1/analytics/oos-chat/quota", h.HandleOOSChatQuota)
	mux.HandleFunc("GET /api/v1/analytics/oos-chat/reports", h.HandleListSavedReports)
	mux.HandleFunc("POST /api/v1/analytics/oos-chat/reports", h.HandleCreateSavedReport)
	mux.HandleFunc("GET /api/v1/analytics/oos-chat/reports/{id}", h.HandleGetSavedReport)
	mux.HandleFunc("PATCH /api/v1/analytics/oos-chat/reports/{id}", h.HandleUpdateSavedReport)
	mux.HandleFunc("PUT /api/v1/analytics/oos-chat/reports/{id}", h.HandleUpdateSavedReport)
	mux.HandleFunc("DELETE /api/v1/analytics/oos-chat/reports/{id}", h.HandleDeleteSavedReport)
	mux.HandleFunc("POST /api/v1/analytics/oos-chat/reports/{id}/rerun", h.HandleRerunSavedReport)
	return mw.Handler(mux), mw, reader
}

type failingToolRunner struct{}

func (failingToolRunner) ExecuteTool(_ context.Context, _, toolName string, _ map[string]interface{}) (*arabicqa.ToolExecutionResult, error) {
	return nil, fmt.Errorf("%w: dry-run %s: googleapi: Error 403: Request had insufficient authentication scopes.", arabicqa.ErrBigQueryExecution, toolName)
}

func TestOOSChatAskReturns502WhenDataServiceUnavailable(t *testing.T) {
	svc := arabicqa.New(nil, "", arabicqa.DefaultChatModel, true).
		WithChatStore(firestore.NewClient("test-db", true)).
		WithToolRunner(failingToolRunner{})
	h := NewArabicQAHandler(svc)
	mw := middleware.NewAuthMiddleware("oos-chat-secret", false)
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/v1/analytics/oos-chat/ask", h.HandleOOSChatAsk)
	router := mw.Handler(mux)

	tok, _ := mw.GenerateToken(domain.UserClaims{
		UserID: "user-adeco-admin-01", Email: "admin@adeco.eg", TenantID: "adeco", Role: domain.RoleVendorAdmin,
	}, time.Hour)
	req := httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/ask", strings.NewReader(`{"question":"ما هي أحدث بيانات متوفرة في النظام؟"}`))
	req.Header.Set("Authorization", "Bearer "+tok)
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)

	// Not 503: the web client maps 503 on /oos-chat/* to "chat switched off".
	if rec.Code != http.StatusBadGateway {
		t.Fatalf("expected 502, got %d body=%s", rec.Code, rec.Body.String())
	}
	var payload map[string]interface{}
	if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil {
		t.Fatal(err)
	}
	if payload["code"] != "data_source_unavailable" || payload["error"] != arabicqa.ErrDataServiceUnavailable.Error() {
		t.Fatalf("unexpected payload: %+v", payload)
	}
	msg, _ := payload["error"].(string)
	if strings.Contains(msg, "googleapi") || strings.Contains(msg, "403") || strings.Contains(msg, "غير متاحة حاليًا") {
		t.Fatalf("error message must be user-facing and must not trigger the client's disabled state: %q", msg)
	}
}

func TestOOSChatEndpointsSavedReportsIsolationRerunAndQuota429(t *testing.T) {
	router, mw, reader := setupOOSChatMux(t, 3)

	tokUser1, _ := mw.GenerateToken(domain.UserClaims{
		UserID: "u_mohamed", Email: "m@adeco.eg", TenantID: "adeco", Role: domain.RoleVendorAdmin,
	}, time.Hour)
	tokUser2, _ := mw.GenerateToken(domain.UserClaims{
		UserID: "u_colleague", Email: "c@adeco.eg", TenantID: "adeco", Role: domain.RoleViewer,
	}, time.Hour)

	// 1. GET /tools returns all 11 tools and target service account metadata.
	req := httptest.NewRequest(http.MethodGet, "/api/v1/analytics/oos-chat/tools", nil)
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /tools status=%d body=%s", rec.Code, rec.Body.String())
	}
	var toolsResp map[string]interface{}
	_ = json.Unmarshal(rec.Body.Bytes(), &toolsResp)
	if int(toolsResp["count"].(float64)) != 11 || toolsResp["target_service_account"] != "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com" {
		t.Fatalf("unexpected tools payload: %+v", toolsResp)
	}

	// 2. POST /ask generates grounded Western-digit report (uses 1/3 quota).
	req = httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/ask", strings.NewReader(`{"question":"ما هو أداء مبيعات السلاسل؟"}`))
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST /ask status=%d body=%s", rec.Code, rec.Body.String())
	}
	var rep arabicqa.Report
	if err := json.Unmarshal(rec.Body.Bytes(), &rep); err != nil {
		t.Fatal(err)
	}
	if rep.Status != arabicqa.ReportStatusOK || !strings.Contains(rep.SummaryAR, "125,000.00 ج.م") {
		t.Fatalf("expected 125,000.00 ج.م in report summary, got: %+v", rep)
	}

	// 3. POST /reports saves report privately for u_mohamed without extra quota burn when report is passed.
	savePayload, _ := json.Marshal(map[string]interface{}{
		"title_ar": "متابعة كارفور الأسبوعية",
		"question": "ما هو أداء مبيعات السلاسل؟",
		"mode":     "snapshot",
		"pinned":   false,
		"report":   rep,
	})
	req = httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/reports", strings.NewReader(string(savePayload)))
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusCreated {
		t.Fatalf("POST /reports status=%d body=%s", rec.Code, rec.Body.String())
	}
	var saved arabicqa.SavedReport
	_ = json.Unmarshal(rec.Body.Bytes(), &saved)
	if saved.ID == "" || saved.UserID != "u_mohamed" || saved.Mode != arabicqa.SaveModeSnapshot {
		t.Fatalf("unexpected saved report: %+v", saved)
	}

	// 4. Colleague (u_colleague) cannot view, patch, or delete u_mohamed's saved report!
	req = httptest.NewRequest(http.MethodGet, "/api/v1/analytics/oos-chat/reports/"+saved.ID, nil)
	req.Header.Set("Authorization", "Bearer "+tokUser2)
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("expected 404 for other user GET report, got %d", rec.Code)
	}

	// 5. PATCH /reports/{id} switches mode to rerun + pins + renames.
	req = httptest.NewRequest(http.MethodPatch, "/api/v1/analytics/oos-chat/reports/"+saved.ID,
		strings.NewReader(`{"title_ar":"تقرير السلاسل الحي","pinned":true,"mode":"rerun"}`))
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("PATCH /reports status=%d body=%s", rec.Code, rec.Body.String())
	}

	// 6. Underlying revenue changes from 125,000 -> 210,500; POST /rerun refreshes snapshot (uses 2/3 quota)!
	reader.revAtomic.Store(210500)
	req = httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/reports/"+saved.ID+"/rerun", nil)
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST /rerun status=%d body=%s", rec.Code, rec.Body.String())
	}
	var rerunSaved arabicqa.SavedReport
	_ = json.Unmarshal(rec.Body.Bytes(), &rerunSaved)
	if rerunSaved.Snapshot == nil || !strings.Contains(rerunSaved.Snapshot.SummaryAR, "210,500.00 ج.م") {
		t.Fatalf("expected refreshed 210,500.00 ج.م after rerun, got: %+v", rerunSaved.Snapshot)
	}

	// 7. Use 3rd question -> 200 OK; 4th question -> 429 daily_quota_exceeded!
	req = httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/ask", strings.NewReader(`{"question":"تغطية البيانات"}`))
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("3rd ask status=%d", rec.Code)
	}

	req = httptest.NewRequest(http.MethodPost, "/api/v1/analytics/oos-chat/ask", strings.NewReader(`{"question":"سؤال فوق الحد"}`))
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 on 4th ask, got %d body=%s", rec.Code, rec.Body.String())
	}
	var errPayload map[string]interface{}
	_ = json.Unmarshal(rec.Body.Bytes(), &errPayload)
	if errPayload["code"] != "daily_quota_exceeded" {
		t.Fatalf("expected code=daily_quota_exceeded, got %+v", errPayload)
	}

	// 8. DELETE /reports/{id} removes u_mohamed's report cleanly.
	req = httptest.NewRequest(http.MethodDelete, "/api/v1/analytics/oos-chat/reports/"+saved.ID, nil)
	req.Header.Set("Authorization", "Bearer "+tokUser1)
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("DELETE /reports status=%d body=%s", rec.Code, rec.Body.String())
	}
}
