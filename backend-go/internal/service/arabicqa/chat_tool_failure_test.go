package arabicqa

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"cloud.google.com/go/bigquery"
	"google.golang.org/api/googleapi"
)

func TestBigQueryToolRunnerTagsBigQueryFailuresOnly(t *testing.T) {
	ctx := context.Background()
	cfg := ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}

	scopeErr := &googleapi.Error{Code: http.StatusForbidden, Message: "Request had insufficient authentication scopes."}
	runner := NewBigQueryToolRunner(&fakeBQClient{dryRunErr: scopeErr}, cfg)
	_, err := runner.ExecuteTool(ctx, "tenant-adeco", ToolDataCoverage, nil)
	if !errors.Is(err, ErrBigQueryExecution) {
		t.Fatalf("expected ErrBigQueryExecution for a dry-run 403, got %v", err)
	}
	var gErr *googleapi.Error
	if !errors.As(err, &gErr) || gErr.Code != http.StatusForbidden {
		t.Fatalf("expected the underlying googleapi 403 to stay unwrappable, got %v", err)
	}

	queryErr := errors.New("context deadline exceeded")
	runner = NewBigQueryToolRunner(&fakeBQClient{
		dryRunBytes: 1024,
		rowsByTool: func(string, []bigquery.QueryParameter) ([]map[string]interface{}, BQJobMeta, error) {
			return nil, BQJobMeta{}, queryErr
		},
	}, cfg)
	if _, err := runner.ExecuteTool(ctx, "tenant-adeco", ToolDataCoverage, nil); !errors.Is(err, ErrBigQueryExecution) || !errors.Is(err, queryErr) {
		t.Fatalf("expected ErrBigQueryExecution wrapping the query error, got %v", err)
	}

	runner = NewBigQueryToolRunner(&fakeBQClient{dryRunBytes: 900 << 20}, ChatBQConfig{
		ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics", MaxBytesPerQuery: 512 << 20,
	})
	if _, err := runner.ExecuteTool(ctx, "tenant-adeco", ToolDataCoverage, nil); errors.Is(err, ErrBigQueryExecution) || !errors.Is(err, ErrDryRunBytesCapExceeded) {
		t.Fatalf("byte-cap guardrail must not be tagged as a BigQuery failure, got %v", err)
	}
}

// captureLog redirects the standard logger for the duration of a test.
func captureLog(t *testing.T) *syncBuffer {
	t.Helper()
	buf := &syncBuffer{}
	prevOut, prevFlags := log.Writer(), log.Flags()
	log.SetOutput(io.MultiWriter(buf, prevOut))
	t.Cleanup(func() {
		log.SetOutput(prevOut)
		log.SetFlags(prevFlags)
	})
	return buf
}

type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

// Reproduces the production failure: Gemini picks data_coverage_and_freshness, BigQuery rejects the
// dry-run with 403 insufficient scopes, and Gemini then writes an "insufficient data / no permissions"
// report. The service must surface ErrDataServiceUnavailable instead of that report.
func TestAskReportAllToolCallsFailReturnsDataServiceUnavailable(t *testing.T) {
	logs := captureLog(t)

	var turn int32
	var secondTurnBody string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, _ := io.ReadAll(r.Body)
		w.Header().Set("Content-Type", "application/json")
		switch atomic.AddInt32(&turn, 1) {
		case 1:
			_, _ = w.Write([]byte(`{"candidates":[{"content":{"role":"model","parts":[
				{"functionCall":{"id":"call_cov_1","name":"data_coverage_and_freshness","args":{}}}
			]}}]}`))
		default:
			secondTurnBody = string(raw)
			insufficient := `{"status":"insufficient_data","refusal_reason_ar":"تعذر الوصول إلى بيانات التغطية والحداثة في النظام نظرًا لعدم توفر صلاحيات الوصول الكافية","title_ar":"تقرير حداثة وتغطية البيانات في النظام","summary_ar":"البيانات غير كافية للإجابة"}`
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"candidates": []map[string]interface{}{
					{"content": map[string]interface{}{"role": "model", "parts": []map[string]interface{}{{"text": insufficient}}}},
				},
			})
		}
	}))
	defer srv.Close()

	scopeErr := &googleapi.Error{Code: http.StatusForbidden, Message: "Request had insufficient authentication scopes."}
	bq := &fakeBQClient{dryRunErr: scopeErr}
	memStore := newInMemoryChatStore()
	svc := New(nil, "test-api-key", DefaultChatModel, false).
		WithAPIBase(srv.URL).
		WithChatModels("gemini-3.8-flash", "gemini-3.5-flash").
		WithChatStore(memStore).
		WithToolRunner(NewBigQueryToolRunner(bq, ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))

	rep, quota, err := svc.AskReport(context.Background(), AskReportInput{
		TenantID: "tenant-adeco",
		UserID:   "user-adeco-admin-01",
		Question: "ما هي أحدث بيانات متوفرة في النظام؟",
	})
	if !errors.Is(err, ErrDataServiceUnavailable) {
		t.Fatalf("expected ErrDataServiceUnavailable, got rep=%+v err=%v", rep, err)
	}
	if rep != nil {
		t.Fatalf("expected no report when every tool call failed, got %+v", rep)
	}
	if quota.Used != 1 {
		t.Fatalf("unexpected quota: %+v", quota)
	}
	if got := atomic.LoadInt32(&turn); got != 2 {
		t.Fatalf("expected 2 Gemini calls (tool call + final), got %d", got)
	}
	if len(bq.queriesRun) != 0 {
		t.Fatalf("query must not run after a failed dry-run, ran %d", len(bq.queriesRun))
	}

	if strings.Contains(secondTurnBody, "insufficient authentication scopes") {
		t.Fatalf("raw BigQuery error leaked to Gemini: %s", secondTurnBody)
	}
	if !strings.Contains(secondTurnBody, "tool_execution_failed") {
		t.Fatalf("expected a generic tool_execution_failed response to Gemini, got: %s", secondTurnBody)
	}

	out := logs.String()
	if !strings.Contains(out, "[oos-chat-tool-error] tenant_id=tenant-adeco tool=data_coverage_and_freshness path=gemini bigquery=true") ||
		!strings.Contains(out, "insufficient authentication scopes") {
		t.Fatalf("expected a [oos-chat-tool-error] line with the BigQuery error, got logs:\n%s", out)
	}
	if !strings.Contains(out, "[oos-chat-question] tenant_id=tenant-adeco user_id=user-adeco-admin-01") ||
		!strings.Contains(out, "status="+questionStatusDataUnavailable) {
		t.Fatalf("expected [oos-chat-question] status=%s, got logs:\n%s", questionStatusDataUnavailable, out)
	}
	if len(memStore.logs) != 1 || memStore.logs[0].Status != questionStatusDataUnavailable {
		t.Fatalf("expected one stored question log with status %s, got %+v", questionStatusDataUnavailable, memStore.logs)
	}
}

