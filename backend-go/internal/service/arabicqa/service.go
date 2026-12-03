package arabicqa

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

const (
	defaultModel = "gemini-3.8-flash"
	sourceDet    = "deterministic"
	sourceAI     = "ai"
)

// DataReader is the read-only BigQuery surface Arabic Q&A may call.
// Write methods (Insert/Replace/Set/Clear/Upsert/Delete) are intentionally absent.
type DataReader interface {
	GetExecutiveKPIs(ctx context.Context, tenantID, period string, dateRange ...string) (*domain.ExecutiveKPIs, error)
	GetChainShares(ctx context.Context, tenantID, period string, dateRange ...string) ([]domain.ChainShareSummary, error)
	GetSellInRecords(ctx context.Context, tenantID string, filter bigquery.SellInRecordFilter) ([]domain.SellInRecord, int, error)
}

// Service answers Arabic questions from tenant-scoped BigQuery reads.
type Service struct {
	data              DataReader
	apiKey            string
	model             string
	chatModel         string
	chatFallbackModel string
	apiBase           string
	httpClient        *http.Client
	useMock           bool
	caller            jsonCaller
	chatCaller        ChatTurnCaller
	toolRunner        ToolRunner
	chatStore         ChatStore
	dailyCap          int
	nowFn             func() time.Time
	chatProvider      string
	anthropic         *AnthropicConfig
	memLedger         memAIUsageLedger
}

// New builds an Arabic Q&A service. Empty apiKey → deterministic answers only.
func New(data DataReader, apiKey, model string, useMock bool) *Service {
	apiKey = strings.TrimSpace(apiKey)
	model = strings.TrimSpace(model)
	if model == "" {
		model = defaultModel
	}
	var runner ToolRunner
	if data != nil {
		runner = NewMemoryToolRunner(data, "tashil_analytics")
	}
	return &Service{
		data:       data,
		apiKey:     apiKey,
		model:      model,
		chatModel:  model,
		apiBase:    defaultGeminiBase,
		httpClient: &http.Client{Timeout: 60 * time.Second},
		useMock:    useMock || apiKey == "",
		toolRunner: runner,
		dailyCap:   DefaultDailyQuestionCap,
		nowFn:      time.Now,
	}
}

// WithToolRunner configures the vetted BigQuery tool runner used by OOS data-chat reports.
func (s *Service) WithToolRunner(r ToolRunner) *Service {
	if r != nil {
		s.toolRunner = r
	}
	return s
}

// WithChatStore configures the Firestore persistence store for quotas, question logs, and saved reports.
func (s *Service) WithChatStore(store ChatStore) *Service {
	s.chatStore = store
	return s
}

// WithChatModels sets the primary and optional fallback Gemini model IDs for OOS data-chat.
func (s *Service) WithChatModels(primary, fallback string) *Service {
	if p := strings.TrimSpace(primary); p != "" {
		s.chatModel = p
	}
	s.chatFallbackModel = strings.TrimSpace(fallback)
	return s
}

// WithChatProvider selects the model provider for OOS data-chat ("anthropic" or "gemini"; default gemini).
func (s *Service) WithChatProvider(name string) *Service {
	s.chatProvider = strings.ToLower(strings.TrimSpace(name))
	return s
}

// WithAnthropic configures the Anthropic Messages API provider (key, model, token caps, monthly budget).
// It is only used when WithChatProvider("anthropic") is set.
func (s *Service) WithAnthropic(cfg AnthropicConfig) *Service {
	c := cfg.withDefaults()
	s.anthropic = &c
	return s
}

// WithDailyQuestionCap overrides the per-user daily question cap (default 50).
func (s *Service) WithDailyQuestionCap(capPerDay int) *Service {
	if capPerDay > 0 {
		s.dailyCap = capPerDay
	}
	return s
}

// WithChatCaller injects a custom multi-turn Gemini function-calling transport (tests).
func (s *Service) WithChatCaller(c ChatTurnCaller) *Service {
	s.chatCaller = c
	return s
}

// WithClock overrides the clock used for quota day keys and timestamps (tests).
func (s *Service) WithClock(fn func() time.Time) *Service {
	if fn != nil {
		s.nowFn = fn
	}
	return s
}

// WithCaller injects a Gemini JSON caller (tests).
func (s *Service) WithCaller(c jsonCaller) *Service {
	s.caller = c
	return s
}

// WithAPIBase overrides the Gemini host (tests).
func (s *Service) WithAPIBase(base string) *Service {
	s.apiBase = strings.TrimRight(strings.TrimSpace(base), "/")
	return s
}

