package arabicqa

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
)

const truncatedReportJSON = `{"status":"ok","title_ar":"تقرير النواقص","summary_ar":"تم رصد {{fact:f1}} صنف متأثر.",` +
	`"findings":[{"severity":"info","title_ar":"ملاحظة أولى","body_ar":"العدد {{fact:f1}}"},` +
	`{"severity":"warning","title_ar":"ملاحظة نصف مكتوب`

func writeAnthropicTruncated(w http.ResponseWriter, text string, in int) {
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"id": "msg_t", "type": "message", "role": "assistant", "stop_reason": "max_tokens",
		"content": []map[string]interface{}{{"type": "text", "text": text}},
		"usage":   map[string]interface{}{"input_tokens": in, "output_tokens": 1500},
	})
}

func TestSalvageTruncatedJSONObject(t *testing.T) {
	cases := []struct {
		name, in, want string
		ok             bool
	}{
		{"cut inside the second array element", `{"a":"x","l":[{"k":1},{"k":2`, `{"a":"x","l":[{"k":1}]}`, true},
		{"cut inside a string value", `{"a":{"b":1},"c":"hal`, `{"a":{"b":1}}`, true},
		{"braces inside strings are ignored", `{"a":"}]","l":[{"k":"\"}"},{"k":`, `{"a":"}]","l":[{"k":"\"}"}]}`, true},
		{"markdown prose before the object", "هنا التقرير: {\"a\":[1,2],\"b\":[3", `{"a":[1,2]}`, true},
		{"complete object is returned untouched", `{"a":1}`, `{"a":1}`, true},
		{"nothing complete to keep", `{"a":"hal`, "", false},
		{"no object at all", `plain text`, "", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, ok := salvageTruncatedJSONObject(tc.in)
			if ok != tc.ok || got != tc.want {
				t.Fatalf("got (%q, %v), want (%q, %v)", got, ok, tc.want, tc.ok)
			}
			if ok && !json.Valid([]byte(got)) {
				t.Fatalf("salvaged JSON is invalid: %q", got)
			}
		})
	}
}

func TestParseBlueprintOnlySalvagesMaxTokens(t *testing.T) {
	if _, _, err := parseModelBlueprintMaybeTruncated(truncatedReportJSON, "end_turn"); err == nil {
		t.Fatal("a truncated reply with a normal stop reason must stay an error")
	}
	bp, salvaged, err := parseModelBlueprintMaybeTruncated(truncatedReportJSON, "max_tokens")
	if err != nil || !salvaged {
		t.Fatalf("salvaged=%v err=%v", salvaged, err)
	}
	if bp.Status != "ok" || len(bp.Findings) != 1 {
		t.Fatalf("unexpected blueprint: %+v", bp)
	}
}

func TestAnthropicMaxTokensFinalReportIsSalvaged(t *testing.T) {
	logs := captureLog(t)
	fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
		if n == 1 {
			writeAnthropicToolUse(w, 1200, 80, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
			return
		}
		writeAnthropicTruncated(w, truncatedReportJSON, 23038)
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil {
		t.Fatalf("AskReport: %v", err)
	}
	if rep.Status != ReportStatusOK || rep.MappingSource != sourceAI || rep.ModelUsed != DefaultAnthropicModel {
		t.Fatalf("expected the salvaged AI report, got status=%s mapping=%s model=%s title=%q", rep.Status, rep.MappingSource, rep.ModelUsed, rep.TitleAR)
	}
	if rep.TitleAR != "تقرير النواقص" || len(rep.Findings) != 1 {
		t.Fatalf("partial content was discarded: title=%q findings=%d", rep.TitleAR, len(rep.Findings))
	}
	if fake.count() != 2 {
		t.Fatalf("salvage must not spend a repair call; anthropic calls=%d", fake.count())
	}
	if got := fake.requests[0]["max_tokens"]; got != float64(DefaultAnthropicMaxOutputTokens) {
		t.Fatalf("tool-planning call max_tokens = %v, want %d", got, DefaultAnthropicMaxOutputTokens)
	}
	if got := fake.requests[1]["max_tokens"]; got != float64(DefaultAnthropicFinalMaxOutputTokens) {
		t.Fatalf("final synthesis call max_tokens = %v, want %d", got, DefaultAnthropicFinalMaxOutputTokens)
	}
	if !strings.Contains(logs.String(), "[oos-chat-salvage]") || strings.Contains(logs.String(), "[oos-chat-ai-fallback]") {
		t.Fatalf("expected a salvage log and no fallback:\n%s", logs.String())
	}
}

func TestAnthropicUnsalvageableTruncationUsesRepairTurnWithFinalCap(t *testing.T) {
	_ = captureLog(t)
	fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
		switch n {
		case 1:
			writeAnthropicToolUse(w, 1200, 80, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
		case 2:
			writeAnthropicTruncated(w, `{"status":"ok","title_ar":"تقرير","summary_ar":"نص طوي`, 11915)
		default:
			writeAnthropicText(w, anthropicTestFinalJSON, 3000, 150)
		}
	})
	svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil || rep.MappingSource != sourceAI || rep.Status != ReportStatusOK {
		t.Fatalf("rep=%+v err=%v", rep, err)
	}
	if fake.count() != 3 {
		t.Fatalf("anthropic calls = %d, want 3 (plan, truncated, repair)", fake.count())
	}
	if got := fake.requests[2]["max_tokens"]; got != float64(DefaultAnthropicFinalMaxOutputTokens) {
		t.Fatalf("repair turn max_tokens = %v", got)
	}
}

