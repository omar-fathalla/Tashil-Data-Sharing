package arabicqa

import (
	"context"
	"errors"
	"fmt"
	"time"
)

const (
	// DefaultChatModel is the owner-approved default model for the OOS / BigQuery data chat.
	// Note against Google Gemini API public docs (ai.google.dev/gemini-api/docs/models):
	// public catalog lists gemini-3.5-flash (Stable), gemini-3.1-flash-lite (Stable), and
	// gemini-3-flash-preview (Preview); gemini-3.8-flash is not listed in the public catalog,
	// so CHAT_GEMINI_MODEL (and optional CHAT_GEMINI_FALLBACK_MODEL) stay env-configurable.
	DefaultChatModel = "gemini-3.8-flash"

	// DefaultChatReadOnlyServiceAccount is the provisioned keyless read-only GCP service account
	// (dataset READER on tashil_analytics in europe-west1 + roles/bigquery.jobUser + secretAccessor on GEMINI_API_KEY).
	DefaultChatReadOnlyServiceAccount = "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com"

	// DefaultChatBQLocation is the BigQuery region of dataset tashil_analytics.
	DefaultChatBQLocation = "europe-west1"

	// DefaultDailyQuestionCap is the default per-user daily question cap (UTC day).
	DefaultDailyQuestionCap = 50
)

// ReportStatus describes whether a report is fully grounded, lacks warehouse data, or was refused.
type ReportStatus string

const (
	ReportStatusOK               ReportStatus = "ok"
	ReportStatusInsufficientData ReportStatus = "insufficient_data"
	ReportStatusRefused          ReportStatus = "refused"
)

// SaveMode controls whether a saved report freezes a point-in-time snapshot or re-runs on demand.
type SaveMode string

const (
	SaveModeSnapshot SaveMode = "snapshot"
	SaveModeRerun    SaveMode = "rerun"
)

// Report is the structured Arabic JSON report returned by POST /api/v1/analytics/oos-chat/ask.
// Every numeric value (KPI chips, table cells, chart series, and numbers inside prose) is injected
// server-side from parameterized BigQuery query results formatted with Western digits (0-9).
type Report struct {
	ReportID        string                 `json:"report_id" firestore:"report_id"`
	TenantID        string                 `json:"tenant_id" firestore:"tenant_id"`
	Question        string                 `json:"question" firestore:"question"`
	Status          ReportStatus           `json:"status" firestore:"status"`
	RefusalReasonAR string                 `json:"refusal_reason_ar,omitempty" firestore:"refusal_reason_ar,omitempty"`
	TitleAR         string                 `json:"title_ar" firestore:"title_ar"`
	SummaryAR       string                 `json:"summary_ar" firestore:"summary_ar"`
	KPIChips        []ReportKPIChip        `json:"kpi_chips" firestore:"kpi_chips"`
	Tables          []ReportTable          `json:"tables" firestore:"tables"`
	Charts          []ReportChart          `json:"charts" firestore:"charts"`
	Findings        []ReportFinding        `json:"findings" firestore:"findings"`
	Recommendations []ReportRecommendation `json:"recommendations" firestore:"recommendations"`
	Sources         []ReportSource         `json:"sources" firestore:"sources"`
	ModelUsed       string                 `json:"model_used" firestore:"model_used"`
	MappingSource   string                 `json:"mapping_source" firestore:"mapping_source"` // ai | deterministic
	GeneratedAt     time.Time              `json:"generated_at" firestore:"generated_at"`
	ReadOnly        bool                   `json:"read_only" firestore:"read_only"`
	Quota           *QuotaStatus           `json:"quota,omitempty" firestore:"-"`
}

