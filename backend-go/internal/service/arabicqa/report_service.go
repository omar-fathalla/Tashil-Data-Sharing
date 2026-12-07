package arabicqa

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

const (
	maxQuestionRunes = 1000
	// questionStatusDataUnavailable is the [oos-chat-question] status when no tool query succeeded.
	questionStatusDataUnavailable = "data_unavailable"
)

// AskReportInput carries the verified caller scope and Arabic question.
type AskReportInput struct {
	TenantID string
	UserID   string
	Question string
}

// CreateSavedReportInput creates a private saved report for (TenantID, UserID).
type CreateSavedReportInput struct {
	TitleAR  string   `json:"title_ar"`
	Question string   `json:"question"`
	Mode     SaveMode `json:"mode"`
	Pinned   bool     `json:"pinned"`
	Report   *Report  `json:"report,omitempty"`
}

// effectiveChatModel is the model ID reported for questions that are not (yet) bound to a provider.
func (s *Service) effectiveChatModel() string {
	if s.wantsAnthropic() {
		return s.anthropic.Model
	}
	return s.geminiChatModel()
}

func (s *Service) effectiveDailyCap() int {
	if s.dailyCap > 0 {
		return s.dailyCap
	}
	return DefaultDailyQuestionCap
}

func (s *Service) nowUTC() time.Time {
	if s != nil && s.nowFn != nil {
		return s.nowFn().UTC()
	}
	return time.Now().UTC()
}

// QuotaWindowUTC computes the UTC day key ("YYYY-MM-DD") and RFC3339 reset timestamp for midnight UTC.
func QuotaWindowUTC(now time.Time) (dayUTC string, resetAt string) {
	u := now.UTC()
	dayStart := time.Date(u.Year(), u.Month(), u.Day(), 0, 0, 0, 0, time.UTC)
	return u.Format("2006-01-02"), dayStart.Add(24 * time.Hour).Format(time.RFC3339)
}

func canonicalChatTenant(tenantID string) (string, error) {
	t := strings.TrimSpace(tenantID)
	if t == "" || strings.EqualFold(t, "all") || t == "*" || strings.EqualFold(t, "system") ||
		strings.EqualFold(t, "tenant-all") || strings.EqualFold(t, "tenant-system") {
		return "", fmt.Errorf("tenant_id صالح مطلوب")
	}
	return bqsink.NormalizeTenant(t), nil
}

var defaultMemStores sync.Map // *Service -> *inMemoryChatStore

func (s *Service) store() ChatStore {
	if s.chatStore != nil {
		return s.chatStore
	}
	if existing, ok := defaultMemStores.Load(s); ok {
		return existing.(*inMemoryChatStore)
	}
	created := newInMemoryChatStore()
	actual, _ := defaultMemStores.LoadOrStore(s, created)
	return actual.(*inMemoryChatStore)
}

// GetQuota returns the caller's current daily question quota status without incrementing it.
func (s *Service) GetQuota(ctx context.Context, tenantID, userID string) (QuotaStatus, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return QuotaStatus{}, err
	}
	userID = strings.TrimSpace(userID)
	if userID == "" {
		return QuotaStatus{}, fmt.Errorf("user_id مطلوب")
	}
	return s.store().GetDailyQuota(ctx, normTenant, userID, s.effectiveDailyCap(), s.nowUTC())
}

// ToolCatalog returns metadata for all 11 vetted BigQuery query tools.
func (s *Service) ToolCatalog() []ToolCatalogItem {
	return ToolCatalog()
}

