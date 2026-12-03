package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

func cpfrHandlerClient(t *testing.T) *bigquery.Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", t.TempDir())
	c := bigquery.NewClient("p", "d", true)
	ctx := context.Background()
	row := func(id, chain, region string, cases, value float64) domain.SellInRecord {
		return domain.SellInRecord{
			RecordID: id, TenantID: "tenant-cpfrh", RetailerChain: chain, Year: 2026, MonthNum: 2, RegionCode: region,
			Sector: "MT", Brand: "فيبا", CustomerName: "عميل", CustomerBranchCode: chain + region, ItemName: "فيبا 1 لتر " + id,
			UnitsPerCarton: 10, SalesRep: "مندوب " + region, NetQtyCases: cases, NetValueEGP: value,
			TransactionType: "مسحوبات بيع (Sale)",
		}
	}
	if err := c.SetSellInRecords(ctx, "tenant-cpfrh", "h.xlsx", []domain.SellInRecord{
		row("a", "fathalla", "ALX", 10, 3000),
		row("b", "kazyon", "BRG", 5, 1500),
		row("c", "kazyon", "ALX", 2, 600),
	}); err != nil {
		t.Fatal(err)
	}
	return c
}

func cpfrRequestAs(target string, claims *domain.UserClaims) *http.Request {
	return returnsRequestAs(target, claims)
}

func cpfrServe(t *testing.T, h *AnalyticsHandler, req *http.Request) (*httptest.ResponseRecorder, domain.CPFRDashboardPayload) {
	t.Helper()
	w := httptest.NewRecorder()
	h.HandleCPFRDashboard(w, req)
	var p domain.CPFRDashboardPayload
	if w.Code == http.StatusOK {
		if err := json.Unmarshal(w.Body.Bytes(), &p); err != nil {
			t.Fatal(err)
		}
	}
	return w, p
}

func TestHandleCPFRDashboardRejectsBadParams(t *testing.T) {
	h := NewAnalyticsHandler(cpfrHandlerClient(t))
	admin := &domain.UserClaims{UserID: "a", TenantID: "tenant-cpfrh", Role: domain.RoleAdmin}
	for _, q := range []string{
		"year=abc", "year=1999", "month=13", "month=x", "lead_time_days=0", "lead_time_days=61",
		"safety_stock_days=-1", "safety_stock_days=99", "po_limit=-5", "po_limit=x", "stock_status=bogus",
	} {
		w, _ := cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?"+q, admin))
		if w.Code != http.StatusBadRequest {
			t.Errorf("%s: want 400, got %d", q, w.Code)
			continue
		}
		var body map[string]any
		_ = json.Unmarshal(w.Body.Bytes(), &body)
		if msg, _ := body["error"].(string); msg == "" || msg[0] < 0x80 {
			t.Errorf("%s: want an Arabic error message, got %v", q, body)
		}
	}
}

func TestHandleCPFRDashboardLatestPeriodAndPOLimit(t *testing.T) {
	h := NewAnalyticsHandler(cpfrHandlerClient(t))
	admin := &domain.UserClaims{UserID: "a", TenantID: "tenant-cpfrh", Role: domain.RoleAdmin}
	w, p := cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=latest&month=latest&po_limit=1", admin))
	if w.Code != http.StatusOK {
		t.Fatalf("want 200, got %d %s", w.Code, w.Body.String())
	}
	if p.Year != 2026 || p.Month != 2 || !p.DataReady {
		t.Fatalf("latest period: %d-%d ready=%v", p.Year, p.Month, p.DataReady)
	}
	if len(p.InventoryAndPOItems) != 1 || p.POTotalItems != 3 {
		t.Fatalf("po_limit=1 of 3: %d / %d", len(p.InventoryAndPOItems), p.POTotalItems)
	}
	if !p.Scope.ShowFinancials || len(p.SalesRepScorecards) == 0 {
		t.Fatalf("admin sees financials and reps")
	}
	_, all := cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=2026&po_limit=all", admin))
	if len(all.InventoryAndPOItems) != 3 {
		t.Fatalf("po_limit=all returns every row, got %d", len(all.InventoryAndPOItems))
	}
}

func TestHandleCPFRDashboardScopesByRole(t *testing.T) {
	h := NewAnalyticsHandler(cpfrHandlerClient(t))

	kam := &domain.UserClaims{UserID: "k", TenantID: "tenant-cpfrh", Role: domain.RoleChainKAM, AssignedChain: "kazyon"}
	_, p := cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=2026&chain=fathalla", kam))
	if !p.Scope.ChainLocked || p.RetailerChain != "kazyon" || p.Summary.SellInNetEGP != 2100 {
		t.Fatalf("KAM must be pinned to kazyon whatever chain is asked: chain=%q total=%.0f scope=%+v", p.RetailerChain, p.Summary.SellInNetEGP, p.Scope)
	}
	if p.Scope.ShowFinancials || len(p.SalesRepScorecards) != 0 {
		t.Fatalf("KAM must not see rep names / costs")
	}

	sup := &domain.UserClaims{UserID: "s", TenantID: "tenant-cpfrh", Role: domain.RoleFieldSupervisor, AssignedRegion: "BRG"}
	_, p = cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=2026&region=ALX", sup))
	if !p.Scope.RegionLocked || p.Summary.SellInNetEGP != 1500 || len(p.RegionOptions) != 1 || p.RegionOptions[0].Value != "BRG" {
		t.Fatalf("supervisor must be pinned to BRG: total=%.0f regions=%+v", p.Summary.SellInNetEGP, p.RegionOptions)
	}

	analyst := &domain.UserClaims{UserID: "x", TenantID: "tenant-cpfrh", Role: domain.RoleAnalyst}
	_, p = cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=2026", analyst))
	if p.Scope.ShowFinancials || p.Summary.SellInNetEGP != 5100 {
		t.Fatalf("analyst: all chains, no financials: %+v", p.Scope)
	}

	nsm := &domain.UserClaims{UserID: "n", TenantID: "tenant-cpfrh", Role: domain.RoleNationalSalesManager}
	_, p = cpfrServe(t, h, cpfrRequestAs("/api/v1/analytics/cpfr?year=2026", nsm))
	if !p.Scope.ShowFinancials || len(p.SalesRepScorecards) == 0 {
		t.Fatalf("national sales manager sees financials")
	}
}
