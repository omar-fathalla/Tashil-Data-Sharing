package arabicqa

import (
	"fmt"
	"math"
	"sort"
	"strings"
	"time"
)

// AIUsagePricing is the price table the cost estimate is computed with, shown next to the numbers so the
// owner can compare them with the provider bill.
type AIUsagePricing struct {
	Provider        string  `json:"provider"`
	Model           string  `json:"model"`
	InputUSDPerMTok float64 `json:"input_usd_per_mtok"`
	OutUSDPerMTok   float64 `json:"output_usd_per_mtok"`
	SourceURL       string  `json:"source_url"`
}

// AIUsageSummaryInput configures BuildAIUsageSummary.
type AIUsageSummaryInput struct {
	Month string // "YYYY-MM" (UTC)
	Now   time.Time
	// LedgerMicroUSD is the monthly spend ledger the Gemini switch is based on; nil when it could not be read.
	LedgerMicroUSD *int64
	CreditUSD      float64
	SwitchUSD      float64
	Pricing        AIUsagePricing
	RecentLimit    int
	// Truncated marks that the underlying query hit its row limit, so totals may be partial.
	Truncated bool
}

type AIUsageSpend struct {
	// MonthSpendUSD is the headline number: the ledger when readable, else the sum of the logged questions.
	MonthSpendUSD             float64 `json:"month_spend_usd"`
	LedgerSpendUSD            float64 `json:"ledger_spend_usd"`
	LedgerAvailable           bool    `json:"ledger_available"`
	LoggedSpendUSD            float64 `json:"logged_spend_usd"`
	MonthlyCreditUSD          float64 `json:"monthly_credit_usd"`
	CreditRemainingUSD        float64 `json:"credit_remaining_usd"`
	CreditUsedPct             float64 `json:"credit_used_pct"`
	SwitchBudgetUSD           float64 `json:"switch_budget_usd"`
	SwitchBudgetRemainingUSD  float64 `json:"switch_budget_remaining_usd"`
	SwitchedToGeminiThisMonth bool    `json:"switched_to_gemini"`
}

type AIUsageQuestionCounts struct {
	Month       int     `json:"month"`
	Today       int     `json:"today"`
	AIQuestions int     `json:"ai_questions"`
	AvgCostUSD  float64 `json:"avg_cost_usd"`
}

type AIUsageTokens struct {
	Input   int64 `json:"input"`
	Output  int64 `json:"output"`
	AICalls int   `json:"ai_calls"`
}

type AIUsageBucket struct {
	Key          string  `json:"key"`
	Provider     string  `json:"provider,omitempty"`
	Model        string  `json:"model,omitempty"`
	Questions    int     `json:"questions"`
	AICalls      int     `json:"ai_calls"`
	InputTokens  int64   `json:"input_tokens"`
	OutputTokens int64   `json:"output_tokens"`
	CostUSD      float64 `json:"cost_usd"`
}

type AIUsageRecent struct {
	CreatedAt       time.Time `json:"created_at"`
	TenantID        string    `json:"tenant_id"`
	UserID          string    `json:"user_id"`
	Provider        string    `json:"provider"`
	Model           string    `json:"model"`
	AICalls         int       `json:"ai_calls"`
	InputTokens     int64     `json:"input_tokens"`
	OutputTokens    int64     `json:"output_tokens"`
	CostUSD         float64   `json:"cost_usd"`
	Outcome         string    `json:"outcome"`
	Status          string    `json:"status"`
	DurationMs      int64     `json:"duration_ms"`
	ReportID        string    `json:"report_id"`
	QuestionPreview string    `json:"question_preview"`
}