// AskReport executes the OOS data-chat pipeline:
//  1. Validates tenant/user scope & enforces per-user daily question cap.
//  2. Refuses write/DDL/free-SQL intents immediately.
//  3. Runs model function calling (Anthropic Claude or Gemini, per OOS_CHAT_PROVIDER) over the 11 vetted parameterized BigQuery tools (or deterministic mock).
//  4. Injects all numbers server-side in Western digits and attaches provenance sources.
//  5. Emits PII-free question telemetry (user_id + redacted question only).
func (s *Service) AskReport(ctx context.Context, in AskReportInput) (*Report, QuotaStatus, error) {
	started := time.Now()
	tally := &aiUsageTally{}
	normTenant, err := canonicalChatTenant(in.TenantID)
	if err != nil {
		return nil, QuotaStatus{}, err
	}
	userID := strings.TrimSpace(in.UserID)
	question := strings.TrimSpace(in.Question)

	if userID == "" {
		return nil, QuotaStatus{}, fmt.Errorf("user_id مطلوب")
	}
	if question == "" {
		return nil, QuotaStatus{}, fmt.Errorf("السؤال مطلوب")
	}
	if runes := []rune(question); len(runes) > maxQuestionRunes {
		question = string(runes[:maxQuestionRunes])
	}
	if s == nil || s.toolRunner == nil {
		return nil, QuotaStatus{}, fmt.Errorf("خدمة محادثة البيانات غير متاحة حاليًا")
	}

	now := s.nowUTC()
	reportID := "rep_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]

	quota, err := s.store().CheckAndIncrementDailyCap(ctx, normTenant, userID, s.effectiveDailyCap(), now)
	if err != nil {
		var qErr *QuotaExceededError
		if errors.As(err, &qErr) {
			s.recordQuestionAudit(ctx, normTenant, userID, reportID, question, "quota_exceeded", s.effectiveChatModel(), nil, 0, started, now, tally)
			return nil, qErr.Quota, qErr
		}
		return nil, QuotaStatus{}, fmt.Errorf("تعذّر التحقق من الحصة اليومية: %w", err)
	}

	meta := ReportMeta{
		ReportID:      reportID,
		TenantID:      normTenant,
		Question:      question,
		ModelUsed:     s.effectiveChatModel(),
		MappingSource: sourceDet,
		Now:           now,
	}

	// Fast-path refusal for explicit write/mutation/raw-SQL requests.
	if reason, refused := detectMutatingOrRawSQLIntent(question); refused {
		rep := &Report{
			ReportID:        reportID,
			TenantID:        normTenant,
			Question:        NormalizeWesternDigits(question),
			Status:          ReportStatusRefused,
			RefusalReasonAR: reason,
			TitleAR:         "الطلب خارج صلاحيات القراءة فقط",
			SummaryAR:       reason,
			KPIChips:        []ReportKPIChip{},
			Tables:          []ReportTable{},
			Charts:          []ReportChart{},
			Findings:        []ReportFinding{},
			Recommendations: []ReportRecommendation{},
			Sources:         []ReportSource{},
			ModelUsed:       meta.ModelUsed,
			MappingSource:   sourceDet,
			GeneratedAt:     now,
			ReadOnly:        true,
			Quota:           &quota,
		}
		s.recordQuestionAudit(ctx, normTenant, userID, reportID, question, string(rep.Status), rep.ModelUsed, nil, 0, started, now, tally)
		return rep, quota, nil
	}

	factStore := NewFactStore()
	var rep *Report
	tally.Outcome = "ok"

	if provider := s.selectChatProvider(ctx, now); provider != nil {
		meta.ModelUsed = provider.Model()
		if provider.Name() != ProviderAnthropic && s.wantsAnthropic() {
			tally.Outcome = "fallback" // Anthropic skipped (monthly budget spent or ledger unreadable)
		}
		aiRep, aiErr := s.runChatReportLoop(ctx, provider, tally, normTenant, question, factStore, meta)
		if aiErr != nil && !errors.Is(aiErr, ErrDataServiceUnavailable) && ctx.Err() == nil &&
			provider.Name() == ProviderAnthropic && s.geminiUsable() {
			// A fresh FactStore: the failed attempt's partial results must not leak into the retry's report.
			log.Printf("[oos-chat-ai-retry] tenant_id=%s report_id=%s from=%s to=%s err=%v", normTenant, reportID, provider.Name(), ProviderGemini, aiErr)
			gemini := geminiProvider{s: s}
			retryStore := NewFactStore()
			retryMeta := meta
			retryMeta.ModelUsed = gemini.Model()
			retryRep, retryErr := s.runChatReportLoop(ctx, gemini, tally, normTenant, question, retryStore, retryMeta)
			if retryErr == nil && retryRep != nil {
				factStore, meta, aiRep, aiErr = retryStore, retryMeta, retryRep, nil
				tally.Outcome = "fallback"
			} else {
				log.Printf("[oos-chat-ai-retry-failed] tenant_id=%s report_id=%s provider=%s err=%v", normTenant, reportID, ProviderGemini, retryErr)
				if errors.Is(retryErr, ErrDataServiceUnavailable) {
					aiErr = retryErr
					factStore = retryStore
				}
			}
		}
		if errors.Is(aiErr, ErrDataServiceUnavailable) {
			tally.Outcome = "error"
			s.recordQuestionAudit(ctx, normTenant, userID, reportID, question, questionStatusDataUnavailable, meta.ModelUsed, factStore.ToolsUsed(), factStore.TotalBytesProcessed(), started, now, tally)
			return nil, quota, aiErr
		}
		if aiErr == nil && aiRep != nil {
			rep = aiRep
		} else if aiErr != nil {
			log.Printf("[oos-chat-ai-fallback] tenant_id=%s report_id=%s err=%v", normTenant, reportID, aiErr)
		}
	}

	if rep == nil {
		tally.Outcome = "fallback"
		if len(factStore.Sources()) == 0 {
			if err := s.runDeterministicTools(ctx, normTenant, question, factStore); err != nil {
				tally.Outcome = "error"
				s.recordQuestionAudit(ctx, normTenant, userID, reportID, question, questionStatusDataUnavailable, meta.ModelUsed, factStore.ToolsUsed(), factStore.TotalBytesProcessed(), started, now, tally)
				return nil, quota, fmt.Errorf("%w (deterministic fallback: %v)", ErrDataServiceUnavailable, err)
			}
		}
		rep = BuildDeterministicReport(factStore, meta)
	}

	rep.Quota = &quota
	s.recordQuestionAudit(
		ctx,
		normTenant,
		userID,
		reportID,
		question,
		string(rep.Status),
		rep.ModelUsed,
		factStore.ToolsUsed(),
		factStore.TotalBytesProcessed(),
		started,
		now,
		tally,
	)
	return rep, quota, nil
}

