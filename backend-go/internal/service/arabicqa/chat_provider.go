package arabicqa

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"math"
	"strings"
	"sync"
	"time"
)

// Chat provider names accepted by OOS_CHAT_PROVIDER.
const (
	ProviderAnthropic = "anthropic"
	ProviderGemini    = "gemini"
)

// chatProvider is the model transport behind the OOS data-chat tool-calling loop. The loop, the 11 fixed
// tools, the SQL validator, tenant scoping and number injection are identical for every provider; only the
// wire format of messages differs.
type chatProvider interface {
	Name() string
	// Model is the model ID reported to the UI footer and the question log.
	Model() string
	// SystemSuffix is appended to the shared system prompt for provider-specific output limits.
	SystemSuffix() string
	// MaxInputTokensPerQuestion is the input-token ceiling after which no further tool rounds are allowed
	// (0 = unlimited).
	MaxInputTokensPerQuestion() int64
	UserText(text string) (json.RawMessage, error)
	ToolResults(calls []GeminiFunctionCall, responses []map[string]interface{}) (json.RawMessage, error)
	// Turn runs one model call. Providers own their retry / fallback-model behaviour.
	Turn(ctx context.Context, req ChatTurnRequest) (*ChatTurnResponse, error)
}

type geminiProvider struct{ s *Service }

func (g geminiProvider) Name() string         { return ProviderGemini }
func (g geminiProvider) Model() string        { return g.s.geminiChatModel() }
func (g geminiProvider) SystemSuffix() string { return "" }

func (g geminiProvider) MaxInputTokensPerQuestion() int64 { return 0 }

func (g geminiProvider) UserText(text string) (json.RawMessage, error) {
	return marshalUserTextContent(text)
}

func (g geminiProvider) ToolResults(calls []GeminiFunctionCall, responses []map[string]interface{}) (json.RawMessage, error) {
	return marshalFunctionResponsesContent(calls, responses)
}

func (g geminiProvider) Turn(ctx context.Context, req ChatTurnRequest) (*ChatTurnResponse, error) {
	return g.s.invokeChatTurnWithFallback(ctx, req)
}

// aiUsageTally accumulates model token usage for one question.
type aiUsageTally struct {
	Provider     string
	Calls        int
	InputTokens  int64
	OutputTokens int64
	CostMicroUSD int64
	// Outcome is recorded on the question log (see QuestionLogEntry.Outcome).
	Outcome string
}

func (t *aiUsageTally) add(provider string, resp *ChatTurnResponse, costMicro int64) {
	if t == nil || resp == nil {
		return
	}
	t.Provider = provider
	t.Calls++
	t.InputTokens += resp.InputTokens
	t.OutputTokens += resp.OutputTokens
	t.CostMicroUSD += costMicro
}

// AnthropicConfig configures the Anthropic Messages API provider and its spend limits.
type AnthropicConfig struct {
	APIKey        string
	Model         string
	FallbackModel string
	APIBase       string
	// MaxOutputTokens caps max_tokens on tool-planning calls (the first call of a question, which only has
	// to emit tool_use blocks).
	MaxOutputTokens int
	// FinalMaxOutputTokens caps max_tokens on calls that can carry the final JSON report: every call after
	// the first tool results arrive, the forced final turn, and the repair turn.
	FinalMaxOutputTokens int
	// MaxInputTokensPerQuestion stops further tool rounds for a question once its calls have consumed this
	// many input tokens (the next call is forced to produce the final report).
	MaxInputTokensPerQuestion int64
	// MonthlyBudgetUSD is the ceiling for estimated Anthropic spend per UTC month. Reaching it routes
	// questions to Gemini (or the deterministic path) instead of calling Anthropic.
	MonthlyBudgetUSD float64
	// Prices are USD per million tokens, used only for the estimate above.
	InputUSDPerMTok  float64
	OutputUSDPerMTok float64
}

func (c AnthropicConfig) withDefaults() AnthropicConfig {
	c.APIKey = strings.TrimSpace(c.APIKey)
	if strings.TrimSpace(c.Model) == "" {
		c.Model = DefaultAnthropicModel
	}
	c.Model = strings.TrimSpace(c.Model)
	c.FallbackModel = strings.TrimSpace(c.FallbackModel)
	if strings.TrimSpace(c.APIBase) == "" {
		c.APIBase = defaultAnthropicBase
	}
	c.APIBase = strings.TrimRight(strings.TrimSpace(c.APIBase), "/")
	if c.MaxOutputTokens <= 0 {
		c.MaxOutputTokens = DefaultAnthropicMaxOutputTokens
	}
	if c.FinalMaxOutputTokens <= 0 {
		c.FinalMaxOutputTokens = DefaultAnthropicFinalMaxOutputTokens
	}
	if c.FinalMaxOutputTokens < c.MaxOutputTokens {
		c.FinalMaxOutputTokens = c.MaxOutputTokens
	}
	if c.MaxInputTokensPerQuestion <= 0 {
		c.MaxInputTokensPerQuestion = DefaultMaxInputTokensPerQuestion
	}
	if c.MonthlyBudgetUSD <= 0 {
		c.MonthlyBudgetUSD = DefaultMonthlyBudgetUSD
	}
	if c.InputUSDPerMTok <= 0 {
		c.InputUSDPerMTok = DefaultInputUSDPerMTok
	}
	if c.OutputUSDPerMTok <= 0 {
		c.OutputUSDPerMTok = DefaultOutputUSDPerMTok
	}
	return c
}

