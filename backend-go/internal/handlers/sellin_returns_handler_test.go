package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

func returnsFixtureClient(t *testing.T) *bigquery.Client {
	t.Helper()
	bqRepo := bigquery.NewClient("tashil-test", "retail", true)
	_ = bqRepo.ClearTenantData(context.Background(), "all")
	bqRepo.ReplaceSellInRecords("tenant-adeco", []domain.SellInRecord{
		{RecordID: "1", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 1, CustomerName: "qa branch east", Governorate: "الإسكندرية", CustomerBranchCode: "qa-a", ItemName: "منظف QA", ItemCode: "QA-1", ItemGroup: "منظفات", NetValueEGP: 200, NetQtyCases: 20},
		{RecordID: "2", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 1, CustomerName: "qa branch east", Governorate: "الإسكندرية", CustomerBranchCode: "qa-a", ItemName: "منظف QA", ItemCode: "QA-1", ItemGroup: "منظفات", NetValueEGP: -50, NetQtyCases: -5, TransactionType: "مرتجع (Return)"},
		{RecordID: "3", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 2, CustomerName: "qa branch cairo", Governorate: "القاهرة", CustomerBranchCode: "qa-b", ItemName: "ملمع QA", ItemCode: "QA-2", ItemGroup: "عناية", NetValueEGP: 100, NetQtyCases: 10},
		{RecordID: "4", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 2, CustomerName: "qa branch cairo", Governorate: "القاهرة", CustomerBranchCode: "qa-b", ItemName: "ملمع QA", ItemCode: "QA-2", ItemGroup: "عناية", NetValueEGP: -120, NetQtyCases: -12, TransactionType: "مرتجع (Return)"},
		{RecordID: "5", TenantID: "tenant-adeco", RetailerChain: "kazyon", Year: 2025, MonthNum: 6, CustomerName: "qa kazyon", Governorate: "القاهرة", CustomerBranchCode: "kz-1", ItemName: "منظف QA", ItemCode: "QA-1", ItemGroup: "منظفات", NetValueEGP: 300, NetQtyCases: 30},
		{RecordID: "6", TenantID: "tenant-adeco", RetailerChain: "kazyon", Year: 2025, MonthNum: 6, CustomerName: "qa kazyon", Governorate: "القاهرة", CustomerBranchCode: "kz-1", ItemName: "منظف QA", ItemCode: "QA-1", ItemGroup: "منظفات", NetValueEGP: -30, NetQtyCases: -3, TransactionType: "مرتجع (Return)"},
	})
	return bqRepo
}

func decodeReturns(t *testing.T, w *httptest.ResponseRecorder) bigquery.SellInReturnsReport {
	t.Helper()
	if w.Code != http.StatusOK {
		t.Fatalf("status %d body %s", w.Code, w.Body.String())
	}
	var rep bigquery.SellInReturnsReport
	if err := json.NewDecoder(w.Body).Decode(&rep); err != nil {
		t.Fatal(err)
	}
	return rep
}

func returnsRequestAs(target string, claims *domain.UserClaims) *http.Request {
	req := httptest.NewRequest(http.MethodGet, target, nil)
	return req.WithContext(context.WithValue(req.Context(), middleware.UserClaimsContextKey, claims))
}

