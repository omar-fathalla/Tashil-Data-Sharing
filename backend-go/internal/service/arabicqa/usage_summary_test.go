package arabicqa

import (
	"math"
	"net/http"
	"strings"
	"testing"
	"time"
)

func usageEntry(ts time.Time, tenant, provider, model, outcome string, calls int, in, out, micro int64) QuestionLogEntry {
	return QuestionLogEntry{
		ID: "q_" + ts.Format("150405") + tenant, TenantID: tenant, UserID: "u_" + tenant, ReportID: "rep_" + tenant,
		QuestionRedacted: "سؤال", Status: "ok", ModelUsed: model, Provider: provider, AICalls: calls,
		InputTokens: in, OutputTokens: out, CostMicroUSD: micro, Outcome: outcome, CreatedAt: ts,
	}
}

func near(a, b float64) bool { return math.Abs(a-b) < 1e-9 }

func TestBuildAIUsageSummaryAggregates(t *testing.T) {
	now := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
	long := strings.Repeat("س", 120)
	entries := []QuestionLogEntry{
		usageEntry(time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC), "adeco", "anthropic", "claude-sonnet-5-5", "ok", 2, 10000, 500, 70000),
		usageEntry(time.Date(2026, 12, 10, 8, 0, 0, 0, time.UTC), "adeco", "anthropic", "claude-sonnet-5-5", "ok", 3, 20000, 1000, 130000),
		usageEntry(time.Date(2026, 12, 10, 11, 0, 0, 0, time.UTC), "pepsi", "gemini", "gemini-3.8-flash", "fallback", 2, 5000, 300, 0),
		// Outside the month window and quota rejections must not count.
		usageEntry(time.Date(2026, 11, 30, 23, 59, 0, 0, time.UTC), "adeco", "anthropic", "claude-sonnet-5-5", "ok", 2, 1, 1, 999999),
		{TenantID: "adeco", Status: "quota_exceeded", CreatedAt: time.Date(2026, 12, 10, 10, 0, 0, 0, time.UTC)},
		{TenantID: "adeco", Status: "data_unavailable", Outcome: "error", CreatedAt: time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC)},
	}
	entries[2].QuestionRedacted = long
	ledger := int64(200000)

	sum := BuildAIUsageSummary(entries, AIUsageSummaryInput{
		Month: "2026-12", Now: now, LedgerMicroUSD: &ledger, CreditUSD: 200, SwitchUSD: 180,
		Pricing: AIUsagePricing{Model: "claude-sonnet-5-5", InputUSDPerMTok: 2, OutUSDPerMTok: 10}, RecentLimit: 2,
	})

	if sum.Month != "2026-12" || !sum.IsCurrentMonth {
		t.Fatalf("month=%s current=%v", sum.Month, sum.IsCurrentMonth)
	}
	if sum.Questions.Month != 4 || sum.Questions.Today != 2 || sum.Questions.AIQuestions != 3 {
		t.Fatalf("questions = %+v", sum.Questions)
	}
	if sum.Tokens.Input != 35000 || sum.Tokens.Output != 1800 || sum.Tokens.AICalls != 7 {
		t.Fatalf("tokens = %+v", sum.Tokens)
	}
	// 200000 µUSD cost of the three AI questions = $0.20, averaged over the 3 questions that used AI.
	if !near(sum.Spend.LoggedSpendUSD, 0.2) || !near(sum.Questions.AvgCostUSD, 0.066667) {
		t.Fatalf("logged=%v avg=%v", sum.Spend.LoggedSpendUSD, sum.Questions.AvgCostUSD)
	}
	if sum.ByOutcome["ok"] != 2 || sum.ByOutcome["fallback"] != 1 || sum.ByOutcome["error"] != 1 {
		t.Fatalf("outcomes = %v", sum.ByOutcome)
	}

	if len(sum.ByTenant) != 2 || sum.ByTenant[0].Key != "adeco" || !near(sum.ByTenant[0].CostUSD, 0.2) || sum.ByTenant[0].Questions != 3 {
		t.Fatalf("by tenant = %+v", sum.ByTenant)
	}
	if len(sum.ByModel) != 3 || sum.ByModel[0].Provider != "anthropic" || sum.ByModel[0].Model != "claude-sonnet-5-5" || sum.ByModel[0].Questions != 2 {
		t.Fatalf("by model = %+v", sum.ByModel)
	}

	// One bucket per day up to today, zero-filled.
	if len(sum.ByDay) != 10 || sum.ByDay[0].Key != "2026-12-01" || sum.ByDay[9].Key != "2026-12-10" {
		t.Fatalf("by day = %+v", sum.ByDay)
	}
	if !near(sum.ByDay[0].CostUSD, 0.07) || sum.ByDay[4].Questions != 0 || !near(sum.ByDay[9].CostUSD, 0.13) || sum.ByDay[9].Questions != 2 {
		t.Fatalf("daily buckets wrong: %+v", sum.ByDay)
	}

	if len(sum.Recent) != 2 || !sum.Recent[0].CreatedAt.After(sum.Recent[1].CreatedAt) || sum.Recent[0].TenantID != "pepsi" {
		t.Fatalf("recent = %+v", sum.Recent)
	}
	if n := len([]rune(sum.Recent[0].QuestionPreview)); n != previewRunes+1 {
		t.Fatalf("preview should be truncated to %d runes + ellipsis, got %d", previewRunes, n)
	}

	// The ledger is the headline; credit and switch budget are measured against it.
	if !sum.Spend.LedgerAvailable || !near(sum.Spend.MonthSpendUSD, 0.2) || !near(sum.Spend.CreditRemainingUSD, 199.8) ||
		!near(sum.Spend.SwitchBudgetRemainingUSD, 179.8) || sum.Spend.SwitchedToGeminiThisMonth {
		t.Fatalf("spend = %+v", sum.Spend)
	}
	if sum.Pricing.InputUSDPerMTok != 2 || sum.Pricing.OutUSDPerMTok != 10 {
		t.Fatalf("pricing = %+v", sum.Pricing)
	}
}

