package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

var aiUsageTestNow = time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)

func aiUsageTestHandler(t *testing.T) (*AIUsageHandler, *firestore.Client) {
	t.Helper()
	fs := firestore.NewClient("test-db", true)
	h := NewAIUsageHandler(fs, AIUsageConfig{
		MonthlyCreditUSD: 200,
		SwitchBudgetUSD:  180,
		Pricing:          arabicqa.AIUsagePricing{Provider: "anthropic", Model: "claude-sonnet-5-5", InputUSDPerMTok: 2, OutUSDPerMTok: 10},
	}).WithClock(func() time.Time { return aiUsageTestNow })
	return h, fs
}

func aiUsageRequest(target string, claims *domain.UserClaims) *http.Request {
	req := httptest.NewRequest(http.MethodGet, target, nil)
	if claims != nil {
		req = req.WithContext(context.WithValue(req.Context(), middleware.UserClaimsContextKey, claims))
	}
	return req
}

func TestAIUsageEndpointRejectsEveryoneButSuperAdmin(t *testing.T) {
	h, _ := aiUsageTestHandler(t)
	cases := map[string]*domain.UserClaims{
		"no claims":    nil,
		"vendor admin": {UserID: "u1", TenantID: "adeco", Email: "admin@adeco-retail.com", Role: domain.RoleVendorAdmin},
		"other tenant": {UserID: "u2", TenantID: "pepsi", Email: "a@pepsi.example", Role: domain.RoleVendorAdmin},
	}
	for name, claims := range cases {
		t.Run(name, func(t *testing.T) {
			req := aiUsageRequest("/api/v1/admin/ai-usage", claims)
			// Headers must never grant access.
			req.Header.Set("X-Tenant-ID", "system")
			req.Header.Set("X-Simulated-Role", "super_admin")
			rec := httptest.NewRecorder()
			h.HandleGetAIUsage(rec, req)
			if rec.Code != http.StatusForbidden {
				t.Fatalf("expected 403, got %d: %s", rec.Code, rec.Body.String())
			}
		})
	}
}