// costMicroUSD estimates the price of one call in millionths of a US dollar (USD/MTok == µUSD/token).
func (c AnthropicConfig) costMicroUSD(in, out int64) int64 {
	return int64(math.Ceil(float64(in)*c.InputUSDPerMTok + float64(out)*c.OutputUSDPerMTok))
}

func (c AnthropicConfig) budgetMicroUSD() int64 {
	return int64(math.Round(c.MonthlyBudgetUSD * 1e6))
}

// AIUsageStore persists estimated model spend per UTC month ("2006-01") so the monthly budget survives
// restarts. The Firestore chat store implements it; otherwise an in-process ledger is used.
type AIUsageStore interface {
	AddAIUsageMicroUSD(ctx context.Context, monthUTC string, deltaMicroUSD int64) (int64, error)
	GetAIUsageMicroUSD(ctx context.Context, monthUTC string) (int64, error)
}

type memAIUsageLedger struct {
	mu     sync.Mutex
	months map[string]int64
}

func (m *memAIUsageLedger) AddAIUsageMicroUSD(_ context.Context, month string, delta int64) (int64, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.months == nil {
		m.months = make(map[string]int64)
	}
	m.months[month] += delta
	return m.months[month], nil
}

func (m *memAIUsageLedger) GetAIUsageMicroUSD(_ context.Context, month string) (int64, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.months[month], nil
}

func monthKeyUTC(t time.Time) string { return t.UTC().Format("2006-01") }

func (s *Service) usageLedger() AIUsageStore {
	if u, ok := s.chatStore.(AIUsageStore); ok {
		return u
	}
	return &s.memLedger
}

// anthropicConfigured reports whether an Anthropic key is present.
func (s *Service) anthropicConfigured() bool {
	return s.anthropic != nil && s.anthropic.APIKey != ""
}

// wantsAnthropic reports whether OOS_CHAT_PROVIDER selects Anthropic and the key is present.
func (s *Service) wantsAnthropic() bool {
	return s.anthropicConfigured() && strings.EqualFold(strings.TrimSpace(s.chatProvider), ProviderAnthropic)
}

// geminiUsable reports whether Gemini can serve chat turns (real key, or an injected test transport).
func (s *Service) geminiUsable() bool {
	return !s.useMock || s.chatCaller != nil
}

func (s *Service) geminiChatModel() string {
	if m := strings.TrimSpace(s.chatModel); m != "" {
		return m
	}
	if m := strings.TrimSpace(s.model); m != "" {
		return m
	}
	return DefaultChatModel
}

// selectChatProvider picks the model transport for one question. It returns nil when no model is usable
// (deterministic path). Anthropic is skipped, with a log line, when its monthly budget is spent.
func (s *Service) selectChatProvider(ctx context.Context, now time.Time) chatProvider {
	if s.chatCaller == nil && s.wantsAnthropic() {
		cfg := *s.anthropic
		spent, err := s.usageLedger().GetAIUsageMicroUSD(ctx, monthKeyUTC(now))
		switch {
		case err != nil:
			// Fail closed: without a readable ledger the budget cannot be enforced.
			log.Printf("[oos-chat-ai-budget] anthropic skipped: cannot read monthly usage ledger: %v", err)
		case spent >= cfg.budgetMicroUSD():
			log.Printf("[oos-chat-ai-budget] anthropic skipped: monthly budget reached spent_usd=%.2f budget_usd=%.2f month=%s",
				float64(spent)/1e6, cfg.MonthlyBudgetUSD, monthKeyUTC(now))
		default:
			return &anthropicProvider{s: s, cfg: cfg}
		}
	} else if s.chatCaller == nil && strings.EqualFold(strings.TrimSpace(s.chatProvider), ProviderAnthropic) {
		log.Printf("[oos-chat-ai-budget] OOS_CHAT_PROVIDER=anthropic but ANTHROPIC_API_KEY is empty; using the fallback provider")
	}
	if s.geminiUsable() {
		return geminiProvider{s: s}
	}
	return nil
}

// chargeUsage records the estimated cost of one successful call and returns it in µUSD.
func (s *Service) chargeUsage(ctx context.Context, cfg AnthropicConfig, resp *ChatTurnResponse, now time.Time) int64 {
	cost := cfg.costMicroUSD(resp.InputTokens, resp.OutputTokens)
	if cost <= 0 {
		return 0
	}
	total, err := s.usageLedger().AddAIUsageMicroUSD(ctx, monthKeyUTC(now), cost)
	if err != nil {
		log.Printf("[oos-chat-ai-budget] failed to record usage cost_usd=%.4f: %v", float64(cost)/1e6, err)
		return cost
	}
	log.Printf("[oos-chat-ai-budget] month=%s spent_usd=%.2f budget_usd=%.2f", monthKeyUTC(now), float64(total)/1e6, cfg.MonthlyBudgetUSD)
	return cost
}

func (t aiUsageTally) String() string {
	return fmt.Sprintf("provider=%s in=%d out=%d cost_usd=%.4f", t.Provider, t.InputTokens, t.OutputTokens, float64(t.CostMicroUSD)/1e6)
}