func TestBuildAIUsageSummaryEdgeCases(t *testing.T) {
	t.Run("past month lists every day and ignores today", func(t *testing.T) {
		now := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
		sum := BuildAIUsageSummary(nil, AIUsageSummaryInput{Month: "2026-02", Now: now, CreditUSD: 200, SwitchUSD: 180})
		if sum.IsCurrentMonth || len(sum.ByDay) != 28 || sum.Questions.Today != 0 {
			t.Fatalf("current=%v days=%d today=%d", sum.IsCurrentMonth, len(sum.ByDay), sum.Questions.Today)
		}
		if sum.Spend.LedgerAvailable || sum.Spend.MonthSpendUSD != 0 || sum.Spend.CreditRemainingUSD != 200 {
			t.Fatalf("spend = %+v", sum.Spend)
		}
		if sum.ByTenant != nil && len(sum.ByTenant) != 0 {
			t.Fatalf("by tenant = %+v", sum.ByTenant)
		}
	})
	t.Run("budget exhausted and credit overrun never go negative", func(t *testing.T) {
		over := int64(205_000_000)
		sum := BuildAIUsageSummary(nil, AIUsageSummaryInput{
			Month: "2026-12", Now: time.Date(2026, 12, 10, 0, 0, 0, 0, time.UTC), LedgerMicroUSD: &over, CreditUSD: 200, SwitchUSD: 180,
		})
		if sum.Spend.CreditRemainingUSD != 0 || sum.Spend.SwitchBudgetRemainingUSD != 0 || !sum.Spend.SwitchedToGeminiThisMonth || sum.Spend.CreditUsedPct != 100 {
			t.Fatalf("spend = %+v", sum.Spend)
		}
	})
	t.Run("without a ledger the logged sum is the headline", func(t *testing.T) {
		now := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
		e := usageEntry(now.Add(-time.Hour), "adeco", "anthropic", "m", "ok", 1, 1, 1, 500_000)
		sum := BuildAIUsageSummary([]QuestionLogEntry{e}, AIUsageSummaryInput{Month: "2026-12", Now: now, CreditUSD: 200, SwitchUSD: 180})
		if sum.Spend.LedgerAvailable || !near(sum.Spend.MonthSpendUSD, 0.5) {
			t.Fatalf("spend = %+v", sum.Spend)
		}
	})
}