// ReportKPIChip is one top-strip KPI card with server-injected value and Western-digit display.
type ReportKPIChip struct {
	ID             string   `json:"id" firestore:"id"`
	LabelAR        string   `json:"label_ar" firestore:"label_ar"`
	Value          float64  `json:"value" firestore:"value"`
	FormattedValue string   `json:"formatted_value" firestore:"formatted_value"`
	Unit           string   `json:"unit" firestore:"unit"`
	DeltaValue     *float64 `json:"delta_value,omitempty" firestore:"delta_value,omitempty"`
	DeltaFormatted string   `json:"delta_formatted,omitempty" firestore:"delta_formatted,omitempty"`
	Tone           string   `json:"tone" firestore:"tone"` // neutral | positive | warning | critical
	SourceTool     string   `json:"source_tool" firestore:"source_tool"`
}

// ReportTableColumn defines one ordered column in a ReportTable.
type ReportTableColumn struct {
	Key     string `json:"key" firestore:"key"`
	LabelAR string `json:"label_ar" firestore:"label_ar"`
	Type    string `json:"type" firestore:"type"`   // string | currency | percent | integer | number
	Align   string `json:"align" firestore:"align"` // right | left
}

// ReportCell holds both the typed value (string or float64) and server-formatted Western-digit string.
type ReportCell struct {
	Raw     interface{} `json:"raw" firestore:"raw"`
	Display string      `json:"display" firestore:"display"`
}

// ReportTable is a structured table populated directly from a vetted BigQuery tool result.
type ReportTable struct {
	ID         string              `json:"id" firestore:"id"`
	TitleAR    string              `json:"title_ar" firestore:"title_ar"`
	Columns    []ReportTableColumn `json:"columns" firestore:"columns"`
	Rows       [][]ReportCell      `json:"rows" firestore:"rows"`
	RowCount   int                 `json:"row_count" firestore:"row_count"`
	Truncated  bool                `json:"truncated" firestore:"truncated"`
	SourceTool string              `json:"source_tool" firestore:"source_tool"`
}

// ReportChartSeries is one numeric series on a chart, populated exclusively from BigQuery rows.
type ReportChartSeries struct {
	NameAR          string    `json:"name_ar" firestore:"name_ar"`
	Field           string    `json:"field" firestore:"field"`
	Values          []float64 `json:"values" firestore:"values"`
	FormattedValues []string  `json:"formatted_values" firestore:"formatted_values"`
}

// ReportChart is a declarative chart specification for Flutter rendering.
type ReportChart struct {
	ID         string              `json:"id" firestore:"id"`
	Type       string              `json:"type" firestore:"type"` // bar | horizontal_bar | line | stacked_bar | pie
	TitleAR    string              `json:"title_ar" firestore:"title_ar"`
	SubtitleAR string              `json:"subtitle_ar,omitempty" firestore:"subtitle_ar,omitempty"`
	XLabelAR   string              `json:"x_label_ar,omitempty" firestore:"x_label_ar,omitempty"`
	YLabelAR   string              `json:"y_label_ar,omitempty" firestore:"y_label_ar,omitempty"`
	Unit       string              `json:"unit" firestore:"unit"`
	Categories []string            `json:"categories" firestore:"categories"`
	Series     []ReportChartSeries `json:"series" firestore:"series"`
	SourceTool string              `json:"source_tool" firestore:"source_tool"`
}

// FactCitation links a finding or recommendation back to an exact server-verified BigQuery fact.
type FactCitation struct {
	FactID         string  `json:"fact_id" firestore:"fact_id"`
	Metric         string  `json:"metric" firestore:"metric"`
	Entity         string  `json:"entity,omitempty" firestore:"entity,omitempty"`
	Value          float64 `json:"value" firestore:"value"`
	FormattedValue string  `json:"formatted_value" firestore:"formatted_value"`
	SourceTool     string  `json:"source_tool" firestore:"source_tool"`
}

// ReportFinding is one analytical observation whose numbers are server-injected via {{fact:...}}.
type ReportFinding struct {
	Severity  string         `json:"severity" firestore:"severity"` // critical | warning | info | positive
	TitleAR   string         `json:"title_ar" firestore:"title_ar"`
	BodyAR    string         `json:"body_ar" firestore:"body_ar"`
	Citations []FactCitation `json:"citations,omitempty" firestore:"citations,omitempty"`
}