// AIUsageSummary is the Super Admin AI-usage payload.
type AIUsageSummary struct {
	Month          string                `json:"month"`
	IsCurrentMonth bool                  `json:"is_current_month"`
	GeneratedAt    time.Time             `json:"generated_at"`
	Truncated      bool                  `json:"truncated"`
	Spend          AIUsageSpend          `json:"spend"`
	Questions      AIUsageQuestionCounts `json:"questions"`
	Tokens         AIUsageTokens         `json:"tokens"`
	Pricing        AIUsagePricing        `json:"pricing"`
	ByTenant       []AIUsageBucket       `json:"by_tenant"`
	ByDay          []AIUsageBucket       `json:"by_day"`
	ByModel        []AIUsageBucket       `json:"by_model"`
	ByOutcome      map[string]int        `json:"by_outcome"`
	Recent         []AIUsageRecent       `json:"recent"`
}

// ParseUsageMonth parses "YYYY-MM" and returns the UTC month window [from, to).
func ParseUsageMonth(month string) (from, to time.Time, err error) {
	t, perr := time.Parse("2006-01", strings.TrimSpace(month))
	if perr != nil {
		return time.Time{}, time.Time{}, fmt.Errorf("month must be YYYY-MM")
	}
	from = time.Date(t.Year(), t.Month(), 1, 0, 0, 0, 0, time.UTC)
	return from, from.AddDate(0, 1, 0), nil
}

func microToUSD(m int64) float64 { return math.Round(float64(m)) / 1e6 }

const previewRunes = 80

func previewQuestion(q string) string {
	r := []rune(strings.TrimSpace(q))
	if len(r) > previewRunes {
		return string(r[:previewRunes]) + "…"
	}
	return string(r)
}

type usageAcc struct {
	provider, model string
	questions       int
	calls           int
	in, out, micro  int64
}

func (a *usageAcc) add(e QuestionLogEntry) {
	a.questions++
	a.calls += e.AICalls
	a.in += e.InputTokens
	a.out += e.OutputTokens
	a.micro += e.CostMicroUSD
}

func (a *usageAcc) bucket(key string) AIUsageBucket {
	return AIUsageBucket{
		Key: key, Provider: a.provider, Model: a.model,
		Questions: a.questions, AICalls: a.calls,
		InputTokens: a.in, OutputTokens: a.out, CostUSD: microToUSD(a.micro),
	}
}

