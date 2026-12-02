package handlers

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
)

// AIUsageSource is the persistence the Super Admin AI-usage page reads: per-question logs and the
// monthly spend ledger the Gemini switch is based on. The Firestore client implements it.
type AIUsageSource interface {
	ListQuestionLogsBetween(ctx context.Context, from, to time.Time, limit int) ([]arabicqa.QuestionLogEntry, error)
	GetAIUsageMicroUSD(ctx context.Context, monthUTC string) (int64, error)
}

// AIUsageConfig carries the numbers the page shows next to the usage: the provider credit, the internal
// switch-to-Gemini budget, and the token prices the cost estimate uses.
type AIUsageConfig struct {
	MonthlyCreditUSD float64
	SwitchBudgetUSD  float64
	Pricing          arabicqa.AIUsagePricing
}

const (
	aiUsageQueryLimit    = 20000
	aiUsageDefaultRecent = 50
	aiUsageMaxRecent     = 200
)

// AIUsageHandler serves GET /api/v1/admin/ai-usage (Super Admin only).
type AIUsageHandler struct {
	src AIUsageSource
	cfg AIUsageConfig
	now func() time.Time
}

func NewAIUsageHandler(src AIUsageSource, cfg AIUsageConfig) *AIUsageHandler {
	return &AIUsageHandler{src: src, cfg: cfg, now: time.Now}
}

// WithClock overrides the clock (tests).
func (h *AIUsageHandler) WithClock(now func() time.Time) *AIUsageHandler {
	h.now = now
	return h
}

// HandleGetAIUsage serves GET /api/v1/admin/ai-usage?month=YYYY-MM&recent=50.
func (h *AIUsageHandler) HandleGetAIUsage(w http.ResponseWriter, r *http.Request) {
	if !requestIsSuperAdmin(r) {
		writeChainAccessError(w, http.StatusForbidden, "forbidden: super admin access required")
		return
	}
	if h == nil || h.src == nil {
		writeChainAccessError(w, http.StatusServiceUnavailable, "ai usage store is not configured")
		return
	}

	now := h.now().UTC()
	month := strings.TrimSpace(r.URL.Query().Get("month"))
	if month == "" {
		month = now.Format("2006-01")
	}
	from, to, err := arabicqa.ParseUsageMonth(month)
	if err != nil {
		writeChainAccessError(w, http.StatusBadRequest, err.Error())
		return
	}
	recent := aiUsageDefaultRecent
	if v := strings.TrimSpace(r.URL.Query().Get("recent")); v != "" {
		n, convErr := strconv.Atoi(v)
		if convErr != nil || n <= 0 {
			writeChainAccessError(w, http.StatusBadRequest, "recent must be a positive integer")
			return
		}
		if n > aiUsageMaxRecent {
			n = aiUsageMaxRecent
		}
		recent = n
	}

	entries, err := h.src.ListQuestionLogsBetween(r.Context(), from, to, aiUsageQueryLimit)
	if err != nil {
		log.Printf("[ai-usage] list question logs month=%s: %v", month, err)
		writeChainAccessError(w, http.StatusInternalServerError, "failed to load ai usage")
		return
	}

	var ledger *int64
	if micro, lerr := h.src.GetAIUsageMicroUSD(r.Context(), from.Format("2006-01")); lerr != nil {
		log.Printf("[ai-usage] read ledger month=%s: %v", month, lerr)
	} else {
		ledger = &micro
	}

	summary := arabicqa.BuildAIUsageSummary(entries, arabicqa.AIUsageSummaryInput{
		Month:          month,
		Now:            now,
		LedgerMicroUSD: ledger,
		CreditUSD:      h.cfg.MonthlyCreditUSD,
		SwitchUSD:      h.cfg.SwitchBudgetUSD,
		Pricing:        h.cfg.Pricing,
		RecentLimit:    recent,
		Truncated:      len(entries) >= aiUsageQueryLimit,
	})

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(summary)
}
