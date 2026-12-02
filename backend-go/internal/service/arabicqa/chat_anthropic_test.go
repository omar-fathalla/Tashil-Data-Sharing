package arabicqa

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

const anthropicTestFinalJSON = `{"status":"ok","title_ar":"تقرير النواقص","summary_ar":"تم رصد {{fact:f1}} صنف متأثر."}`

var anthropicTestRows = []map[string]interface{}{
	{"retailer_chain": "carrefour", "store_name": "سيتي سنتر", "sku_name": "جبنة شيدر", "barcode": "6220001",
		"baseline_avg_units": 15.0, "recent_units": 0.0, "zero_sales_days": 5.0, "estimated_lost_revenue": 9750.25},
}

type anthropicFake struct {
	mu       sync.Mutex
	requests []map[string]interface{}
	headers  []http.Header
	handler  func(n int, req map[string]interface{}, w http.ResponseWriter)
	srv      *httptest.Server
}

func newAnthropicFake(t *testing.T, handler func(n int, req map[string]interface{}, w http.ResponseWriter)) *anthropicFake {
	t.Helper()
	f := &anthropicFake{handler: handler}
	f.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/messages" {
			http.NotFound(w, r)
			return
		}
		raw, _ := io.ReadAll(r.Body)
		var req map[string]interface{}
		_ = json.Unmarshal(raw, &req)
		f.mu.Lock()
		f.requests = append(f.requests, req)
		f.headers = append(f.headers, r.Header.Clone())
		n := len(f.requests)
		f.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		f.handler(n, req, w)
	}))
	t.Cleanup(f.srv.Close)
	return f
}

func (f *anthropicFake) count() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.requests)
}

func writeAnthropicToolUse(w http.ResponseWriter, in, out int, calls ...[2]string) {
	blocks := []map[string]interface{}{}
	for _, c := range calls {
		blocks = append(blocks, map[string]interface{}{
			"type": "tool_use", "id": c[0], "name": c[1], "input": map[string]interface{}{"limit": 5},
		})
	}
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"id": "msg_1", "type": "message", "role": "assistant", "stop_reason": "tool_use",
		"content": blocks,
		"usage":   map[string]interface{}{"input_tokens": in, "output_tokens": out},
	})
}

func writeAnthropicText(w http.ResponseWriter, text string, in, out int) {
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"id": "msg_2", "type": "message", "role": "assistant", "stop_reason": "end_turn",
		"content": []map[string]interface{}{{"type": "text", "text": text}},
		"usage":   map[string]interface{}{"input_tokens": in, "output_tokens": out},
	})
}

func newAnthropicTestService(apiBase string, cfg AnthropicConfig) *Service {
	cfg.APIKey = "sk-ant-test-key"
	cfg.APIBase = apiBase
	return New(nil, "", DefaultChatModel, false).
		WithChatProvider(ProviderAnthropic).
		WithAnthropic(cfg).
		WithChatStore(newInMemoryChatStore()).
		WithToolRunner(NewBigQueryToolRunner(
			&selectiveFailBQClient{failSQLContains: "never-matches", rows: anthropicTestRows},
			ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"},
		))
}

func askOOS(t *testing.T, svc *Service) (*Report, error) {
	t.Helper()
	rep, _, err := svc.AskReport(context.Background(), AskReportInput{
		TenantID: "tenant-adeco", UserID: "user_1", Question: "ما هي النواقص؟",
	})
	return rep, err
}