func detectMutatingOrRawSQLIntent(question string) (string, bool) {
	upper := strings.ToUpper(question)
	sqlMutations := []string{"DROP TABLE", "DELETE FROM", "TRUNCATE TABLE", "INSERT INTO", "ALTER TABLE", "UPDATE TASHIL", "CREATE TABLE"}
	for _, kw := range sqlMutations {
		if strings.Contains(upper, kw) {
			return "هذا المساعد مخصّص للقراءة والتحليل فقط عبر استعلامات معيارية معتمدة، ولا يسمح بتنفيذ أوامر SQL حرة أو تعديل البيانات.", true
		}
	}
	arMutations := []string{"احذف البيانات", "امسح البيانات", "عدّل البيانات", "حذف الفواتير", "تعديل الأسعار في قاعدة البيانات"}
	for _, kw := range arMutations {
		if strings.Contains(question, kw) {
			return "هذا المساعد للقراءة فقط ولا يملك صلاحية تعديل أو حذف أي سجلات في مستودع البيانات.", true
		}
	}
	return "", false
}

// runChatReportLoop drives the tool-calling conversation with the selected provider. Caps: at most
// maxToolRoundsPerReport tool rounds and maxToolCallsPerReport tool calls, one repair turn, and (when the
// provider sets one) a per-question input-token ceiling after which the next call must be the final report.
func (s *Service) runChatReportLoop(ctx context.Context, provider chatProvider, tally *aiUsageTally, tenantID, question string, factStore *FactStore, meta ReportMeta) (*Report, error) {
	sysPrompt := buildChatSystemInstruction(meta.Now.Format("2006-01-02")) + provider.SystemSuffix()
	decls := GeminiFunctionDeclarations()
	inputCap := provider.MaxInputTokensPerQuestion()
	userTurn, err := provider.UserText(question)
	if err != nil {
		return nil, err
	}
	contents := []json.RawMessage{userTurn}

	modelUsed := provider.Model()
	totalCalls := 0
	failedCalls := 0
	succeededCalls := 0
	var finalRawText, finalStop string
	nudgedToolCall := false

	for round := 0; round <= maxToolRoundsPerReport; round++ {
		allowTools := round < maxToolRoundsPerReport && totalCalls < maxToolCallsPerReport
		if inputCap > 0 && tally.InputTokens >= inputCap {
			allowTools = false
		}
		var turnDecls []map[string]interface{}
		if allowTools {
			turnDecls = decls
		}

		turnResp, err := provider.Turn(ctx, ChatTurnRequest{
			Model:             modelUsed,
			SystemInstruction: sysPrompt,
			Contents:          contents,
			FunctionDecls:     turnDecls,
			ForceJSONMime:     !allowTools,
			FinalSynthesis:    round > 0 || !allowTools,
		})
		if err != nil {
			return nil, err
		}
		tally.add(provider.Name(), turnResp, turnResp.CostMicroUSD)
		if turnResp.ModelUsed != "" {
			modelUsed = turnResp.ModelUsed
		}
		contents = append(contents, turnResp.RawContent)

		if len(turnResp.FunctionCalls) == 0 {
			if totalCalls == 0 && !nudgedToolCall && allowTools {
				if bp, pErr := parseModelBlueprint(turnResp.Text); pErr == nil && strings.EqualFold(bp.Status, string(ReportStatusRefused)) {
					finalRawText, finalStop = turnResp.Text, turnResp.StopReason
					break
				}
				nudgedToolCall = true
				nudgeMsg, _ := provider.UserText("يجب استدعاء أداة استعلام واحدة على الأقل من أدوات BigQuery المعتمدة قبل إصدار التقرير، أو اضبط status على refused إذا كان الطلب خارج النطاق.")
				contents = append(contents, nudgeMsg)
				continue
			}
			finalRawText, finalStop = turnResp.Text, turnResp.StopReason
			break
		}

		callsToRun := turnResp.FunctionCalls
		if totalCalls+len(callsToRun) > maxToolCallsPerReport {
			callsToRun = callsToRun[:maxToolCallsPerReport-totalCalls]
		}
		responses := make([]map[string]interface{}, 0, len(callsToRun))
		for _, fc := range callsToRun {
			totalCalls++
			spec, ok := findToolSpec(fc.Name)
			if !ok {
				logToolError(tenantID, fc.Name, provider.Name(), errors.New("tool is not in the allowlisted tool catalog"))
				responses = append(responses, map[string]interface{}{
					"error": fmt.Sprintf("tool %q is not in the allowlisted tool catalog", fc.Name),
				})
				continue
			}
			execRes, execErr := s.toolRunner.ExecuteTool(ctx, tenantID, spec.Name, fc.Args)
			if errors.Is(execErr, ErrBranchCompetitorUnavailable) {
				responses = append(responses, toolErrorResponseForModel(execErr))
				continue
			}
			if execErr != nil {
				failedCalls++
				logToolError(tenantID, spec.Name, provider.Name(), execErr)
				responses = append(responses, toolErrorResponseForModel(execErr))
				continue
			}
			succeededCalls++
			sanitizedPayload := factStore.RegisterToolExecution(execRes)
			responses = append(responses, sanitizedPayload)
		}

		fnTurn, err := provider.ToolResults(callsToRun, responses)
		if err != nil {
			return nil, err
		}
		contents = append(contents, fnTurn)
	}

	// Whatever the model concluded, a report built without a single successful query would
	// mislabel an outage as missing data.
	if failedCalls > 0 && succeededCalls == 0 {
		return nil, fmt.Errorf("%w (%d failed tool calls)", ErrDataServiceUnavailable, failedCalls)
	}

	meta.ModelUsed = modelUsed
	meta.MappingSource = sourceAI

	bp, salvaged, parseErr := parseModelBlueprintMaybeTruncated(finalRawText, finalStop)
	if salvaged {
		log.Printf("[oos-chat-salvage] tenant_id=%s provider=%s model=%s salvaged a truncated report (stop=%s)", tenantID, provider.Name(), modelUsed, finalStop)
	}
	if parseErr == nil {
		rep, valErr := InjectAndValidateReport(bp, factStore, meta)
		if valErr == nil {
			return rep, nil
		}
		parseErr = valErr
	}

	// Single constrained JSON repair turn so the model can fix formatting or raw-digit violations.
	repairHint := fmt.Sprintf(
		"فشل التحقق من مخطط JSON لسبب: %v.\nأعد إرسال كائن JSON الصالح فقط بدون أي أرقام خام في الحقول النصية (استخدم فقط المعرّفات المسجّلة مثل {{fact:f1}} و result_id الصحيح).",
		parseErr,
	)
	repairUserMsg, _ := provider.UserText(repairHint)
	contents = append(contents, repairUserMsg)

	repairResp, repErr := provider.Turn(ctx, ChatTurnRequest{
		Model:             modelUsed,
		SystemInstruction: sysPrompt,
		Contents:          contents,
		ForceJSONMime:     true,
		FinalSynthesis:    true,
	})
	if repErr != nil {
		return nil, parseErr
	}
	tally.add(provider.Name(), repairResp, repairResp.CostMicroUSD)
	if repairResp.ModelUsed != "" {
		meta.ModelUsed = repairResp.ModelUsed
	}
	bp2, salvaged2, err2 := parseModelBlueprintMaybeTruncated(repairResp.Text, repairResp.StopReason)
	if salvaged2 {
		log.Printf("[oos-chat-salvage] tenant_id=%s provider=%s model=%s salvaged a truncated repair report (stop=%s)", tenantID, provider.Name(), meta.ModelUsed, repairResp.StopReason)
	}
	if err2 != nil {
		return nil, err2
	}
	return InjectAndValidateReport(bp2, factStore, meta)
}