// BuildAIUsageSummary aggregates question-log entries (already restricted to the month window) into the
// Super Admin payload. Quota-rejected requests are not questions and are excluded. entries may be in any
// order; the recent list is sorted newest first.
func BuildAIUsageSummary(entries []QuestionLogEntry, in AIUsageSummaryInput) AIUsageSummary {
	now := in.Now.UTC()
	from, to, err := ParseUsageMonth(in.Month)
	if err != nil {
		from = time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, time.UTC)
		to = from.AddDate(0, 1, 0)
	}
	month := from.Format("2006-01")
	today := now.Format("2006-01-02")

	sum := AIUsageSummary{
		Month:          month,
		IsCurrentMonth: month == now.Format("2006-01"),
		GeneratedAt:    now,
		Truncated:      in.Truncated,
		Pricing:        in.Pricing,
		ByOutcome:      map[string]int{},
	}

	tenants := map[string]*usageAcc{}
	models := map[string]*usageAcc{}
	days := map[string]*usageAcc{}
	var totalMicro int64
	var recent []QuestionLogEntry

	for _, e := range entries {
		if e.Status == "quota_exceeded" || e.CreatedAt.Before(from) || !e.CreatedAt.Before(to) {
			continue
		}
		sum.Questions.Month++
		if e.CreatedAt.UTC().Format("2006-01-02") == today {
			sum.Questions.Today++
		}
		if e.AICalls > 0 {
			sum.Questions.AIQuestions++
		}
		sum.Tokens.Input += e.InputTokens
		sum.Tokens.Output += e.OutputTokens
		sum.Tokens.AICalls += e.AICalls
		totalMicro += e.CostMicroUSD

		outcome := e.Outcome
		if outcome == "" {
			outcome = "ok"
		}
		sum.ByOutcome[outcome]++

		tenant := e.TenantID
		if tenant == "" {
			tenant = "unknown"
		}
		if tenants[tenant] == nil {
			tenants[tenant] = &usageAcc{}
		}
		tenants[tenant].add(e)

		provider := e.Provider
		if provider == "" {
			provider = "none"
		}
		model := e.ModelUsed
		mk := provider + "/" + model
		if models[mk] == nil {
			models[mk] = &usageAcc{provider: provider, model: model}
		}
		models[mk].add(e)

		day := e.CreatedAt.UTC().Format("2006-01-02")
		if days[day] == nil {
			days[day] = &usageAcc{}
		}
		days[day].add(e)

		recent = append(recent, e)
	}

	if sum.Questions.AIQuestions > 0 {
		sum.Questions.AvgCostUSD = round6(float64(totalMicro) / float64(sum.Questions.AIQuestions) / 1e6)
	}

	for k, a := range tenants {
		sum.ByTenant = append(sum.ByTenant, a.bucket(k))
	}
	sortBuckets(sum.ByTenant)
	for k, a := range models {
		sum.ByModel = append(sum.ByModel, a.bucket(k))
	}
	sortBuckets(sum.ByModel)

	last := to
	if sum.IsCurrentMonth {
		last = time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC).AddDate(0, 0, 1)
	}
	for d := from; d.Before(last); d = d.AddDate(0, 0, 1) {
		key := d.Format("2006-01-02")
		if a := days[key]; a != nil {
			sum.ByDay = append(sum.ByDay, a.bucket(key))
		} else {
			sum.ByDay = append(sum.ByDay, AIUsageBucket{Key: key})
		}
	}

	sort.SliceStable(recent, func(i, j int) bool { return recent[i].CreatedAt.After(recent[j].CreatedAt) })
	limit := in.RecentLimit
	if limit <= 0 {
		limit = 50
	}
	if len(recent) > limit {
		recent = recent[:limit]
	}
	sum.Recent = make([]AIUsageRecent, 0, len(recent))
	for _, e := range recent {
		outcome := e.Outcome
		if outcome == "" {
			outcome = "ok"
		}
		sum.Recent = append(sum.Recent, AIUsageRecent{
			CreatedAt: e.CreatedAt.UTC(), TenantID: e.TenantID, UserID: e.UserID,
			Provider: e.Provider, Model: e.ModelUsed, AICalls: e.AICalls,
			InputTokens: e.InputTokens, OutputTokens: e.OutputTokens, CostUSD: microToUSD(e.CostMicroUSD),
			Outcome: outcome, Status: e.Status, DurationMs: e.DurationMs, ReportID: e.ReportID,
			QuestionPreview: previewQuestion(e.QuestionRedacted),
		})
	}

	logged := microToUSD(totalMicro)
	spend := AIUsageSpend{
		LoggedSpendUSD:   logged,
		MonthSpendUSD:    logged,
		MonthlyCreditUSD: in.CreditUSD,
		SwitchBudgetUSD:  in.SwitchUSD,
	}
	if in.LedgerMicroUSD != nil {
		spend.LedgerAvailable = true
		spend.LedgerSpendUSD = microToUSD(*in.LedgerMicroUSD)
		spend.MonthSpendUSD = spend.LedgerSpendUSD
	}
	spend.CreditRemainingUSD = math.Max(0, round6(in.CreditUSD-spend.MonthSpendUSD))
	spend.SwitchBudgetRemainingUSD = math.Max(0, round6(in.SwitchUSD-spend.MonthSpendUSD))
	spend.SwitchedToGeminiThisMonth = in.SwitchUSD > 0 && spend.MonthSpendUSD >= in.SwitchUSD
	if in.CreditUSD > 0 {
		spend.CreditUsedPct = math.Min(100, math.Round(spend.MonthSpendUSD/in.CreditUSD*10000)/100)
	}
	sum.Spend = spend
	return sum
}

func round6(v float64) float64 { return math.Round(v*1e6) / 1e6 }

func sortBuckets(b []AIUsageBucket) {
	sort.SliceStable(b, func(i, j int) bool {
		if b[i].CostUSD != b[j].CostUSD {
			return b[i].CostUSD > b[j].CostUSD
		}
		if b[i].Questions != b[j].Questions {
			return b[i].Questions > b[j].Questions
		}
		return b[i].Key < b[j].Key
	})
}