func TestAIUsageEndpointReturnsAggregates(t *testing.T) {
	h, fs := aiUsageTestHandler(t)
	ctx := context.Background()
	for i, e := range []arabicqa.QuestionLogEntry{
		{ID: "q1", TenantID: "adeco", UserID: "u1", ReportID: "rep_1", QuestionRedacted: "ما النواقص؟", Status: "ok", Provider: "anthropic",
			ModelUsed: "claude-sonnet-5-5", AICalls: 2, InputTokens: 10000, OutputTokens: 500, CostMicroUSD: 25000, Outcome: "ok", DurationMs: 4000,
			CreatedAt: time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC)},
		{ID: "q2", TenantID: "pepsi", UserID: "u2", ReportID: "rep_2", QuestionRedacted: "مبيعات", Status: "ok", Provider: "gemini",
			ModelUsed: "gemini-3.8-flash", AICalls: 2, InputTokens: 4000, OutputTokens: 200, Outcome: "fallback",
			CreatedAt: time.Date(2026, 12, 10, 9, 0, 0, 0, time.UTC)},
		{ID: "q3", TenantID: "adeco", UserID: "u1", ReportID: "rep_3", Status: "ok", Provider: "anthropic", ModelUsed: "claude-sonnet-5-5", AICalls: 1,
			InputTokens: 1, OutputTokens: 1, CostMicroUSD: 999, Outcome: "ok", CreatedAt: time.Date(2026, 11, 30, 23, 0, 0, 0, time.UTC)},
	} {
		if err := fs.RecordQuestionLog(ctx, e); err != nil {
			t.Fatalf("seed %d: %v", i, err)
		}
	}
	if _, err := fs.AddAIUsageMicroUSD(ctx, "2026-12", 25000); err != nil {
		t.Fatal(err)
	}

	super := &domain.UserClaims{UserID: "root", TenantID: "system", Email: "root@tashil.com", Role: domain.RoleSuperAdmin}
	rec := httptest.NewRecorder()
	h.HandleGetAIUsage(rec, aiUsageRequest("/api/v1/admin/ai-usage?month=2026-12&recent=1", super))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var got arabicqa.AIUsageSummary
	if err := json.NewDecoder(rec.Body).Decode(&got); err != nil {
		t.Fatal(err)
	}
	if got.Month != "2026-12" || got.Questions.Month != 2 || got.Questions.Today != 1 || got.Questions.AIQuestions != 2 {
		t.Fatalf("questions = %+v month=%s", got.Questions, got.Month)
	}
	if got.Spend.MonthSpendUSD != 0.025 || !got.Spend.LedgerAvailable || got.Spend.CreditRemainingUSD != 199.975 || got.Spend.SwitchBudgetRemainingUSD != 179.975 {
		t.Fatalf("spend = %+v", got.Spend)
	}
	if len(got.ByTenant) != 2 || got.ByTenant[0].Key != "adeco" || len(got.ByModel) != 2 || len(got.ByDay) != 10 {
		t.Fatalf("by_tenant=%+v by_model=%+v days=%d", got.ByTenant, got.ByModel, len(got.ByDay))
	}
	if len(got.Recent) != 1 || got.Recent[0].ReportID != "rep_2" || got.Recent[0].Outcome != "fallback" {
		t.Fatalf("recent = %+v", got.Recent)
	}
	if got.Pricing.InputUSDPerMTok != 2 || got.Pricing.OutUSDPerMTok != 10 {
		t.Fatalf("pricing = %+v", got.Pricing)
	}

	// The default month is the current UTC month; the previous month only sees its own question.
	rec = httptest.NewRecorder()
	h.HandleGetAIUsage(rec, aiUsageRequest("/api/v1/admin/ai-usage?month=2026-11", super))
	var nov arabicqa.AIUsageSummary
	_ = json.NewDecoder(rec.Body).Decode(&nov)
	if rec.Code != http.StatusOK || nov.Questions.Month != 1 || nov.IsCurrentMonth || len(nov.ByDay) != 30 {
		t.Fatalf("november: code=%d %+v days=%d", rec.Code, nov.Questions, len(nov.ByDay))
	}
	rec = httptest.NewRecorder()
	h.HandleGetAIUsage(rec, aiUsageRequest("/api/v1/admin/ai-usage", super))
	var def arabicqa.AIUsageSummary
	_ = json.NewDecoder(rec.Body).Decode(&def)
	if def.Month != "2026-12" || !def.IsCurrentMonth {
		t.Fatalf("default month = %s", def.Month)
	}
}

func TestAIUsageEndpointValidatesInput(t *testing.T) {
	h, _ := aiUsageTestHandler(t)
	super := &domain.UserClaims{UserID: "root", TenantID: "system", Role: domain.RoleSuperAdmin}
	for _, target := range []string{
		"/api/v1/admin/ai-usage?month=2026-13",
		"/api/v1/admin/ai-usage?month=december",
		"/api/v1/admin/ai-usage?recent=0",
		"/api/v1/admin/ai-usage?recent=abc",
	} {
		rec := httptest.NewRecorder()
		h.HandleGetAIUsage(rec, aiUsageRequest(target, super))
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("%s: expected 400, got %d", target, rec.Code)
		}
	}
}

type failingUsageSource struct{ ledgerErr bool }

func (f failingUsageSource) ListQuestionLogsBetween(context.Context, time.Time, time.Time, int) ([]arabicqa.QuestionLogEntry, error) {
	return nil, errors.New("firestore down")
}
func (f failingUsageSource) GetAIUsageMicroUSD(context.Context, string) (int64, error) {
	return 0, errors.New("ledger down")
}

func TestAIUsageEndpointStoreFailureIs500(t *testing.T) {
	h := NewAIUsageHandler(failingUsageSource{}, AIUsageConfig{}).WithClock(func() time.Time { return aiUsageTestNow })
	super := &domain.UserClaims{UserID: "root", TenantID: "system", Role: domain.RoleSuperAdmin}
	rec := httptest.NewRecorder()
	h.HandleGetAIUsage(rec, aiUsageRequest("/api/v1/admin/ai-usage", super))
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500, got %d", rec.Code)
	}
}