func TestAnthropicFailureRetriesOnGeminiBeforeDeterministicFallback(t *testing.T) {
	logs := captureLog(t)
	an := newAnthropicFake(t, func(_ int, _ map[string]interface{}, w http.ResponseWriter) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}`))
	})
	gem := newGeminiCounter(t)
	svc := newBothProvidersService(gem, an.srv.URL, "anthropic", AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil {
		t.Fatalf("AskReport: %v", err)
	}
	if rep.MappingSource != sourceAI || rep.ModelUsed != "gemini-3.8-flash" || rep.TitleAR != "تقرير النواقص" {
		t.Fatalf("expected the Gemini answer, got mapping=%s model=%s title=%q", rep.MappingSource, rep.ModelUsed, rep.TitleAR)
	}
	if an.count() != 1 || atomic.LoadInt32(&gem.hits) != 2 {
		t.Fatalf("anthropic hits=%d gemini hits=%d", an.count(), gem.hits)
	}
	if !strings.Contains(logs.String(), "[oos-chat-ai-retry]") || strings.Contains(logs.String(), "[oos-chat-ai-fallback]") {
		t.Fatalf("expected a retry log and no deterministic fallback:\n%s", logs.String())
	}
}

func TestAnthropicAndGeminiBothFailingFallsBackToDeterministicReport(t *testing.T) {
	logs := captureLog(t)
	an := newAnthropicFake(t, func(_ int, _ map[string]interface{}, w http.ResponseWriter) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}`))
	})
	gem := newGeminiCounter(t)
	gem.srv.Config.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusBadRequest) })
	svc := newBothProvidersService(gem, an.srv.URL, "anthropic", AnthropicConfig{})

	rep, err := askOOS(t, svc)
	if err != nil || rep == nil {
		t.Fatalf("rep=%v err=%v", rep, err)
	}
	if rep.MappingSource == sourceAI {
		t.Fatalf("expected the deterministic report, got mapping=%s", rep.MappingSource)
	}
	if !strings.Contains(logs.String(), "[oos-chat-ai-retry-failed]") || !strings.Contains(logs.String(), "[oos-chat-ai-fallback]") {
		t.Fatalf("expected retry-failed and fallback logs:\n%s", logs.String())
	}
}

func TestToolResultSentToModelIsTruncatedButFullyRegistered(t *testing.T) {
	rows := make([]map[string]interface{}, 0, 60)
	for i := 0; i < 60; i++ {
		rows = append(rows, map[string]interface{}{
			"retailer_chain": "carrefour", "store_name": fmt.Sprintf("فرع %d", i), "sku_name": fmt.Sprintf("صنف %d", i),
			"barcode": fmt.Sprintf("62200%02d", i), "baseline_avg_units": 15.0, "recent_units": 0.0,
			"zero_sales_days": 5.0, "estimated_lost_revenue": 100.0,
		})
	}
	exec := &ToolExecutionResult{
		ToolName: ToolOOSZeroSalesCandidates,
		Columns: []ColumnSpec{
			{Key: "sku_name", LabelAR: "الصنف", Kind: ColString},
			{Key: "estimated_lost_revenue", LabelAR: "الفاقد", Kind: ColCurrencyEGP},
		},
		EntityKey: "sku_name",
		Rows:      rows,
	}

	t.Run("default cap", func(t *testing.T) {
		fs := NewFactStore()
		payload := fs.RegisterToolExecution(exec)
		shown, _ := payload["rows"].([]map[string]interface{})
		if len(shown) != MaxPromptRowsPerTool {
			t.Fatalf("rows sent to the model = %d, want %d", len(shown), MaxPromptRowsPerTool)
		}
		if payload["row_count"] != 60 || payload["rows_shown"] != MaxPromptRowsPerTool || payload["rows_truncated_note"] == nil {
			t.Fatalf("truncation metadata missing: %v", payload)
		}
		if got := len(fs.results["res_1"].Exec.Rows); got != 60 {
			t.Fatalf("server-side result must keep all rows, has %d", got)
		}
		var sumFact RegisteredFact
		for _, f := range fs.facts {
			if f.Metric == "sum_estimated_lost_revenue" {
				sumFact = f
			}
		}
		if sumFact.Value != 6000 {
			t.Fatalf("summary fact must aggregate all 60 rows, got %v", sumFact.Value)
		}
	})

	t.Run("small results are untouched", func(t *testing.T) {
		small := *exec
		small.Rows = rows[:5]
		payload := NewFactStore().RegisterToolExecution(&small)
		if _, ok := payload["rows_truncated_note"]; ok {
			t.Fatalf("no truncation note expected for 5 rows: %v", payload)
		}
	})

	t.Run("end to end request body", func(t *testing.T) {
		_ = captureLog(t)
		fake := newAnthropicFake(t, func(n int, _ map[string]interface{}, w http.ResponseWriter) {
			if n == 1 {
				writeAnthropicToolUse(w, 100, 10, [2]string{"toolu_01", ToolOOSZeroSalesCandidates})
				return
			}
			writeAnthropicText(w, anthropicTestFinalJSON, 100, 10)
		})
		svc := newAnthropicTestService(fake.srv.URL, AnthropicConfig{}).
			WithToolRunner(NewBigQueryToolRunner(
				&selectiveFailBQClient{failSQLContains: "never-matches", rows: rows},
				ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))
		if _, err := askOOS(t, svc); err != nil {
			t.Fatal(err)
		}
		raw, _ := json.Marshal(fake.requests[1]["messages"])
		if got := strings.Count(string(raw), `entity_label`); got > MaxPromptRowsPerTool {
			t.Fatalf("second request carries %d rows, want at most %d", got, MaxPromptRowsPerTool)
		}
		if !strings.Contains(string(raw), "rows_truncated_note") {
			t.Fatalf("tool_result lacks the truncation note")
		}
	})
}
