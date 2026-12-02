package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

// sellInReturnsProvider is implemented by *bigquery.Client (cached + fast path).
type sellInReturnsProvider interface {
	GetSellInReturnsCached(ctx context.Context, tenantID string, filter bigquery.SellInReturnsFilter) (bigquery.SellInReturnsReport, error)
}

const (
	sellInReturnsNotReadyAR = "بيانات التوريد لسه مش جاهزة على الخادم (بتتحمل أو مفيش ملفات مرفوعة). جرّب تاني بعد شوية."
	sellInReturnsFailedAR   = "تعذّر حساب تقرير المرتجعات. جرّب تاني بعد شوية."
)

func writeSellInReturnsError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	if status == http.StatusServiceUnavailable {
		w.Header().Set("Retry-After", "10")
	}
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]any{"error": msg, "data_ready": status != http.StatusServiceUnavailable})
}

// parseSellInReturnsFilter validates the query. An absent year (or year=latest) means the
// latest year with data; a present year must be a real year, never 0 (that would merge years).
func parseSellInReturnsFilter(q map[string][]string) (bigquery.SellInReturnsFilter, string) {
	get := func(k string) string {
		if v := q[k]; len(v) > 0 {
			return strings.TrimSpace(v[0])
		}
		return ""
	}
	f := bigquery.SellInReturnsFilter{
		Chain:        get("chain"),
		Branch:       get("branch"),
		Product:      get("product"),
		ProductGroup: get("product_group"),
	}
	switch y := get("year"); {
	case y == "" || strings.EqualFold(y, "latest"):
		f.LatestYear = true
	default:
		v, err := strconv.Atoi(y)
		if err != nil || v < 2000 || v > 2100 {
			return f, "السنة غير صحيحة"
		}
		f.Year = v
	}
	if m := get("month"); m != "" {
		v, err := strconv.Atoi(m)
		if err != nil || v < 0 || v > 12 {
			return f, "الشهر غير صحيح"
		}
		f.Month = v
	}
	return f, ""
}

// HandleSellInReturns serves GET /api/v1/analytics/sell-in-returns (المرتجعات).
//
// Query: year (or latest / absent = latest year with data), month (1..12), chain, branch,
// product, product_group (exact keys from the response option lists). Chain KAMs are scoped to
// their chain and field supervisors to their region. Invalid year/month → 400 with an Arabic
// message; no Sell-In rows in memory → 503 (never an empty 200).
func (h *AnalyticsHandler) HandleSellInReturns(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	filter, bad := parseSellInReturnsFilter(r.URL.Query())
	if bad != "" {
		writeSellInReturnsError(w, http.StatusBadRequest, bad)
		return
	}
	if claims, ok := middleware.GetUserClaims(r.Context()); ok && claims != nil {
		if claims.Role == domain.RoleChainKAM && strings.TrimSpace(claims.AssignedChain) != "" {
			filter.ScopeChain = strings.TrimSpace(claims.AssignedChain)
			filter.Chain = filter.ScopeChain
		}
		if claims.Role == domain.RoleFieldSupervisor && strings.TrimSpace(claims.AssignedRegion) != "" {
			filter.Region = strings.TrimSpace(claims.AssignedRegion)
		}
	}

	var report bigquery.SellInReturnsReport
	if cached, ok := h.bqRepo.(sellInReturnsProvider); ok {
		report, err = cached.GetSellInReturnsCached(r.Context(), tenantID, filter)
	} else {
		var recs []domain.SellInRecord
		recs, _, err = h.bqRepo.GetSellInRecords(r.Context(), tenantID, bigquery.SellInRecordFilter{Limit: 0})
		if err == nil && len(recs) == 0 {
			err = bigquery.ErrSellInNotLoaded
		}
		if err == nil {
			report = bigquery.AggregateSellInReturns(recs, filter)
		}
	}
	switch {
	case errors.Is(err, bigquery.ErrSellInNotLoaded):
		writeSellInReturnsError(w, http.StatusServiceUnavailable, sellInReturnsNotReadyAR)
		return
	case err != nil:
		writeSellInReturnsError(w, http.StatusInternalServerError, sellInReturnsFailedAR)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(report)
}