// ReportRecommendation is one actionable operational recommendation grounded in query results.
type ReportRecommendation struct {
	Priority  string         `json:"priority" firestore:"priority"` // high | medium | low
	TitleAR   string         `json:"title_ar" firestore:"title_ar"`
	ActionAR  string         `json:"action_ar" firestore:"action_ar"`
	Citations []FactCitation `json:"citations,omitempty" firestore:"citations,omitempty"`
}

// DataFreshness reports the warehouse recency and covered date/month range of a tool query.
type DataFreshness struct {
	LastIngestedAt string `json:"last_ingested_at,omitempty" firestore:"last_ingested_at,omitempty"`
	MinPeriod      string `json:"min_period,omitempty" firestore:"min_period,omitempty"`
	MaxPeriod      string `json:"max_period,omitempty" firestore:"max_period,omitempty"`
	QueriedAt      string `json:"queried_at" firestore:"queried_at"`
}

// ReportSource records one vetted tool execution that contributed to the report.
type ReportSource struct {
	ToolName       string                 `json:"tool_name" firestore:"tool_name"`
	TitleAR        string                 `json:"title_ar" firestore:"title_ar"`
	Tables         []string               `json:"tables" firestore:"tables"`
	Params         map[string]interface{} `json:"params" firestore:"params"`
	RowCount       int                    `json:"row_count" firestore:"row_count"`
	BytesProcessed int64                  `json:"bytes_processed" firestore:"bytes_processed"`
	CacheHit       bool                   `json:"cache_hit" firestore:"cache_hit"`
	DurationMs     int64                  `json:"duration_ms" firestore:"duration_ms"`
	Freshness      DataFreshness          `json:"freshness" firestore:"freshness"`
	NotesAR        []string               `json:"notes_ar,omitempty" firestore:"notes_ar,omitempty"`
}

// QuotaStatus describes the caller's daily per-user question cap state.
type QuotaStatus struct {
	Limit     int    `json:"limit"`
	Used      int    `json:"used"`
	Remaining int    `json:"remaining"`
	DayUTC    string `json:"day_utc"`
	ResetAt   string `json:"reset_at"`
}

// QuotaExceededError is returned when a user reaches their daily question cap (HTTP 429).
type QuotaExceededError struct {
	Quota QuotaStatus
}

func (e *QuotaExceededError) Error() string {
	return fmt.Sprintf("تم الوصول للحد اليومي للأسئلة (%d سؤال يوميًا). يُعاد التفعيل الساعة 00:00 بتوقيت UTC.", e.Quota.Limit)
}

// SavedReport is a private per-user report stored in Firestore.
type SavedReport struct {
	ID        string     `json:"id" firestore:"id"`
	TenantID  string     `json:"tenant_id" firestore:"tenant_id"`
	UserID    string     `json:"user_id" firestore:"user_id"`
	TitleAR   string     `json:"title_ar" firestore:"title_ar"`
	Question  string     `json:"question" firestore:"question"`
	Mode      SaveMode   `json:"mode" firestore:"mode"` // snapshot | rerun
	Pinned    bool       `json:"pinned" firestore:"pinned"`
	PinnedAt  *time.Time `json:"pinned_at,omitempty" firestore:"pinned_at,omitempty"`
	Snapshot  *Report    `json:"snapshot,omitempty" firestore:"snapshot,omitempty"`
	CreatedAt time.Time  `json:"created_at" firestore:"created_at"`
	UpdatedAt time.Time  `json:"updated_at" firestore:"updated_at"`
	LastRunAt time.Time  `json:"last_run_at" firestore:"last_run_at"`
}

// SavedReportPatch carries partial updates for rename, pin/unpin, mode toggle, or snapshot refresh.
type SavedReportPatch struct {
	TitleAR   *string
	Pinned    *bool
	Mode      *SaveMode
	Snapshot  *Report
	LastRunAt *time.Time
}