func (s *Service) runDeterministicTools(ctx context.Context, tenantID, question string, factStore *FactStore) error {
	selected := selectMockToolsForQuestion(question)
	for _, call := range selected {
		res, err := s.toolRunner.ExecuteTool(ctx, tenantID, call.Name, call.Args)
		if err != nil {
			logToolError(tenantID, call.Name, "deterministic", err)
			return err
		}
		factStore.RegisterToolExecution(res)
	}
	return nil
}

// logToolError emits a structured line for every failed tool call; without it a BigQuery
// failure is invisible because the question log only lists successful tools.
func logToolError(tenantID, toolName, path string, err error) {
	log.Printf("[oos-chat-tool-error] tenant_id=%s tool=%s path=%s bigquery=%t err=%v",
		tenantID, toolName, path, errors.Is(err, ErrBigQueryExecution), err)
}

// toolErrorResponseForModel keeps raw BigQuery errors (project, principal, auth details) away from
// Gemini and makes clear that an execution failure is not evidence of missing data. Argument and
// guardrail errors are passed through so the model can correct its call.
func toolErrorResponseForModel(err error) map[string]interface{} {
	if errors.Is(err, ErrBranchCompetitorUnavailable) {
		return map[string]interface{}{
			"error":   "branch_competitor_data_unavailable",
			"message": domain.CompetitorBranchUnavailableAR,
			"instruction": "هذا ليس عطلًا تقنيًا ولا يُعاد المحاولة فيه. بيانات المنافسين والحصة السوقية لهذه الفترة متاحة على مستوى السلسلة فقط (لم تُخزَّن لكل فرع). " +
				"أبلغ المستخدم بذلك بوضوح (اضبط status على insufficient_data واكتب السبب في refusal_reason_ar) واقترح عرضها على مستوى السلسلة.",
		}
	}
	if errors.Is(err, ErrBigQueryExecution) {
		return map[string]interface{}{
			"error":   "tool_execution_failed",
			"message": "تعذّر تنفيذ الاستعلام بسبب عطل تقني مؤقت. هذا لا يعني غياب البيانات ولا نقص الصلاحيات.",
		}
	}
	return map[string]interface{}{
		"error": fmt.Sprintf("query failed: %v", err),
	}
}