// One failed and one successful tool call in the same question still produce a report.
func TestAskReportPartialToolFailureStillBuildsReport(t *testing.T) {
	_ = captureLog(t)

	var turn int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch atomic.AddInt32(&turn, 1) {
		case 1:
			_, _ = w.Write([]byte(`{"candidates":[{"content":{"role":"model","parts":[
				{"functionCall":{"id":"call_cov_1","name":"data_coverage_and_freshness","args":{}}},
				{"functionCall":{"id":"call_oos_1","name":"oos_zero_sales_candidates","args":{"limit":5}}}
			]}}]}`))
		default:
			okJSON := `{"status":"ok","title_ar":"تقرير النواقص","summary_ar":"تم رصد {{fact:f1}} صنف متأثر."}`
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"candidates": []map[string]interface{}{
					{"content": map[string]interface{}{"role": "model", "parts": []map[string]interface{}{{"text": okJSON}}}},
				},
			})
		}
	}))
	defer srv.Close()

	bq := &selectiveFailBQClient{
		failSQLContains: "dataset_source",
		rows: []map[string]interface{}{
			{"retailer_chain": "carrefour", "store_name": "سيتي سنتر", "sku_name": "جبنة شيدر", "barcode": "6220001",
				"baseline_avg_units": 15.0, "recent_units": 0.0, "zero_sales_days": 5.0, "estimated_lost_revenue": 9750.25},
		},
	}
	svc := New(nil, "test-api-key", DefaultChatModel, false).
		WithAPIBase(srv.URL).
		WithChatModels("gemini-3.8-flash", "gemini-3.5-flash").
		WithToolRunner(NewBigQueryToolRunner(bq, ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}))

	rep, _, err := svc.AskReport(context.Background(), AskReportInput{
		TenantID: "tenant-adeco",
		UserID:   "user_1",
		Question: "ما هي النواقص؟",
	})
	if err != nil {
		t.Fatalf("partial tool failure must still build a report, got err=%v", err)
	}
	if rep.Status != ReportStatusOK || len(rep.Sources) != 1 || rep.Sources[0].ToolName != ToolOOSZeroSalesCandidates {
		t.Fatalf("unexpected report: status=%s sources=%+v", rep.Status, rep.Sources)
	}
}

// Without Gemini (deterministic path) a BigQuery failure is also a service error, not an empty report.
func TestAskReportDeterministicToolFailureReturnsDataServiceUnavailable(t *testing.T) {
	logs := captureLog(t)

	bq := &fakeBQClient{dryRunErr: &googleapi.Error{Code: http.StatusForbidden, Message: "Access Denied"}}
	svc := New(nil, "", DefaultChatModel, true).
		WithToolRunner(NewBigQueryToolRunner(bq, ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"})).
		WithClock(func() time.Time { return time.Date(2026, 12, 2, 8, 29, 0, 0, time.UTC) })

	rep, _, err := svc.AskReport(context.Background(), AskReportInput{
		TenantID: "tenant-adeco",
		UserID:   "user_1",
		Question: "ما هي تغطية وحداثة البيانات؟",
	})
	if !errors.Is(err, ErrDataServiceUnavailable) || rep != nil {
		t.Fatalf("expected ErrDataServiceUnavailable and no report, got rep=%+v err=%v", rep, err)
	}
	if !strings.Contains(logs.String(), "[oos-chat-tool-error] tenant_id=tenant-adeco tool=data_coverage_and_freshness path=deterministic bigquery=true") {
		t.Fatalf("expected deterministic [oos-chat-tool-error] line, got logs:\n%s", logs.String())
	}
}

type selectiveFailBQClient struct {
	failSQLContains string
	rows            []map[string]interface{}
}

func (c *selectiveFailBQClient) DryRun(_ context.Context, sql string, _ []bigquery.QueryParameter) (int64, error) {
	if strings.Contains(sql, c.failSQLContains) {
		return 0, &googleapi.Error{Code: http.StatusForbidden, Message: "Request had insufficient authentication scopes."}
	}
	return 1024, nil
}

func (c *selectiveFailBQClient) Query(_ context.Context, _ string, _ []bigquery.QueryParameter, _ int64) ([]map[string]interface{}, BQJobMeta, error) {
	return c.rows, BQJobMeta{BytesProcessed: 1024, DurationMs: 5}, nil
}

func (c *selectiveFailBQClient) Close() error { return nil }