func TestHandleSellInReturns_SyntheticAggregation(t *testing.T) {
	h := NewAnalyticsHandler(returnsFixtureClient(t))
	w := httptest.NewRecorder()
	h.HandleSellInReturns(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-returns?year=2026", "tenant-adeco"))
	rep := decodeReturns(t, w)
	if !rep.DataReady || rep.Year != 2026 {
		t.Fatalf("data_ready=%v year=%d", rep.DataReady, rep.Year)
	}
	if len(rep.Months) != 2 {
		t.Fatalf("months %v", rep.Months)
	}
	if rep.KPIs.ReturnsValueEGP != 170 {
		t.Fatalf("returns %v", rep.KPIs.ReturnsValueEGP)
	}
	if rep.KPIs.NetValueEGP != 130 {
		t.Fatalf("net must be gross − returns = 300 − 170, got %v", rep.KPIs.NetValueEGP)
	}
	if len(rep.TopReturnedProducts) == 0 || rep.TopReturnedProducts[0].ReturnsValueEGP <= 0 {
		t.Fatalf("top products: %+v", rep.TopReturnedProducts)
	}

	wCached := httptest.NewRecorder()
	h.HandleSellInReturns(wCached, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-returns?year=2026", "tenant-adeco"))
	if cached := decodeReturns(t, wCached); cached.KPIs.ReturnsValueEGP != 170 {
		t.Fatalf("cached returns %v", cached.KPIs.ReturnsValueEGP)
	}
}

func TestHandleSellInReturns_NotLoadedIs503AndNeverEmpty200(t *testing.T) {
	bqRepo := returnsFixtureClient(t)
	h := NewAnalyticsHandler(bqRepo)
	w := httptest.NewRecorder()
	h.HandleSellInReturns(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-returns", "tenant-other"))
	if w.Code != http.StatusServiceUnavailable {
		t.Fatalf("want 503 for a tenant without Sell-In rows, got %d %s", w.Code, w.Body.String())
	}
	var body map[string]any
	_ = json.NewDecoder(w.Body).Decode(&body)
	msg, _ := body["error"].(string)
	if !strings.Contains(msg, "بيانات التوريد") || body["data_ready"] != false {
		t.Fatalf("Arabic not-ready error expected, got %v", body)
	}

	// Once the data arrives the next request must see it (the 503 was not cached).
	bqRepo.ReplaceSellInRecords("tenant-other", []domain.SellInRecord{
		{RecordID: "o1", TenantID: "tenant-other", Year: 2026, MonthNum: 3, CustomerName: "x", CustomerBranchCode: "x", ItemCode: "P", NetValueEGP: 10, NetQtyCases: 1},
	})
	w2 := httptest.NewRecorder()
	h.HandleSellInReturns(w2, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-returns", "tenant-other"))
	if rep := decodeReturns(t, w2); rep.KPIs.GrossValueEGP != 10 {
		t.Fatalf("after load gross=%v", rep.KPIs.GrossValueEGP)
	}
}

func TestHandleSellInReturns_InvalidYearMonthAre400InArabic(t *testing.T) {
	h := NewAnalyticsHandler(returnsFixtureClient(t))
	cases := map[string]string{
		"year=abc":           "السنة",
		"year=0":             "السنة",
		"year=26":            "السنة",
		"year=2026&month=13": "الشهر",
		"year=2026&month=x":  "الشهر",
		"month=-1":           "الشهر",
	}
	for q, want := range cases {
		w := httptest.NewRecorder()
		h.HandleSellInReturns(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-returns?"+q, "tenant-adeco"))
		if w.Code != http.StatusBadRequest {
			t.Fatalf("%s: want 400, got %d", q, w.Code)
		}
		var body map[string]any
		_ = json.NewDecoder(w.Body).Decode(&body)
		if msg, _ := body["error"].(string); !strings.Contains(msg, want) {
			t.Fatalf("%s: Arabic error with %q expected, got %v", q, want, body)
		}
	}
}

func TestHandleSellInReturns_DefaultYearIsLatest(t *testing.T) {
	h := NewAnalyticsHandler(returnsFixtureClient(t))
	for _, target := range []string{"/api/v1/analytics/sell-in-returns", "/api/v1/analytics/sell-in-returns?year=latest"} {
		w := httptest.NewRecorder()
		h.HandleSellInReturns(w, authenticatedRequest(http.MethodGet, target, "tenant-adeco"))
		rep := decodeReturns(t, w)
		if rep.Year != 2026 {
			t.Fatalf("%s: year %d, want latest 2026", target, rep.Year)
		}
		if len(rep.AvailableYears) != 2 || rep.AvailableYears[1] != 2026 {
			t.Fatalf("available years %v", rep.AvailableYears)
		}
		if rep.KPIs.GrossValueEGP != 300 {
			t.Fatalf("years must not be merged: gross %v", rep.KPIs.GrossValueEGP)
		}
	}
}

func TestHandleSellInReturns_KAMScopedToChain(t *testing.T) {
	h := NewAnalyticsHandler(returnsFixtureClient(t))
	claims := &domain.UserClaims{UserID: "k", TenantID: "tenant-adeco", Role: domain.RoleChainKAM, AssignedChain: "kazyon"}
	w := httptest.NewRecorder()
	h.HandleSellInReturns(w, returnsRequestAs("/api/v1/analytics/sell-in-returns?chain=fathalla", claims))
	rep := decodeReturns(t, w)
	if rep.Year != 2025 || rep.KPIs.ReturnsValueEGP != 30 {
		t.Fatalf("KAM must only see kazyon: year=%d returns=%v", rep.Year, rep.KPIs.ReturnsValueEGP)
	}
	if len(rep.Chains) != 1 || rep.Chains[0].Key != "kazyon" {
		t.Fatalf("KAM chain options %+v", rep.Chains)
	}
}

func TestHandleSellInReturns_FieldSupervisorScopedToRegion(t *testing.T) {
	h := NewAnalyticsHandler(returnsFixtureClient(t))
	claims := &domain.UserClaims{UserID: "s", TenantID: "tenant-adeco", Role: domain.RoleFieldSupervisor, AssignedRegion: "شرق الإسكندرية"}
	w := httptest.NewRecorder()
	h.HandleSellInReturns(w, returnsRequestAs("/api/v1/analytics/sell-in-returns?year=2026", claims))
	rep := decodeReturns(t, w)
	if len(rep.Branches) != 1 || rep.Branches[0].BranchKey != "qa-a" {
		t.Fatalf("supervisor must only see Alexandria-east branches, got %+v", rep.Branches)
	}
	if rep.KPIs.ReturnsValueEGP != 50 {
		t.Fatalf("supervisor KPIs leak other regions: %v", rep.KPIs.ReturnsValueEGP)
	}
}