func TestAnthropicToolLoopHappyPath(t *testing.T) {
	logs := captureLog(t)
	fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
		if n == 1 {
			writeAnthropicToolUse(w, 1200, 80, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicText(w, anthropicTestFinalJSON, 2000, 150)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil {
		t.Fatalf("AskReport: %v", err)
	}
	if rep.Status != ReportStatusOK || len(rep.Sources) != 1 || rep.Sources[0].ToolName != ToolOOSZeroSalesCandidates {
		t.Fatalf("unexpected report: status=%s sources=%+v", rep.Status, rep.Sources)
	}
	if rep.ModelUsed != DefaultAnthropicModel {
		t.Fatalf("model_used for the UI footer = %q, want %q", rep.ModelUsed, DefaultAnthropicModel)
	}
	if strings.Contains(rep.SummaryAR, "{{") || !strings.Contains(rep.SummaryAR, "1") {
		t.Fatalf("server-side fact injection did not run: %q", rep.SummaryAR)
	}

	if fake.count() != 2 {
		t.Fatalf("expected 2 Anthropic calls, got %d", fake.count())
	}
	if got := fake.headers[0].Get("x-api-key"); got != "sk-ant-test-key" {
		t.Fatalf("x-api-key = %q", got)
	}
	if got := fake.headers[0].Get("anthropic-version"); got != anthropicAPIVersion {
		t.Fatalf("anthropic-version = %q", got)
	}
	first := fake.requests[0]
	if first["model"] != DefaultAnthropicModel || first["max_tokens"] != float64(DefaultAnthropicMaxOutputTokens) {
		t.Fatalf("model/max_tokens = %v/%v", first["model"], first["max_tokens"])
	}
	if _, has := first["tool_choice"]; has {
		t.Fatalf("tools must be allowed on the first turn, got tool_choice=%v", first["tool_choice"])
	}
	tools, _ := first["tools"].([]interface{})
	if len(tools) != len(VettedTools()) || len(tools) != 11 {
		t.Fatalf("expected the 11 fixed tools, got %d", len(tools))
	}
	for _, raw := range tools {
		tool := raw.(map[string]interface{})
		schema := tool["input_schema"].(map[string]interface{})
		if schema["type"] != "object" {
			t.Fatalf("tool %v input_schema.type = %v, want lowercase object", tool["name"], schema["type"])
		}
		if _, ok := findToolSpec(tool["name"].(string)); !ok {
			t.Fatalf("tool %v is not in the vetted catalog", tool["name"])
		}
	}

	// The second request must echo the assistant tool_use and answer it with a matching tool_result.
	msgs := fake.requests[1]["messages"].([]interface{})
	if len(msgs) != 3 {
		t.Fatalf("expected user, assistant(tool_use), user(tool_result); got %d messages", len(msgs))
	}
	assistant := msgs[1].(map[string]interface{})
	if assistant["role"] != "assistant" {
		t.Fatalf("message 2 role = %v", assistant["role"])
	}
	result := msgs[2].(map[string]interface{})
	blocks := result["content"].([]interface{})
	tr := blocks[0].(map[string]interface{})
	if result["role"] != "user" || tr["type"] != "tool_result" || tr["tool_use_id"] != "toolu_01" {
		t.Fatalf("unexpected tool_result message: %+v", result)
	}
	if !strings.Contains(tr["content"].(string), "result_id") {
		t.Fatalf("tool_result content should carry the sanitized payload, got %v", tr["content"])
	}

	out := logs.String()
	for _, want := range []string{
		"[oos-chat-ai-call] provider=anthropic model=claude-sonnet-5-5",
		"status=ok in=1200 out=80 stop=tool_use",
		"status=ok in=2000 out=150 stop=end_turn",
		"[oos-chat-question] tenant_id=tenant-adeco user_id=user_1",
		"provider=anthropic ai_calls=2 in=3200 out=230",
	} {
		if !strings.Contains(out, want) {
			t.Fatalf("missing %q in logs:\n%s", want, out)
		}
	}
	if strings.Contains(out, "sk-ant-test-key") {
		t.Fatalf("API key leaked to logs:\n%s", out)
	}

	store := svc.chatStore.(*inMemoryChatStore)
	if len(store.logs) != 1 || store.logs[0].Provider != ProviderAnthropic || store.logs[0].InputTokens != 3200 || store.logs[0].OutputTokens != 230 {
		t.Fatalf("question log token fields wrong: %+v", store.logs)
	}
	wantCost := int64(3200*DefaultInputUSDPerMTok + 230*DefaultOutputUSDPerMTok)
	spent, _ := svc.usageLedger().GetAIUsageMicroUSD(context.Background(), monthKeyUTC(time.Now()))
	if spent != wantCost || store.logs[0].CostMicroUSD != wantCost {
		t.Fatalf("ledger=%d logged=%d, want %d", spent, store.logs[0].CostMicroUSD, wantCost)
	}
}

func TestAnthropicLoopIsCapped(t *testing.T) {
	_ = captureLog(t)
	fake := newAnthropicFake(t, func(n int, req map[string]interface{}, w http.ResponseWriter) {
		if _, noTools := req["tool_choice"]; noTools {
			writeAnthropicText(w, anthropicTestFinalJSON, 500, 100)
			return
		}
		writeAnthropicToolUse(w, 500, 50,
			[2]string{"toolu_a" + string(rune('0'+n)), ToolOOSZeroSalesCandidates},
			[2]string{"toolu_b" + string(rune('0'+n)), ToolOOSZeroSalesCandidates})
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil || rep == nil {
		t.Fatalf("AskReport: rep=%v err=%v", rep, err)
	}
	// 3 tool rounds (2 calls each, capped at 6 total) + 1 forced final call.
	if got := fake.count(); got != maxToolRoundsPerReport+1 {
		t.Fatalf("expected %d Anthropic calls, got %d", maxToolRoundsPerReport+1, got)
	}
	last := fake.requests[len(fake.requests)-1]
	choice, _ := last["tool_choice"].(map[string]interface{})
	if choice["type"] != "none" {
		t.Fatalf("final turn must set tool_choice none, got %v", last["tool_choice"])
	}
	if len(last["tools"].([]interface{})) == 0 {
		t.Fatalf("tools must still be declared when history contains tool blocks")
	}
	if len(rep.Sources) == 0 || len(rep.Sources) > maxToolCallsPerReport {
		t.Fatalf("tool calls must be capped at %d, got %d sources", maxToolCallsPerReport, len(rep.Sources))
	}
}

func TestAnthropicInputTokenCapForcesFinalReport(t *testing.T) {
	_ = captureLog(t)
	fake := newAnthropicFake(t, func(n int, req map[string]interface{}, w http.ResponseWriter) {
		if n == 1 {
			writeAnthropicToolUse(w, 90_000, 50, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicText(w, anthropicTestFinalJSON, 95_000, 100)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{MaxInputTokensPerQuestion: 50_000})

	if _, err := askOOS(t, svc); err != nil {
		t.Fatalf("AskReport: %v", err)
	}
	if fake.count() != 2 {
		t.Fatalf("expected 2 calls, got %d", fake.count())
	}
	choice, _ := fake.requests[1]["tool_choice"].(map[string]interface{})
	if choice["type"] != "none" {
		t.Fatalf("once the per-question input cap is hit the next call must forbid tools, got %v", fake.requests[1]["tool_choice"])
	}
}

func TestAnthropicMaxOutputTokensConfigurable(t *testing.T) {
	_ = captureLog(t)
	fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
		if n == 1 {
			writeAnthropicToolUse(w, 10, 5, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicText(w, anthropicTestFinalJSON, 10, 5)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{MaxOutputTokens: 700, FinalMaxOutputTokens: 900, Model: "claude-custom"})
	rep, err := askOOS(t, svc)
	if err != nil {
		t.Fatal(err)
	}
	for i, req := range fake.requests {
		want := float64(900)
		if i == 0 {
			want = 700
		}
		if req["max_tokens"] != want || req["model"] != "claude-custom" {
			t.Fatalf("request %d max_tokens/model = %v/%v, want %v", i, req["max_tokens"], req["model"], want)
		}
	}
	if rep.ModelUsed != "claude-custom" {
		t.Fatalf("model_used = %q", rep.ModelUsed)
	}
}

func TestAnthropicAllToolCallsFailReturnsDataServiceUnavailable(t *testing.T) {
	logs := captureLog(t)
	var secondReq map[string]interface{}
	fake := newAnthropicFake(t, func(n int, req map[string]interface{}, w http.ResponseWriter) {
		if n == 1 {
			writeAnthropicToolUse(w, 100, 10, [2]string{"toolu_01", ToolDataCoverage})
			return
		}
		secondReq = req
		writeAnthropicText(w, `{"status":"insufficient_data","refusal_reason_ar":"لا توجد صلاحيات","title_ar":"x","summary_ar":"x"}`, 100, 10)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{}).
		WithToolRunner(NewBigQueryToolRunner(&selectiveFailBQClient{failSQLContains: "tashil", rows: nil},
			ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))

	rep, err := askOOS(t, svc)
	if !errors.Is(err, ErrDataServiceUnavailable) || rep != nil {
		t.Fatalf("expected ErrDataServiceUnavailable, got rep=%v err=%v", rep, err)
	}
	raw, _ := json.Marshal(secondReq["messages"])
	if !strings.Contains(string(raw), `"is_error":true`) || !strings.Contains(string(raw), "tool_execution_failed") {
		t.Fatalf("failed tool call should be reported as an is_error tool_result: %s", raw)
	}
	if strings.Contains(string(raw), "insufficient authentication scopes") {
		t.Fatalf("raw BigQuery error leaked to the model: %s", raw)
	}
	if !strings.Contains(logs.String(), "[oos-chat-tool-error] tenant_id=tenant-adeco tool=data_coverage_and_freshness path=anthropic bigquery=true") {
		t.Fatalf("expected a path=anthropic tool error log:\n%s", logs.String())
	}
}

func TestAnthropicHTTPFailureFallsBackToDeterministicAndRedactsKey(t *testing.T) {
	logs := captureLog(t)
	fake := newAnthropicFake(t, func(_ int, _ map[string]interface{}, w http.ResponseWriter) {
		w.WriteHeader(http.StatusUnauthorized)
		_, _ = w.Write([]byte(`{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key sk-ant-test-key"}}`))
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil || rep == nil {
		t.Fatalf("deterministic fallback should still answer, got rep=%v err=%v", rep, err)
	}
	out := logs.String()
	if !strings.Contains(out, "[oos-chat-ai-call] provider=anthropic") || !strings.Contains(out, "status=fail") ||
		!strings.Contains(out, "[oos-chat-ai-fallback]") {
		t.Fatalf("expected failed-call and fallback logs:\n%s", out)
	}
	if strings.Contains(out, "sk-ant-test-key") {
		t.Fatalf("API key leaked to logs:\n%s", out)
	}
	if fake.count() != 1 {
		t.Fatalf("a 401 must not be retried; expected exactly 1 call, got %d", fake.count())
	}
}

func TestAnthropicOverloadUsesFallbackModel(t *testing.T) {
	_ = captureLog(t)
	fake := newAnthropicFake(t, func(n int, req map[string]interface{}, w http.ResponseWriter) {
		if req["model"] == "claude-primary" {
			w.WriteHeader(529)
			_, _ = w.Write([]byte(`{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}`))
			return
		}
		if len(req["messages"].([]interface{})) == 1 {
			writeAnthropicToolUse(w, 10, 5, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicText(w, anthropicTestFinalJSON, 10, 5)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{Model: "claude-primary", FallbackModel: "claude-fallback"})
	rep, err := askOOS(t, svc)
	if err != nil {
		t.Fatal(err)
	}
	if rep.ModelUsed != "claude-fallback" {
		t.Fatalf("model_used = %q, want claude-fallback", rep.ModelUsed)
	}
}

// ---- provider switch ----

type geminiCounter struct {
	hits int32
	srv  *httptest.Server
}

func newGeminiCounter(t *testing.T) *geminiCounter {
	t.Helper()
	g := &geminiCounter{}
	g.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		n := atomic.AddInt32(&g.hits, 1)
		w.Header().Set("Content-Type", "application/json")
		if n == 1 {
			_, _ = w.Write([]byte(`{"candidates":[{"content":{"role":"model","parts":[
				{"functionCall":{"id":"c1","name":"oos_zero_sales_candidates","args":{"limit":5}}}]}}],
				"usageMetadata":{"promptTokenCount":321,"candidatesTokenCount":12}}`))
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]interface{}{
			"candidates": []map[string]interface{}{
				{"content": map[string]interface{}{"role": "model", "parts": []map[string]interface{}{{"text": anthropicTestFinalJSON}}}},
			},
		})
	}))
	t.Cleanup(g.srv.Close)
	return g
}

func newBothProvidersService(gem *geminiCounter, anthropicBase, provider string, cfg AnthropicConfig) *Service {
	cfg.APIKey = "sk-ant-test-key"
	cfg.APIBase = anthropicBase
	return New(nil, "gemini-test-key", DefaultChatModel, false).
		WithAPIBase(gem.srv.URL).
		WithChatModels("gemini-3.8-flash", "").
		WithChatProvider(provider).
		WithAnthropic(cfg).
		WithChatStore(newInMemoryChatStore()).
		WithToolRunner(NewBigQueryToolRunner(
			&selectiveFailBQClient{failSQLContains: "never-matches", rows: anthropicTestRows},
			ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"},
		))
}

func TestChatProviderSwitch(t *testing.T) {
	anthropicOK := func(t *testing.T) *anthropicFake {
		return newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
			if n == 1 {
				writeAnthropicToolUse(w, 10, 5, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
				return
			}
			writeAnthropicText(w, anthropicTestFinalJSON, 10, 5)
		})
	}

	t.Run("anthropic selected uses Anthropic only", func(t *testing.T) {
		_ = captureLog(t)
		gem, an := newGeminiCounter(t), anthropicOK(t)
		rep, err := askOOS(t, newBothProvidersService(gem, an.srv.URL, "anthropic", AnthropicConfig{}))
		if err != nil || rep.ModelUsed != DefaultAnthropicModel {
			t.Fatalf("rep=%+v err=%v", rep, err)
		}
		if atomic.LoadInt32(&gem.hits) != 0 || an.count() != 2 {
			t.Fatalf("gemini hits=%d anthropic hits=%d", gem.hits, an.count())
		}
	})

	t.Run("gemini selected never calls Anthropic even with a key", func(t *testing.T) {
		logs := captureLog(t)
		gem, an := newGeminiCounter(t), anthropicOK(t)
		rep, err := askOOS(t, newBothProvidersService(gem, an.srv.URL, "gemini", AnthropicConfig{}))
		if err != nil || rep.ModelUsed != "gemini-3.8-flash" {
			t.Fatalf("rep=%+v err=%v", rep, err)
		}
		if atomic.LoadInt32(&gem.hits) != 2 || an.count() != 0 {
			t.Fatalf("gemini hits=%d anthropic hits=%d", gem.hits, an.count())
		}
		if !strings.Contains(logs.String(), "provider=gemini model=gemini-3.8-flash") ||
			!strings.Contains(logs.String(), "in=321 out=12") {
			t.Fatalf("gemini call log should carry provider and token counts:\n%s", logs.String())
		}
	})

	t.Run("anthropic selected without key falls back to Gemini", func(t *testing.T) {
		logs := captureLog(t)
		gem, an := newGeminiCounter(t), anthropicOK(t)
		svc := newBothProvidersService(gem, an.srv.URL, "anthropic", AnthropicConfig{})
		svc.anthropic.APIKey = ""
		rep, err := askOOS(t, svc)
		if err != nil || rep.ModelUsed != "gemini-3.8-flash" || an.count() != 0 {
			t.Fatalf("rep=%+v err=%v anthropic hits=%d", rep, err, an.count())
		}
		if !strings.Contains(logs.String(), "ANTHROPIC_API_KEY is empty") {
			t.Fatalf("expected a log explaining the fallback:\n%s", logs.String())
		}
	})

	t.Run("no provider usable uses deterministic path", func(t *testing.T) {
		_ = captureLog(t)
		svc := New(nil, "", DefaultChatModel, true).
			WithChatProvider(ProviderAnthropic).
			WithToolRunner(NewBigQueryToolRunner(
				&selectiveFailBQClient{failSQLContains: "never-matches", rows: anthropicTestRows},
				ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))
		if rep, err := askOOS(t, svc); err != nil || rep == nil {
			t.Fatalf("rep=%v err=%v", rep, err)
		}
	})
}

func TestAnthropicMonthlyBudgetRoutesToGeminiWhenExhausted(t *testing.T) {
	logs := captureLog(t)
	now := time.Date(2026, 12, 15, 10, 0, 0, 0, time.UTC)
	an := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
		if n%2 == 1 {
			writeAnthropicToolUse(w, 1_000_000, 0, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicText(w, anthropicTestFinalJSON, 1_000_000, 0)
	})
	gem := newGeminiCounter(t)
	// $5 budget; one Anthropic question costs 2M input tokens = $6 at $3/MTok.
	svc := newBothProvidersService(gem, an.srv.URL, "anthropic", AnthropicConfig{MonthlyBudgetUSD: 5, InputUSDPerMTok: 3, OutputUSDPerMTok: 15}).
		WithClock(func() time.Time { return now })

	first, err := askOOS(t, svc)
	if err != nil || first.ModelUsed != DefaultAnthropicModel {
		t.Fatalf("first question should use Anthropic: rep=%+v err=%v", first, err)
	}
	spent, _ := svc.usageLedger().GetAIUsageMicroUSD(context.Background(), "2026-12")
	if spent != 6_000_000 {
		t.Fatalf("ledger = %d µUSD, want 6000000", spent)
	}

	second, err := askOOS(t, svc)
	if err != nil {
		t.Fatalf("second question: %v", err)
	}
	if second.ModelUsed != "gemini-3.8-flash" {
		t.Fatalf("after the budget is spent the question must be routed to Gemini, got %q", second.ModelUsed)
	}
	if an.count() != 2 {
		t.Fatalf("Anthropic must not be called once the budget is spent; hits=%d", an.count())
	}
	if !strings.Contains(logs.String(), "[oos-chat-ai-budget] anthropic skipped: monthly budget reached spent_usd=6.00 budget_usd=5.00 month=2026-12") {
		t.Fatalf("expected a budget log line:\n%s", logs.String())
	}

	// A new UTC month starts with a fresh ledger.
	svc.WithClock(func() time.Time { return time.Date(2027, 1, 1, 0, 0, 1, 0, time.UTC) })
	atomic.StoreInt32(&gem.hits, 0)
	third, err := askOOS(t, svc)
	if err != nil || third.ModelUsed != DefaultAnthropicModel {
		t.Fatalf("new month should use Anthropic again: rep=%+v err=%v", third, err)
	}
}

func TestAnthropicBudgetFailsClosedWhenLedgerUnreadable(t *testing.T) {
	logs := captureLog(t)
	an := newAnthropicFake(t, func(_ int, _ map[string]interface{}, w http.ResponseWriter) {
		writeAnthropicText(w, anthropicTestFinalJSON, 1, 1)
	})
	svc := newAnthropicTestService(an.srv.URL, AnthropicConfig{})
	svc.WithChatStore(brokenLedgerStore{newInMemoryChatStore()})

	if rep, err := askOOS(t, svc); err != nil || rep == nil {
		t.Fatalf("rep=%v err=%v", rep, err)
	}
	if an.count() != 0 {
		t.Fatalf("Anthropic must not be called when the budget cannot be verified; hits=%d", an.count())
	}
	if !strings.Contains(logs.String(), "cannot read monthly usage ledger") {
		t.Fatalf("expected ledger error log:\n%s", logs.String())
	}
}

type brokenLedgerStore struct{ *inMemoryChatStore }

func (brokenLedgerStore) GetAIUsageMicroUSD(context.Context, string) (int64, error) {
	return 0, errors.New("firestore unavailable")
}

func (brokenLedgerStore) AddAIUsageMicroUSD(context.Context, string, int64) (int64, error) {
	return 0, errors.New("firestore unavailable")
}

func TestAnthropicCostEstimate(t *testing.T) {
	cfg := AnthropicConfig{InputUSDPerMTok: 3, OutputUSDPerMTok: 15, MonthlyBudgetUSD: 180}.withDefaults()
	if got := cfg.costMicroUSD(1_000_000, 100_000); got != 4_500_000 {
		t.Fatalf("cost = %d, want 4500000", got)
	}
	if cfg.budgetMicroUSD() != 180_000_000 {
		t.Fatalf("budget = %d", cfg.budgetMicroUSD())
	}
	d := AnthropicConfig{}.withDefaults()
	if d.Model != "claude-sonnet-5-5" || d.MaxOutputTokens != 1500 || d.MonthlyBudgetUSD != 180 {
		t.Fatalf("defaults wrong: %+v", d)
	}
}