// QuestionLogEntry is the PII-free audit record for a chat question (no email, name, or IP).
type QuestionLogEntry struct {
	ID               string   `json:"id" firestore:"id"`
	TenantID         string   `json:"tenant_id" firestore:"tenant_id"`
	UserID           string   `json:"user_id" firestore:"user_id"`
	ReportID         string   `json:"report_id" firestore:"report_id"`
	QuestionRedacted string   `json:"question_redacted" firestore:"question_redacted"`
	Status           string   `json:"status" firestore:"status"`
	ToolsUsed        []string `json:"tools_used" firestore:"tools_used"`
	ModelUsed        string   `json:"model_used" firestore:"model_used"`
	Provider         string   `json:"provider,omitempty" firestore:"provider"`
	AICalls          int      `json:"ai_calls,omitempty" firestore:"ai_calls"`
	InputTokens      int64    `json:"input_tokens,omitempty" firestore:"input_tokens"`
	OutputTokens     int64    `json:"output_tokens,omitempty" firestore:"output_tokens"`
	CostMicroUSD     int64    `json:"cost_micro_usd,omitempty" firestore:"cost_micro_usd"`
	// Outcome is how the question was served: ok (primary provider answered), fallback (Gemini after an
	// Anthropic failure or spent budget, or the deterministic report), or error (no report could be built).
	Outcome        string    `json:"outcome,omitempty" firestore:"outcome"`
	BytesProcessed int64     `json:"bytes_processed" firestore:"bytes_processed"`
	DurationMs     int64     `json:"duration_ms" firestore:"duration_ms"`
	CreatedAt      time.Time `json:"created_at" firestore:"created_at"`
}

var (
	// ErrSavedReportNotFound indicates a saved report does not exist or belongs to another user/tenant.
	ErrSavedReportNotFound = errors.New("التقرير المحفوظ غير موجود")
	// ErrSavedReportTooLarge guards Firestore's 1 MiB document size limit.
	ErrSavedReportTooLarge = errors.New("حجم التقرير يتجاوز الحد المسموح للحفظ")
	// ErrDataServiceUnavailable means every BigQuery tool call for a question failed, so no report can be
	// built. It must not be presented as "insufficient data". The text deliberately avoids
	// "غير متاحة حاليًا", which the web client treats as "chat switched off".
	ErrDataServiceUnavailable = errors.New("تعذّر الوصول إلى مستودع البيانات مؤقتًا، لذلك لم يُنشأ تقرير. يرجى المحاولة مرة أخرى بعد قليل.")
)

// ChatStore persists per-user daily caps, PII-free question logs, and private saved reports.
type ChatStore interface {
	CheckAndIncrementDailyCap(ctx context.Context, tenantID, userID string, dailyLimit int, now time.Time) (QuotaStatus, error)
	GetDailyQuota(ctx context.Context, tenantID, userID string, dailyLimit int, now time.Time) (QuotaStatus, error)
	RecordQuestionLog(ctx context.Context, entry QuestionLogEntry) error
	CreateSavedReport(ctx context.Context, rep SavedReport) (*SavedReport, error)
	ListSavedReports(ctx context.Context, tenantID, userID string) ([]SavedReport, error)
	GetSavedReport(ctx context.Context, tenantID, userID, reportID string) (*SavedReport, error)
	UpdateSavedReport(ctx context.Context, tenantID, userID, reportID string, patch SavedReportPatch) (*SavedReport, error)
	DeleteSavedReport(ctx context.Context, tenantID, userID, reportID string) error
}

// ToolParamDoc describes one parameter of an allowlisted BigQuery query tool for GET /oos-chat/tools.
type ToolParamDoc struct {
	Name        string   `json:"name"`
	Type        string   `json:"type"`
	Required    bool     `json:"required"`
	Enum        []string `json:"enum,omitempty"`
	Description string   `json:"description"`
}

// ToolCatalogItem exposes one allowlisted BigQuery tool in the endpoint contract.
type ToolCatalogItem struct {
	Name          string         `json:"name"`
	TitleAR       string         `json:"title_ar"`
	DescriptionAR string         `json:"description_ar"`
	Tables        []string       `json:"tables"`
	Parameters    []ToolParamDoc `json:"parameters"`
	ExamplesAR    []string       `json:"examples_ar"`
	MaxRows       int            `json:"max_rows"`
}