// Ask answers one Arabic question for tenantID using read-only BQ data.
func (s *Service) Ask(ctx context.Context, tenantID, question string) (*Answer, error) {
	tenantID = strings.TrimSpace(tenantID)
	question = strings.TrimSpace(question)
	if tenantID == "" {
		return nil, fmt.Errorf("tenant_id مطلوب")
	}
	if question == "" {
		return nil, fmt.Errorf("السؤال مطلوب")
	}
	if s == nil || s.data == nil {
		return nil, fmt.Errorf("خدمة الأسئلة العربية مش متاحة")
	}

	intent := classifyIntent(question)
	period := detectPeriod(question)

	ans := &Answer{
		QuestionAR:    question,
		Intent:        intent,
		Period:        period,
		TenantID:      tenantID,
		ReadOnly:      true,
		MappingSource: sourceDet,
		Evidence:      map[string]interface{}{},
		Sources:       []string{},
	}

	var (
		text string
		ev   map[string]interface{}
		err  error
	)

	switch intent {
	case IntentExecutiveKPIs:
		kpis, e := s.data.GetExecutiveKPIs(ctx, tenantID, period)
		err = e
		text, ev = answerExecutive(kpis, period)
		ans.Sources = []string{"bigquery.executive_kpis"}
		ans.Confidence = 0.92
	case IntentChainShares:
		shares, e := s.data.GetChainShares(ctx, tenantID, period)
		err = e
		if err == nil && len(shares) == 0 {
			// Fall back to KPIs chain shares when dedicated call is empty.
			if kpis, e2 := s.data.GetExecutiveKPIs(ctx, tenantID, period); e2 == nil && kpis != nil {
				shares = kpis.ChainShares
			}
		}
		text, ev = answerChainShares(shares, period)
		ans.Sources = []string{"bigquery.chain_shares"}
		ans.Confidence = 0.9
	case IntentTopSKUs:
		kpis, e := s.data.GetExecutiveKPIs(ctx, tenantID, period)
		err = e
		text, ev = answerTopSKUs(kpis, period)
		ans.Sources = []string{"bigquery.pareto_skus"}
		ans.Confidence = 0.88
	case IntentCategories:
		kpis, e := s.data.GetExecutiveKPIs(ctx, tenantID, period)
		err = e
		text, ev = answerCategories(kpis, period)
		ans.Sources = []string{"bigquery.category_contributions"}
		ans.Confidence = 0.88
	case IntentSellIn:
		filter, okPeriod := sellInFilterForPeriod(period, time.Now())
		if !okPeriod {
			// Sell-In is monthly — TODAY has no day grain; do not fake MTD.
			text, ev = unsupportedTodaySellIn()
			ans.Intent = IntentUnsupported
			ans.Confidence = 0.35
			ans.Sources = []string{"bigquery.sell_in_records"}
			break
		}
		recs, total, e := s.data.GetSellInRecords(ctx, tenantID, filter)
		err = e
		var rev, units float64
		for _, r := range recs {
			rev += domain.SignedSellInValue(r)
			if r.TotalUnitsSupplied > 0 {
				units += float64(domain.SignedSellInUnits(r))
			} else {
				units += domain.SignedSellInCases(r)
			}
		}
		count := total
		if count == 0 {
			count = len(recs)
		}
		text, ev = answerSellIn(rev, units, count, period)
		if ev == nil {
			ev = map[string]interface{}{}
		}
		ev["filter_year"] = filter.Year
		ev["filter_month"] = filter.Month
		ev["aggregated_rows"] = len(recs)
		ans.Sources = []string{"bigquery.sell_in_records"}
		ans.Confidence = 0.9
	default:
		text, ev = unsupportedAnswer()
		ans.Confidence = 0.4
		ans.Capabilities = capabilityTitles()
	}

	if err != nil {
		return nil, fmt.Errorf("تعذّر قراءة بيانات BigQuery: %w", err)
	}
	ans.AnswerAR = text
	ans.Evidence = ev

	// Optional Gemini claim subset → server-side NarrateFromClaims only (never model prose).
	if ans.Intent != IntentUnsupported && !s.useMock {
		evidenceClaims := claimsFromEvidence(ev)
		if used, freeText, ok := s.askGeminiClaims(ctx, question, evidenceClaims); ok {
			_ = freeText // never shipped
			if sanitized, ok := acceptAIClaims(used, evidenceClaims); ok {
				intro, _ := ev["intro_ar"].(string)
				if intro == "" {
					intro = "الإجابة"
				}
				ans.AnswerAR = NarrateFromClaims(period, intro, sanitized)
				ans.MappingSource = sourceAI
				ans.Evidence = claimsToEvidence(period, sanitized, map[string]interface{}{
					"intro_ar":      intro,
					"ai_claim_path": true,
				})
			}
		}
	}

	return ans, nil
}

func capabilityTitles() []string {
	caps := Capabilities()
	out := make([]string, 0, len(caps))
	for _, c := range caps {
		out = append(out, c.TitleAR)
	}
	return out
}