func TestParseUsageMonth(t *testing.T) {
	from, to, err := ParseUsageMonth("2026-12")
	if err != nil || !from.Equal(time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)) || !to.Equal(time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)) {
		t.Fatalf("from=%v to=%v err=%v", from, to, err)
	}
	for _, bad := range []string{"", "2026-13", "12-2026", "2026-1-1", "abc"} {
		if _, _, err := ParseUsageMonth(bad); err == nil {
			t.Fatalf("%q should be rejected", bad)
		}
	}
}

func TestQuestionLogRecordsOutcomeAndUsage(t *testing.T) {
	t.Run("primary provider answer is ok", func(t *testing.T) {
		_ = captureLog(t)
		fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
			if n == 1 {
				writeAnthropicToolUse(w, 1200, 80, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
				return
			}
			writeAnthropicText(w, anthropicTestFinalJSON, 2000, 150)
		})
		svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})
		if _, err := askOOS(t, svc); err != nil {
			t.Fatal(err)
		}
		e := lastQuestionLog(t, svc)
		if e.Outcome != "ok" || e.Provider != ProviderAnthropic || e.AICalls != 2 || e.InputTokens != 3200 || e.OutputTokens != 230 || e.CostMicroUSD <= 0 || e.ReportID == "" {
			t.Fatalf("log entry = %+v", e)
		}
	})
	t.Run("gemini retry after an Anthropic failure is a fallback", func(t *testing.T) {
		_ = captureLog(t)
		an := newAnthropicFake(t, func(_ int, _ map[string]interface{}, w http.ResponseWriter) {
			w.WriteHeader(http.StatusBadRequest)
			_, _ = w.Write([]byte(`{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}`))
		})
		svc := newBothProvidersService(newGeminiCounter(t), an.srv.URL, "anthropic", AnthropicConfig{})
		if _, err := askOOS(t, svc); err != nil {
			t.Fatal(err)
		}
		if e := lastQuestionLog(t, svc); e.Outcome != "fallback" || e.Provider != ProviderGemini {
			t.Fatalf("log entry = %+v", e)
		}
	})
	t.Run("all tools failing is an error", func(t *testing.T) {
		_ = captureLog(t)
		fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
			if n == 1 {
				writeAnthropicToolUse(w, 100, 10, [2]string{"toolu_01", ToolDataCoverage})
				return
			}
			writeAnthropicText(w, anthropicTestFinalJSON, 100, 10)
		})
		svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{}).
			WithToolRunner(NewBigQueryToolRunner(&selectiveFailBQClient{failSQLContains: "tashil", rows: nil},
				ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))
		if _, err := askOOS(t, svc); err == nil {
			t.Fatal("expected an error")
		}
		if e := lastQuestionLog(t, svc); e.Outcome != "error" {
			t.Fatalf("log entry = %+v", e)
		}
	})
}

func lastQuestionLog(t *testing.T, svc *Service) QuestionLogEntry {
	t.Helper()
	store, ok := svc.chatStore.(*inMemoryChatStore)
	if !ok {
		t.Fatalf("unexpected chat store %T", svc.chatStore)
	}
	store.mu.Lock()
	defer store.mu.Unlock()
	if len(store.logs) == 0 {
		t.Fatal("no question log recorded")
	}
	return store.logs[len(store.logs)-1]
}
