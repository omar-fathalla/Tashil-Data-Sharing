package monthlysummary

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// TextGenerator is an injectable Gemini (or stub) caller: prompt → plain Arabic text.
type TextGenerator func(ctx context.Context, model, prompt string) (string, error)

// Options control narrative generation for Attach.
type Options struct {
	// Generator, when set and UseMock is false, may produce an AI narrative.
	// Failures or ungrounded text fall back to the deterministic narrative.
	Generator TextGenerator
	Model     string
	// Cache, when set, makes AttachScoped serve the deterministic narrative immediately and
	// generate the AI narrative in the background (see cache.go). Attach/Build stay synchronous.
	Cache        *Cache
	UseMock      bool // force deterministic path; mapping_source stays "deterministic" (honest)
	ForceMockSrc bool // tests only: label mapping_source as mock while still using deterministic text
}

// Attach builds aggregates from kpis and a grounded Arabic narrative.
// Mutates kpis.MonthlySummary when kpis is non-nil. Safe no-op on nil.
func Attach(ctx context.Context, kpis *domain.ExecutiveKPIs, opts Options) *domain.MonthlySummaryNarrative {
	if kpis == nil {
		return nil
	}
	summary := Build(ctx, kpis, opts)
	kpis.MonthlySummary = summary
	return summary
}

// Build returns a monthly summary without requiring a mutable KPI pointer attach.
// It calls the generator synchronously when one is configured.
func Build(ctx context.Context, kpis *domain.ExecutiveKPIs, opts Options) *domain.MonthlySummaryNarrative {
	out, agg := buildDeterministic(kpis, opts)
	if !opts.aiEnabled() {
		return out
	}
	if ai, ok := generateAI(ctx, agg, opts); ok {
		applyAI(out, ai, opts.Model)
	}
	return out
}

// AttachScoped is Attach for request paths: with Options.Cache set it never waits for the model.
// It returns the cached AI narrative when one exists for (scope, aggregates, model); otherwise the
// deterministic narrative, and the AI narrative is generated in the background for the next load.
// scope must identify tenant + filters. Without a Cache it behaves exactly like Attach.
func AttachScoped(ctx context.Context, kpis *domain.ExecutiveKPIs, opts Options, scope string) *domain.MonthlySummaryNarrative {
	if kpis == nil {
		return nil
	}
	if opts.Cache == nil {
		return Attach(ctx, kpis, opts)
	}
	out, agg := buildDeterministic(kpis, opts)
	kpis.MonthlySummary = out
	if !opts.aiEnabled() {
		return out
	}
	key := cacheKey(scope, opts.Model, agg)
	if ai, found := opts.Cache.lookup(key); found {
		if ai.narrativeAR != "" {
			applyAI(out, ai, opts.Model)
		}
		return out
	}
	opts.Cache.fill(key, func(bg context.Context) (aiNarrative, bool) {
		return generateAI(bg, agg, opts)
	})
	return out
}

func (o Options) aiEnabled() bool {
	return !o.UseMock && o.Generator != nil && strings.TrimSpace(o.Model) != ""
}

func buildDeterministic(kpis *domain.ExecutiveKPIs, opts Options) (*domain.MonthlySummaryNarrative, domain.MonthlySummaryAggregates) {
	agg := BuildAggregates(kpis)
	det := DeterministicNarrateAR(agg)
	out := &domain.MonthlySummaryNarrative{
		NarrativeAR:   det,
		Aggregates:    agg,
		MappingSource: SourceDeterministic,
		Confidence:    Confidence(agg),
		Grounded:      Grounded(det, agg),
	}
	if opts.ForceMockSrc {
		out.MappingSource = SourceMock
	}
	return out, agg
}

// aiNarrative is a validated, claims-built narrative (never raw model prose).
type aiNarrative struct {
	narrativeAR string
}

// generateAI asks the model and returns a narrative only when it passes the grounding checks.
func generateAI(ctx context.Context, agg domain.MonthlySummaryAggregates, opts Options) (aiNarrative, bool) {
	raw, err := opts.Generator(ctx, opts.Model, buildGeminiPrompt(agg))
	if err != nil || strings.TrimSpace(raw) == "" {
		return aiNarrative{}, false
	}
	payload, err := ParseAIPayload(raw)
	if err != nil {
		// Free-form prose without structured claims → deterministic only.
		return aiNarrative{}, false
	}
	if !AcceptAIClaims(payload.NarrativeAR, payload.Claims, agg) {
		// Honesty: fabricated claim keys OR fabricated numbers in narrative_ar
		// (even when claims are valid) → deterministic fallback.
		return aiNarrative{}, false
	}
	// Ship narrative rebuilt ONLY from validated claims — never model prose.
	return aiNarrative{narrativeAR: NarrateFromClaims(payload.Claims, agg)}, true
}

func applyAI(out *domain.MonthlySummaryNarrative, ai aiNarrative, model string) {
	out.NarrativeAR = ai.narrativeAR
	out.MappingSource = SourceAI
	out.ModelUsed = model
	out.Grounded = true
}

func buildGeminiPrompt(agg domain.MonthlySummaryAggregates) string {
	facts, _ := json.MarshalIndent(agg, "", "  ")
	return fmt.Sprintf(`أنت محلل مبيعات تجزئة. أعد JSON فقط (بدون Markdown) بالشكل:
{"narrative_ar":"...","claims":[{"key":"total_revenue","number":0},{"key":"total_units","number":0},{"key":"top_chain","name":"..."}]}

القواعد الصارمة:
1) claims يجب أن تطابق JSON الحقائق حرفياً — لا تختلق مفاتيح أو أرقاماً أو أسماء.
2) المفاتيح المسموحة فقط: total_revenue, total_units, revenue_mom_pct, units_mom_pct, revenue_yoy_pct, market_share_pct, active_stores, top_chain, top_product, top_category, prior_month_key, current_month_key, prior_month_revenue.
3) narrative_ar للتحقق فقط ويجب ألا يحتوي أي رقم غير موجود في الحقائق؛ النص النهائي يُبنى من claims فقط على الخادم.
4) أي ادعاء غير موجود في الحقائق مرفوض.
5) إذا كانت yoy_available = false فلا توجد بيانات للعام السابق: لا تذكر revenue_yoy_pct ولا أي تغير سنوي.

JSON الحقائق المحسوبة مسبقاً:
%s`, string(facts))
}

func sanitizeNarrative(s string) string {
	s = strings.TrimSpace(s)
	s = strings.TrimPrefix(s, "```")
	s = strings.TrimSuffix(s, "```")
	return strings.TrimSpace(s)
}