func selectMockToolsForQuestion(question string) []GeminiFunctionCall {
	q := strings.ToLower(question)
	containsAny := func(subs ...string) bool {
		for _, sub := range subs {
			if strings.Contains(q, sub) {
				return true
			}
		}
		return false
	}

	switch {
	case containsAny("نواقص", "نفاد", "oos", "out of stock", "صفرية", "مقطوع"):
		return []GeminiFunctionCall{{Name: ToolOOSZeroSalesCandidates, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("مرتجع", "مرتجعات", "return", "ارتجاع"):
		return []GeminiFunctionCall{{Name: ToolSellInReturns, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("توريد", "sell-in", "sell in", "سيل ان", "شحنات", "فواتير"):
		return []GeminiFunctionCall{{Name: ToolSellInSummary, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("تصريف", "sell-through", "sell through", "مخزون", "رصيد"):
		return []GeminiFunctionCall{{Name: ToolSellThroughInventory, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("هامش", "ربح", "تسعير", "سعر", "margin", "price"):
		return []GeminiFunctionCall{{Name: ToolPricingMargin, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("منافس", "حصة", "فئة", "فئات", "تصنيف", "competitor", "category"):
		return []GeminiFunctionCall{{Name: ToolCategoryCompetitor, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("فرع", "فروع", "سلسلة", "سلاسل", "كارفور", "سبينيس", "بندة", "سعودي", "فتح الله", "chain", "branch"):
		return []GeminiFunctionCall{{Name: ToolSellOutByChainBranch, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("أعلى", "اكثر", "باريتو", "صنف", "اصناف", "أصناف", "sku", "منتج"):
		return []GeminiFunctionCall{{Name: ToolSellOutTopSKUs, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("كتالوج", "دليل الأصناف", "باركود", "كرتونة", "catalog"):
		return []GeminiFunctionCall{{Name: ToolProductMasterCatalog, Args: map[string]interface{}{"limit": 25}}}
	case containsAny("تغطية", "تحديث", "حداثة", "جداول", "coverage", "freshness"):
		return []GeminiFunctionCall{{Name: ToolDataCoverage, Args: map[string]interface{}{}}}
	default:
		return []GeminiFunctionCall{
			{Name: ToolSellOutOverviewMonthly, Args: map[string]interface{}{"limit": 12}},
			{Name: ToolSellOutByChainBranch, Args: map[string]interface{}{"limit": 10}},
		}
	}
}

const questionLogWriteTimeout = 2 * time.Second

func (s *Service) recordQuestionAudit(
	ctx context.Context,
	tenantID, userID, reportID, rawQuestion, status, modelUsed string,
	toolsUsed []string,
	bytesProcessed int64,
	started, now time.Time,
	usage *aiUsageTally,
) {
	if usage == nil {
		usage = &aiUsageTally{}
	}
	redactedQ := RedactQuestionPII(rawQuestion)
	durationMs := time.Since(started).Milliseconds()
	if toolsUsed == nil {
		toolsUsed = []string{}
	}
	entry := QuestionLogEntry{
		ID:               "qlog_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16],
		TenantID:         tenantID,
		UserID:           userID,
		ReportID:         reportID,
		QuestionRedacted: redactedQ,
		Status:           status,
		ToolsUsed:        toolsUsed,
		ModelUsed:        modelUsed,
		BytesProcessed:   bytesProcessed,
		DurationMs:       durationMs,
		CreatedAt:        now.UTC(),
		Provider:         usage.Provider,
		AICalls:          usage.Calls,
		InputTokens:      usage.InputTokens,
		OutputTokens:     usage.OutputTokens,
		CostMicroUSD:     usage.CostMicroUSD,
		Outcome:          usage.Outcome,
	}
	// Structured Cloud Run log line — strictly NO email, name, or IP.
	log.Printf("[oos-chat-question] tenant_id=%s user_id=%s report_id=%s status=%s model=%s provider=%s ai_calls=%d in=%d out=%d cost_usd=%.4f tools=%s bytes=%d duration_ms=%d question=%q",
		entry.TenantID,
		entry.UserID,
		entry.ReportID,
		entry.Status,
		entry.ModelUsed,
		entry.Provider,
		entry.AICalls,
		entry.InputTokens,
		entry.OutputTokens,
		float64(entry.CostMicroUSD)/1e6,
		strings.Join(entry.ToolsUsed, ","),
		entry.BytesProcessed,
		entry.DurationMs,
		entry.QuestionRedacted,
	)
	// Best-effort and bounded: usage telemetry must neither fail nor noticeably slow the answer, and a
	// client that already disconnected must not drop the record (detach from the request context).
	logCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), questionLogWriteTimeout)
	defer cancel()
	if err := s.store().RecordQuestionLog(logCtx, entry); err != nil {
		log.Printf("[oos-chat-question-store-warn] tenant_id=%s user_id=%s err=%v", tenantID, userID, err)
	}
}

// ---------------------------------------------------------------------------
// Saved Reports CRUD (private per tenant_id + user_id)
// ---------------------------------------------------------------------------

func normalizeSaveMode(m SaveMode) (SaveMode, error) {
	switch SaveMode(strings.ToLower(strings.TrimSpace(string(m)))) {
	case "", SaveModeSnapshot:
		return SaveModeSnapshot, nil
	case SaveModeRerun:
		return SaveModeRerun, nil
	default:
		return "", fmt.Errorf("وضع الحفظ غير صالح %q (المسموح: snapshot أو rerun)", m)
	}
}

// CreateSavedReport saves a report privately under (tenantID, userID).
// If in.Report is omitted, it executes AskReport once to populate Snapshot.
func (s *Service) CreateSavedReport(ctx context.Context, tenantID, userID string, in CreateSavedReportInput) (*SavedReport, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return nil, err
	}
	userID = strings.TrimSpace(userID)
	if userID == "" {
		return nil, fmt.Errorf("user_id مطلوب")
	}
	mode, err := normalizeSaveMode(in.Mode)
	if err != nil {
		return nil, err
	}
	question := strings.TrimSpace(in.Question)
	rep := in.Report
	if rep != nil && question == "" {
		question = strings.TrimSpace(rep.Question)
	}
	if question == "" {
		return nil, fmt.Errorf("السؤال مطلوب لحفظ التقرير")
	}
	if rep == nil {
		generated, _, askErr := s.AskReport(ctx, AskReportInput{
			TenantID: normTenant,
			UserID:   userID,
			Question: question,
		})
		if askErr != nil {
			return nil, askErr
		}
		rep = generated
	}
	persistedRep := *rep
	persistedRep.TenantID = normTenant
	persistedRep.ReadOnly = true
	persistedRep.Quota = nil

	titleAR := NormalizeWesternDigits(strings.TrimSpace(in.TitleAR))
	if titleAR == "" {
		titleAR = persistedRep.TitleAR
	}
	if titleAR == "" {
		titleAR = "تقرير محفوظ"
	}
	if runes := []rune(titleAR); len(runes) > 140 {
		titleAR = string(runes[:140])
	}

	now := s.nowUTC()
	var pinnedAt *time.Time
	if in.Pinned {
		t := now
		pinnedAt = &t
	}
	doc := SavedReport{
		ID:        "srep_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16],
		TenantID:  normTenant,
		UserID:    userID,
		TitleAR:   titleAR,
		Question:  NormalizeWesternDigits(question),
		Mode:      mode,
		Pinned:    in.Pinned,
		PinnedAt:  pinnedAt,
		Snapshot:  &persistedRep,
		CreatedAt: now,
		UpdatedAt: now,
		LastRunAt: now,
	}
	return s.store().CreateSavedReport(ctx, doc)
}

// ListSavedReports lists all saved reports owned by (tenantID, userID), pinned first then newest.
func (s *Service) ListSavedReports(ctx context.Context, tenantID, userID string) ([]SavedReport, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return nil, err
	}
	userID = strings.TrimSpace(userID)
	if userID == "" {
		return nil, fmt.Errorf("user_id مطلوب")
	}
	return s.store().ListSavedReports(ctx, normTenant, userID)
}

// GetSavedReport fetches one saved report owned by (tenantID, userID).
func (s *Service) GetSavedReport(ctx context.Context, tenantID, userID, reportID string) (*SavedReport, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return nil, err
	}
	userID = strings.TrimSpace(userID)
	reportID = strings.TrimSpace(reportID)
	if userID == "" || reportID == "" {
		return nil, fmt.Errorf("معرّف التقرير مطلوب")
	}
	return s.store().GetSavedReport(ctx, normTenant, userID, reportID)
}

// UpdateSavedReport renames, pins/unpins, or switches mode (snapshot <-> rerun) on a user's saved report.
func (s *Service) UpdateSavedReport(ctx context.Context, tenantID, userID, reportID string, patch SavedReportPatch) (*SavedReport, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return nil, err
	}
	userID = strings.TrimSpace(userID)
	reportID = strings.TrimSpace(reportID)
	if userID == "" || reportID == "" {
		return nil, fmt.Errorf("معرّف التقرير مطلوب")
	}
	if patch.TitleAR != nil {
		trimmed := NormalizeWesternDigits(strings.TrimSpace(*patch.TitleAR))
		if trimmed == "" {
			return nil, fmt.Errorf("عنوان التقرير لا يمكن أن يكون فارغًا")
		}
		if runes := []rune(trimmed); len(runes) > 140 {
			trimmed = string(runes[:140])
		}
		patch.TitleAR = &trimmed
	}
	if patch.Mode != nil {
		m, err := normalizeSaveMode(*patch.Mode)
		if err != nil {
			return nil, err
		}
		patch.Mode = &m
	}
	return s.store().UpdateSavedReport(ctx, normTenant, userID, reportID, patch)
}

// DeleteSavedReport deletes a saved report owned by (tenantID, userID).
func (s *Service) DeleteSavedReport(ctx context.Context, tenantID, userID, reportID string) error {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return err
	}
	userID = strings.TrimSpace(userID)
	reportID = strings.TrimSpace(reportID)
	if userID == "" || reportID == "" {
		return fmt.Errorf("معرّف التقرير مطلوب")
	}
	return s.store().DeleteSavedReport(ctx, normTenant, userID, reportID)
}

// RerunSavedReport re-executes the saved report's question against fresh BigQuery data,
// updates Snapshot + LastRunAt in ChatStore, and returns the updated SavedReport + QuotaStatus.
func (s *Service) RerunSavedReport(ctx context.Context, tenantID, userID, reportID string) (*SavedReport, QuotaStatus, error) {
	normTenant, err := canonicalChatTenant(tenantID)
	if err != nil {
		return nil, QuotaStatus{}, err
	}
	existing, err := s.GetSavedReport(ctx, normTenant, userID, reportID)
	if err != nil {
		return nil, QuotaStatus{}, err
	}
	if existing == nil {
		return nil, QuotaStatus{}, ErrSavedReportNotFound
	}
	freshRep, quota, err := s.AskReport(ctx, AskReportInput{
		TenantID: normTenant,
		UserID:   userID,
		Question: existing.Question,
	})
	if err != nil {
		return nil, quota, err
	}
	persisted := *freshRep
	persisted.Quota = nil
	now := s.nowUTC()
	updated, err := s.store().UpdateSavedReport(ctx, normTenant, userID, reportID, SavedReportPatch{
		Snapshot:  &persisted,
		LastRunAt: &now,
	})
	if err != nil {
		return nil, quota, err
	}
	if updated != nil && updated.Snapshot != nil {
		withQuota := *updated.Snapshot
		withQuota.Quota = &quota
		cp := *updated
		cp.Snapshot = &withQuota
		return &cp, quota, nil
	}
	return updated, quota, nil
}

// SortSavedReports sorts saved reports with pinned items first, then most recently updated first.
func SortSavedReports(items []SavedReport) {
	sort.Slice(items, func(i, j int) bool {
		if items[i].Pinned != items[j].Pinned {
			return items[i].Pinned
		}
		if !items[i].UpdatedAt.Equal(items[j].UpdatedAt) {
			return items[i].UpdatedAt.After(items[j].UpdatedAt)
		}
		return items[i].ID > items[j].ID
	})
}

// ---------------------------------------------------------------------------
// Built-in thread-safe in-memory ChatStore (used when no Firestore store is wired)
// ---------------------------------------------------------------------------

type inMemoryChatStore struct {
	mu      sync.Mutex
	quotas  map[string]int
	logs    []QuestionLogEntry
	reports map[string]map[string]SavedReport
}

func newInMemoryChatStore() *inMemoryChatStore {
	return &inMemoryChatStore{
		quotas:  make(map[string]int),
		reports: make(map[string]map[string]SavedReport),
	}
}

func memWorkspaceKey(tenantID, userID string) string {
	return tenantID + "::" + userID
}

func (m *inMemoryChatStore) CheckAndIncrementDailyCap(_ context.Context, tenantID, userID string, dailyLimit int, now time.Time) (QuotaStatus, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	dayUTC, resetAt := QuotaWindowUTC(now)
	k := memWorkspaceKey(tenantID, userID) + "::" + dayUTC
	used := m.quotas[k]
	if used >= dailyLimit {
		qs := QuotaStatus{
			Limit:     dailyLimit,
			Used:      used,
			Remaining: 0,
			DayUTC:    dayUTC,
			ResetAt:   resetAt,
		}
		return qs, &QuotaExceededError{Quota: qs}
	}
	used++
	m.quotas[k] = used
	rem := dailyLimit - used
	if rem < 0 {
		rem = 0
	}
	return QuotaStatus{
		Limit:     dailyLimit,
		Used:      used,
		Remaining: rem,
		DayUTC:    dayUTC,
		ResetAt:   resetAt,
	}, nil
}

func (m *inMemoryChatStore) GetDailyQuota(_ context.Context, tenantID, userID string, dailyLimit int, now time.Time) (QuotaStatus, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	dayUTC, resetAt := QuotaWindowUTC(now)
	k := memWorkspaceKey(tenantID, userID) + "::" + dayUTC
	used := m.quotas[k]
	rem := dailyLimit - used
	if rem < 0 {
		rem = 0
	}
	return QuotaStatus{
		Limit:     dailyLimit,
		Used:      used,
		Remaining: rem,
		DayUTC:    dayUTC,
		ResetAt:   resetAt,
	}, nil
}

func (m *inMemoryChatStore) RecordQuestionLog(_ context.Context, entry QuestionLogEntry) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.logs = append(m.logs, entry)
	return nil
}

func (m *inMemoryChatStore) CreateSavedReport(_ context.Context, report SavedReport) (*SavedReport, error) {
	raw, err := json.Marshal(report.Snapshot)
	if err != nil {
		return nil, err
	}
	if len(raw) > 800*1024 {
		return nil, ErrSavedReportTooLarge
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	wk := memWorkspaceKey(report.TenantID, report.UserID)
	if m.reports[wk] == nil {
		m.reports[wk] = make(map[string]SavedReport)
	}
	m.reports[wk][report.ID] = report
	cp := report
	return &cp, nil
}

func (m *inMemoryChatStore) ListSavedReports(_ context.Context, tenantID, userID string) ([]SavedReport, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	wk := memWorkspaceKey(tenantID, userID)
	bucket := m.reports[wk]
	out := make([]SavedReport, 0, len(bucket))
	for _, r := range bucket {
		out = append(out, r)
	}
	SortSavedReports(out)
	return out, nil
}

func (m *inMemoryChatStore) GetSavedReport(_ context.Context, tenantID, userID, reportID string) (*SavedReport, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	wk := memWorkspaceKey(tenantID, userID)
	r, ok := m.reports[wk][reportID]
	if !ok {
		return nil, ErrSavedReportNotFound
	}
	cp := r
	return &cp, nil
}

func (m *inMemoryChatStore) UpdateSavedReport(_ context.Context, tenantID, userID, reportID string, patch SavedReportPatch) (*SavedReport, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	wk := memWorkspaceKey(tenantID, userID)
	bucket := m.reports[wk]
	if bucket == nil {
		return nil, ErrSavedReportNotFound
	}
	r, ok := bucket[reportID]
	if !ok {
		return nil, ErrSavedReportNotFound
	}
	now := time.Now().UTC()
	if patch.TitleAR != nil {
		r.TitleAR = *patch.TitleAR
	}
	if patch.Pinned != nil {
		r.Pinned = *patch.Pinned
		if *patch.Pinned {
			t := now
			r.PinnedAt = &t
		} else {
			r.PinnedAt = nil
		}
	}
	if patch.Mode != nil {
		r.Mode = *patch.Mode
	}
	if patch.Snapshot != nil {
		raw, err := json.Marshal(patch.Snapshot)
		if err != nil {
			return nil, err
		}
		if len(raw) > 800*1024 {
			return nil, ErrSavedReportTooLarge
		}
		cp := *patch.Snapshot
		r.Snapshot = &cp
	}
	if patch.LastRunAt != nil {
		r.LastRunAt = patch.LastRunAt.UTC()
	}
	r.UpdatedAt = now
	bucket[reportID] = r
	cp := r
	return &cp, nil
}

func (m *inMemoryChatStore) DeleteSavedReport(_ context.Context, tenantID, userID, reportID string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	wk := memWorkspaceKey(tenantID, userID)
	bucket := m.reports[wk]
	if bucket == nil {
		return ErrSavedReportNotFound
	}
	if _, ok := bucket[reportID]; !ok {
		return ErrSavedReportNotFound
	}
	delete(bucket, reportID)
	return nil
}
