package handlers

import (
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"sort"
	"strconv"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/monthlysummary"
)

// AnalyticsHandler serves high-speed OLAP aggregates to Flutter Web.
type AnalyticsHandler struct {
	bqRepo             bigquery.Repository
	records            bqsink.RecordsQuerier
	sellIn             SellInTotalsQuerier
	competitiveMonthly bqsink.CompetitiveMonthlyQuerier
	targetBreakdown    bqsink.TargetBreakdownQuerier
	monthlySummaryOpts monthlysummary.Options
}

// NewAnalyticsHandler creates a new AnalyticsHandler.
func NewAnalyticsHandler(bqRepo bigquery.Repository) *AnalyticsHandler {
	return &AnalyticsHandler{bqRepo: bqRepo}
}

// WithMonthlySummary configures Phase C automatic monthly narrative generation.
func (h *AnalyticsHandler) WithMonthlySummary(opts monthlysummary.Options) *AnalyticsHandler {
	h.monthlySummaryOpts = opts
	return h
}

// HandleExecutiveSummary serves GET /api/v1/analytics/executive-summary (and /api/v1/analytics/executive).
func (h *AnalyticsHandler) HandleExecutiveSummary(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	scopeChain, _, ok := readScope(w, r)
	if !ok {
		return
	}

	q := r.URL.Query()
	period := q.Get("period")
	if period == "" {
		period = "MTD"
	}
	startDate := q.Get("start_date")
	endDate := q.Get("end_date")
	chain := scopedChain(q.Get("chain"), scopeChain)
	if startDate == "" && endDate == "" {
		yr, _ := strconv.Atoi(q.Get("year"))
		mo, _ := strconv.Atoi(q.Get("month"))
		if s, e, ok := yearMonthRange(yr, mo); ok {
			startDate, endDate, period = s, e, "CUSTOM"
		}
	}

	kpis, err := h.bqRepo.GetExecutiveKPIs(r.Context(), tenantID, period, startDate, endDate, chain)
	if err != nil {
		http.Error(w, `{"error":"failed to compute executive KPIs"}`, http.StatusInternalServerError)
		return
	}

	// Chain KAM: other chains are removed, not just renamed (their shares would still leak).
	if scopeChain != "" {
		kpis.ChainShares = keepChainShares(kpis.ChainShares, scopeChain)
		kpis.AvailableChains = keepChainShares(kpis.AvailableChains, scopeChain)
	}

	// Phase C: attach Arabic monthly narrative grounded only in the KPI numbers above.
	// Runs after chain scoping so other chains are not narrated for Chain KAM.
	// With a narrative cache configured this never waits for Gemini: it serves the cached AI text or
	// the deterministic text and fills the cache in the background.
	scope := strings.Join([]string{tenantID, period, startDate, endDate, chain, scopeChain}, "|")
	monthlysummary.AttachScoped(r.Context(), kpis, h.monthlySummaryOpts, scope)

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(kpis)
}

// PaginatedRecordsResponse formats data table payload along with full-dataset KPI aggregations.
type PaginatedRecordsResponse struct {
	Records                  interface{}                `json:"records"`
	TotalCount               int                        `json:"total_count"`
	Limit                    int                        `json:"limit"`
	Offset                   int                        `json:"offset"`
	TotalNetRevenue          float64                    `json:"total_net_revenue"`
	TotalUnitsSold           int                        `json:"total_units_sold"`
	TotalCartonsSold         float64                    `json:"total_cartons_sold"`
	TotalFactoryCost         float64                    `json:"total_factory_cost"`
	TotalRetailerGrossProfit float64                    `json:"total_retailer_gross_profit"`
	AvgRetailerMarginPct     float64                    `json:"avg_retailer_margin_pct"`
	ActiveStoresCount        int                        `json:"active_stores_count"`
	ActiveSKUsCount          int                        `json:"active_skus_count"`
	MatchedSKUsCount         int                        `json:"matched_skus_count"`
	MinDate                  string                     `json:"min_date"`
	MaxDate                  string                     `json:"max_date"`
	TopBranchName            string                     `json:"top_branch_name"`
	TopBranchRevenue         float64                    `json:"top_branch_revenue"`
	SKUSummaries             []domain.SellOutSKUSummary `json:"sku_summaries"`
	// CostAvailableFrom (YYYY-MM-DD) is the price list's effective date; earlier months have no cost.
	CostAvailableFrom string `json:"cost_available_from,omitempty"`
	// CostCoverageFrom/To (YYYY-MM) are the first and last months with a cost: the factory cost,
	// gross profit and margin totals cover only those months.
	CostCoverageFrom string `json:"cost_coverage_from,omitempty"`
	CostCoverageTo   string `json:"cost_coverage_to,omitempty"`
	// CompetitorNoteAR is set when a branch filter hid competitor / full-market rows (they exist
	// at chain level only).
	CompetitorNoteAR string `json:"competitor_note_ar,omitempty"`
	// ChainsWithoutDiscountProfile are the chain keys in view priced with the default terms (no saved
	// profile); the page shows a note for them.
	ChainsWithoutDiscountProfile []string `json:"chains_without_discount_profile,omitempty"`
}

// chainDefaultTermsSource reports which chains have no saved discount profile.
type chainDefaultTermsSource interface {
	ChainsWithoutDiscountProfile(tenantID string, chains []string) []string
}

// chainsWithoutProfile is the repository's answer for the chains in view (nil when it cannot tell).
func (h *AnalyticsHandler) chainsWithoutProfile(tenantID string, chains []string) []string {
	if cp, ok := h.bqRepo.(chainDefaultTermsSource); ok && len(chains) > 0 {
		return cp.ChainsWithoutDiscountProfile(tenantID, chains)
	}
	return nil
}

// maxRecordsPageSize caps one explorer page; larger requests get this many rows, not the default.
const maxRecordsPageSize = 500

// recordsFilterFromRequest reads the Sell-Out explorer filter (shared by the page and the export).
// scopeChain (from readScope) replaces any requested chain.
func (h *AnalyticsHandler) recordsFilterFromRequest(r *http.Request, tenantID, scopeChain string) bigquery.RecordFilter {
	q := r.URL.Query()
	startDate := q.Get("start_date")
	endDate := q.Get("end_date")
	yr, _ := strconv.Atoi(q.Get("year"))
	mo, _ := strconv.Atoi(q.Get("month"))
	if startDate == "" && endDate == "" {
		if s, e, ok := yearMonthRange(yr, mo); ok {
			startDate, endDate = s, e
		}
	}
	filter := bigquery.RecordFilter{
		RetailerChain: scopedChain(q.Get("chain"), scopeChain),
		StoreID:       q.Get("store_id"),
		Category:      q.Get("category"),
		Supplier:      q.Get("supplier"),
		SearchQuery:   q.Get("q"),
		StartDate:     startDate,
		EndDate:       endDate,
	}
	h.guardBranchCompetitors(tenantID, &filter)
	return filter
}

// competitorScopeSource is implemented by repositories that know, per chain x month, whether the
// stored competitor rows are branch-level (bigquery.Client). Without it every period is legacy.
type competitorScopeSource interface {
	CompetitorScopeIndex(tenantID string) *domain.CompetitorScopeIndex
}

// competitorBranchLevel is true when the whole requested period of the filter's chain holds
// branch-level competitor rows (domain.CompetitorBranchLevel for every chain x month with competitor
// data). Legacy and mixed periods are false, which keeps the chain-level behaviour.
func (h *AnalyticsHandler) competitorBranchLevel(tenantID string, f bigquery.RecordFilter) bool {
	src, ok := h.bqRepo.(competitorScopeSource)
	if !ok {
		return false
	}
	months := domain.MonthsBetween(f.StartDate, f.EndDate)
	if months == nil {
		return false
	}
	return src.CompetitorScopeIndex(tenantID).BranchLevelPeriod(f.RetailerChain, months)
}

// guardBranchCompetitors keeps legacy competitor / full-market rows out of a branch view. A legacy
// competitor row holds the chain total of a product-month on one branch, so it would be shown as
// that branch's data. When the requested period is branch-level nothing is hidden. Otherwise, with a
// branch filter, the supplier filter is narrowed to own-brand rows (full market), or to nothing (a
// named competitor), and the response carries the Arabic note.
func (h *AnalyticsHandler) guardBranchCompetitors(tenantID string, f *bigquery.RecordFilter) {
	if domain.IsAllStoreFilter(f.StoreID) || domain.IsOwnSupplierFilter(f.Supplier) {
		return
	}
	if h.competitorBranchLevel(tenantID, *f) {
		return
	}
	f.CompetitorsHiddenForBranch = true
	if domain.IsAllMarketSupplierFilter(f.Supplier) {
		f.Supplier = "own"
		return
	}
	f.ExcludeAll = true
}

func competitorNote(f bigquery.RecordFilter) string {
	if f.CompetitorsHiddenForBranch {
		return domain.CompetitorChainOnlyNoteAR
	}
	return ""
}

// HandleRecords serves GET /api/v1/analytics/records.
func (h *AnalyticsHandler) HandleRecords(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}
	showCost := requestCanSeeCost(r)

	q := r.URL.Query()
	limit, _ := strconv.Atoi(q.Get("limit"))
	if limit <= 0 {
		limit = 50
	} else if limit > maxRecordsPageSize {
		limit = maxRecordsPageSize
	}
	offset, _ := strconv.Atoi(q.Get("offset"))
	if offset < 0 {
		offset = 0
	}
	filter := h.recordsFilterFromRequest(r, tenantID, scopeChain)

	// The BigQuery path has no store-region filter, so region-scoped callers use memory.
	if scopeRegion == "" && !filter.ExcludeAll {
		if resp, ok := h.recordsFromBigQuery(r.Context(), tenantID, filter, limit, offset); ok {
			if !showCost {
				redactRecordsCost(resp)
			}
			resp.CompetitorNoteAR = competitorNote(filter)
			setRecordsSource(w, "bigquery")
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(resp)
			return
		}
	}
	setRecordsSource(w, "memory")

	allMatched, total, err := h.bqRepo.GetSellOutRecords(r.Context(), tenantID, filter)
	if err != nil {
		http.Error(w, `{"error":"failed to query sell out records"}`, http.StatusInternalServerError)
		return
	}
	if scopeRegion != "" {
		allMatched = filterSellOutByRegion(allMatched, scopeRegion)
		total = len(allMatched)
	}

	type skuAggBucket struct {
		summary domain.SellOutSKUSummary
		stores  map[string]bool
	}

	var totalRev float64
	var totalUnits int
	var totalCartons float64
	var totalFactoryCost float64
	var totalGrossProfit float64
	var matchedRevForMargin float64
	storesSet := make(map[string]bool)
	skusSet := make(map[string]bool)
	matchedSKUsSet := make(map[string]bool)
	branchRev := make(map[string]float64)
	branchNames := make(map[string]string)
	skuBuckets := make(map[string]*skuAggBucket)
	minDate := ""
	maxDate := ""
	var coverage domain.CostCoverage
	var viewChains []string
	seenChains := map[string]bool{}

	for _, rec := range allMatched {
		if !seenChains[rec.RetailerChain] {
			seenChains[rec.RetailerChain] = true
			viewChains = append(viewChains, rec.RetailerChain)
		}
		totalRev += rec.NetRevenue
		totalUnits += rec.QuantitySold
		totalCartons += rec.CartonsSold
		if rec.TotalFactoryCost > 0 {
			coverage.Add(rec.TransactionDate)
			totalFactoryCost += rec.TotalFactoryCost
			totalGrossProfit += rec.RetailerGrossProfit
			matchedRevForMargin += rec.NetRevenue
		}

		storeKey := rec.StoreID
		if storeKey == "" {
			storeKey = rec.StoreName
		}
		if k := domain.ActiveStoreKey(rec.StoreID, rec.StoreName); k != "" {
			storesSet[k] = true
		}
		if storeKey != "" {
			branchRev[storeKey] += rec.NetRevenue
			if rec.StoreName != "" {
				branchNames[storeKey] = rec.StoreName
			} else {
				branchNames[storeKey] = storeKey
			}
		}
		skuKey := rec.Barcode
		if skuKey == "" {
			skuKey = rec.ItemCode
		}
		if skuKey == "" {
			skuKey = rec.SKUName
		}
		if skuKey != "" {
			skusSet[skuKey] = true
			if rec.ItemCode != "" {
				matchedSKUsSet[skuKey] = true
			}
		}
		if rec.TransactionDate != "" {
			if minDate == "" || rec.TransactionDate < minDate {
				minDate = rec.TransactionDate
			}
			if maxDate == "" || rec.TransactionDate > maxDate {
				maxDate = rec.TransactionDate
			}
		}

		groupKey := rec.ItemCode
		if groupKey == "" {
			groupKey = rec.Barcode
		}
		if groupKey == "" {
			groupKey = rec.SKUName
		}
		if groupKey != "" {
			b, exists := skuBuckets[groupKey]
			if !exists {
				rawName := rec.RetailerRawSKUName
				if rawName == "" {
					rawName = rec.SKUName
				}
				b = &skuAggBucket{
					summary: domain.SellOutSKUSummary{
						ItemCode:             rec.ItemCode,
						Barcode:              rec.Barcode,
						SKUName:              rec.SKUName,
						RetailerRawSKUName:   rawName,
						Brand:                domain.InferBrandFromItemName(rec.SKUName, rec.Category),
						Category:             rec.Category,
						ItemType:             rec.ItemType,
						UnitsPerCarton:       rec.UnitsPerCarton,
						OfficialConsumerRSP:  rec.RecommendedPrice,
						CartonPriceInclVAT:   rec.CartonPriceInclVAT,
						FactoryUnitCost:      rec.FactoryUnitCost,
						NetCartonInvoiceCost: rec.NetCartonInvoiceCost,
						InvoiceDiscountPct:   rec.InvoiceDiscountPct,
					},
					stores: make(map[string]bool),
				}
				skuBuckets[groupKey] = b
			} else {
				if b.summary.ItemCode == "" && rec.ItemCode != "" {
					b.summary.ItemCode = rec.ItemCode
				}
				if b.summary.Barcode == "" && rec.Barcode != "" {
					b.summary.Barcode = rec.Barcode
				}
				if b.summary.OfficialConsumerRSP <= 0 && rec.RecommendedPrice > 0 {
					b.summary.OfficialConsumerRSP = rec.RecommendedPrice
				}
				if b.summary.FactoryUnitCost <= 0 && rec.FactoryUnitCost > 0 {
					b.summary.FactoryUnitCost = rec.FactoryUnitCost
				}
				if b.summary.CartonPriceInclVAT <= 0 && rec.CartonPriceInclVAT > 0 {
					b.summary.CartonPriceInclVAT = rec.CartonPriceInclVAT
				}
				if b.summary.NetCartonInvoiceCost <= 0 && rec.NetCartonInvoiceCost > 0 {
					b.summary.NetCartonInvoiceCost = rec.NetCartonInvoiceCost
				}
				if b.summary.UnitsPerCarton <= 0 && rec.UnitsPerCarton > 0 {
					b.summary.UnitsPerCarton = rec.UnitsPerCarton
				}
			}
			b.summary.TotalUnitsSold += rec.QuantitySold
			b.summary.TotalCartonsSold += rec.CartonsSold
			b.summary.TotalNetRevenue += rec.NetRevenue
			if rec.FactoryUnitCost > 0 {
				b.summary.CostedUnitsSold += rec.QuantitySold
				b.summary.CostedNetRevenue += rec.NetRevenue
			}
			if k := domain.ActiveStoreKey(rec.StoreID, rec.StoreName); k != "" {
				b.stores[k] = true
			}
		}
	}

	skuSummaries := make([]domain.SellOutSKUSummary, 0, len(skuBuckets))
	for _, b := range skuBuckets {
		s := b.summary
		s.ActiveStoresCount = len(b.stores)
		finalizeSKUSummary(&s)
		skuSummaries = append(skuSummaries, s)
	}

	sort.Slice(skuSummaries, func(i, j int) bool {
		if skuSummaries[i].TotalNetRevenue != skuSummaries[j].TotalNetRevenue {
			return skuSummaries[i].TotalNetRevenue > skuSummaries[j].TotalNetRevenue
		}
		return skuSummaries[i].SKUName < skuSummaries[j].SKUName
	})

	avgMarginPct := 0.0
	if matchedRevForMargin > 0 {
		avgMarginPct = math.Round(((totalGrossProfit/matchedRevForMargin)*100)*100) / 100
	}

	topBranchName := ""
	topBranchRev := 0.0
	for k, rev := range branchRev {
		if rev > topBranchRev {
			topBranchRev = rev
			topBranchName = branchNames[k]
		}
	}

	pageRecords := make([]domain.SellOutFact, 0)
	if offset < len(allMatched) {
		end := offset + limit
		if end > len(allMatched) {
			end = len(allMatched)
		}
		pageRecords = allMatched[offset:end]
	}

	resp := PaginatedRecordsResponse{
		Records:                  pageRecords,
		TotalCount:               total,
		Limit:                    limit,
		Offset:                   offset,
		TotalNetRevenue:          math.Round(totalRev*100) / 100,
		TotalUnitsSold:           totalUnits,
		TotalCartonsSold:         math.Round(totalCartons*100) / 100,
		TotalFactoryCost:         math.Round(totalFactoryCost*100) / 100,
		TotalRetailerGrossProfit: math.Round(totalGrossProfit*100) / 100,
		AvgRetailerMarginPct:     avgMarginPct,
		ActiveStoresCount:        len(storesSet),
		ActiveSKUsCount:          len(skusSet),
		MatchedSKUsCount:         len(matchedSKUsSet),
		MinDate:                  minDate,
		MaxDate:                  maxDate,
		TopBranchName:            topBranchName,
		TopBranchRevenue:         math.Round(topBranchRev*100) / 100,
		SKUSummaries:             skuSummaries,
		CostCoverageFrom:         coverage.From,
		CostCoverageTo:           coverage.To,
		CompetitorNoteAR:         competitorNote(filter),
	}
	if cs, ok := h.bqRepo.(sellOutCostSource); ok {
		resp.CostAvailableFrom = cs.ProductMasterEffectiveFrom(tenantID)
	}
	resp.ChainsWithoutDiscountProfile = h.chainsWithoutProfile(tenantID, viewChains)
	if !showCost {
		redactRecordsCost(&resp)
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(resp)
}

// parseOptionalInt reads an optional integer query value ("" → 0).
func parseOptionalInt(raw string) (int, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return 0, true
	}
	v, err := strconv.Atoi(raw)
	return v, err == nil
}

func writeStoreMatrixBadRequest(w http.ResponseWriter, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusBadRequest)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

// HandleStoreMatrix serves GET /api/v1/analytics/store-matrix.
//
// Response: {stores, unallocated, period, total, chains, tiers, tier_rule}
// (domain.StoreMatrixResult). year=latest picks the latest year with data; an
// absent year means all years.
func (h *AnalyticsHandler) HandleStoreMatrix(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	q := r.URL.Query()
	latest := strings.EqualFold(strings.TrimSpace(q.Get("year")), "latest")
	yr := 0
	if !latest {
		v, ok := parseOptionalInt(q.Get("year"))
		if !ok {
			writeStoreMatrixBadRequest(w, "السنة غير صحيحة")
			return
		}
		yr = v
	}
	mo, ok := parseOptionalInt(q.Get("month"))
	if !ok {
		writeStoreMatrixBadRequest(w, "الشهر غير صحيح")
		return
	}
	sm, ok := parseOptionalInt(q.Get("same_months_as"))
	if !ok {
		writeStoreMatrixBadRequest(w, "سنة المقارنة غير صحيحة")
		return
	}
	startDate := strings.TrimSpace(q.Get("start_date"))
	endDate := strings.TrimSpace(q.Get("end_date"))
	if err := domain.ValidateStoreMatrixPeriod(yr, mo, sm, startDate, endDate); err != nil {
		writeStoreMatrixBadRequest(w, err.Error())
		return
	}

	filter := bigquery.StoreMatrixFilter{
		Region:           q.Get("region"),
		Tier:             q.Get("tier"),
		RetailerChain:    q.Get("chain"),
		Brand:            strings.TrimSpace(q.Get("brand")),
		Year:             yr,
		Month:            mo,
		StartDate:        startDate,
		EndDate:          endDate,
		SameMonthsAsYear: sm,
		LatestYear:       latest,
	}

	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}
	if scopeChain != "" {
		filter.RetailerChain = scopeChain
		filter.ScopeChain = scopeChain
	}
	if scopeRegion != "" {
		filter.Region = scopeRegion
	}

	res, err := h.bqRepo.GetStoreMatrix(r.Context(), tenantID, filter)
	if err != nil {
		http.Error(w, `{"error":"failed to compute store matrix"}`, http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(res)
}

// HandleStoreMatrixMatchedMonths serves GET /api/v1/analytics/store-matrix/matched-months.
// It lists the calendar months present in both year and comp_year (chain-scoped) — the exact
// window store-matrix applies for like-for-like YoY when no month is picked.
func (h *AnalyticsHandler) HandleStoreMatrixMatchedMonths(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}
	q := r.URL.Query()
	year, _ := strconv.Atoi(q.Get("year"))
	compYear, _ := strconv.Atoi(q.Get("comp_year"))
	if year <= 0 || compYear <= 0 {
		http.Error(w, `{"error":"year and comp_year are required"}`, http.StatusBadRequest)
		return
	}
	scopeChain, _, ok := readScope(w, r)
	if !ok {
		return
	}
	chain := scopedChain(q.Get("chain"), scopeChain)
	months, err := h.bqRepo.MatchedYoYMonths(r.Context(), tenantID, chain, year, compYear)
	if err != nil {
		http.Error(w, `{"error":"failed to compute matched months"}`, http.StatusInternalServerError)
		return
	}
	if months == nil {
		months = []int{}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"year": year, "comp_year": compYear, "months": months,
	})
}

// PaginatedPricingComplianceResponse formats paginated pricing compliance items with summary KPIs, available categories, and monthly price elasticity points.
type PaginatedPricingComplianceResponse struct {
	Items               []domain.PricingComplianceItem       `json:"items"`
	TotalCount          int                                  `json:"total_count"`
	SummaryTotalCount   int                                  `json:"summary_total_count"`
	Limit               int                                  `json:"limit"`
	Offset              int                                  `json:"offset"`
	CompliantCount      int                                  `json:"compliant_count"`
	ViolationCount      int                                  `json:"violation_count"`
	ComplianceRatePct   float64                              `json:"compliance_rate_pct"`
	AvgPromoUpliftPct   float64                              `json:"avg_promo_uplift_pct"`
	AvailableCategories []string                             `json:"available_categories"`
	MonthlyElasticity   []domain.MonthlyPriceElasticityPoint `json:"monthly_elasticity,omitempty"`
	ElasticitySummary   *domain.PriceElasticitySummary       `json:"elasticity_summary,omitempty"`
	// ChainsWithoutDiscountProfile: chains in view whose cost / margin use the default terms.
	ChainsWithoutDiscountProfile []string `json:"chains_without_discount_profile,omitempty"`
}

// HandlePricingCompliance serves GET /api/v1/analytics/pricing-compliance.
func (h *AnalyticsHandler) HandlePricingCompliance(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	q := r.URL.Query()
	violationOnlyStr := q.Get("violation_only")
	violationOnly := violationOnlyStr == "true" || violationOnlyStr == "1"
	promoOnlyStr := q.Get("promo_only")
	promoOnly := promoOnlyStr == "true" || promoOnlyStr == "1"

	year, _ := strconv.Atoi(q.Get("year"))
	month, _ := strconv.Atoi(q.Get("month"))
	startDate := q.Get("start_date")
	endDate := q.Get("end_date")

	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}
	showCost := requestCanSeeCost(r)
	effectiveChain := scopedChain(q.Get("chain"), scopeChain)

	limitStr := q.Get("limit")
	offsetStr := q.Get("offset")
	searchQuery := strings.TrimSpace(q.Get("q"))
	if searchQuery == "" {
		searchQuery = strings.TrimSpace(q.Get("search"))
	}
	isPaginatedRequest := limitStr != "" || offsetStr != ""

	if !isPaginatedRequest {
		filter := bigquery.PricingComplianceFilter{
			RetailerChain: effectiveChain,
			Category:      q.Get("category"),
			SearchQuery:   searchQuery,
			ViolationOnly: violationOnly,
			PromoOnly:     promoOnly,
			Year:          year,
			Month:         month,
			StartDate:     startDate,
			EndDate:       endDate,
		}
		items, err := h.bqRepo.GetPricingCompliance(r.Context(), tenantID, filter)
		if err != nil {
			http.Error(w, `{"error":"failed to compute pricing compliance"}`, http.StatusInternalServerError)
			return
		}
		if scopeRegion != "" {
			items = filterPricingByRegion(items, scopeRegion)
		}
		if !showCost {
			items = redactPricingCost(items)
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(items)
		return
	}

	limit, _ := strconv.Atoi(limitStr)
	if limit <= 0 {
		limit = 25
	} else if limit > maxRecordsPageSize {
		limit = maxRecordsPageSize
	}
	offset, _ := strconv.Atoi(offsetStr)
	if offset < 0 {
		offset = 0
	}

	allChainItems, err := h.bqRepo.GetPricingCompliance(r.Context(), tenantID, bigquery.PricingComplianceFilter{
		RetailerChain: effectiveChain,
		Year:          year,
		Month:         month,
		StartDate:     startDate,
		EndDate:       endDate,
	})
	if err != nil {
		http.Error(w, `{"error":"failed to compute pricing compliance"}`, http.StatusInternalServerError)
		return
	}
	if scopeRegion != "" {
		allChainItems = filterPricingByRegion(allChainItems, scopeRegion)
	}

	catSeen := make(map[string]bool)
	availableCategories := make([]string, 0)
	for _, item := range allChainItems {
		normCat := domain.NormalizeProductCategory(item.Category)
		if normCat != "" && !catSeen[normCat] {
			catSeen[normCat] = true
			availableCategories = append(availableCategories, normCat)
		}
	}

	targetCat := domain.NormalizeProductCategory(q.Get("category"))
	hasCatFilter := targetCat != "" && targetCat != "all" && targetCat != "الكل"

	categoryItems := make([]domain.PricingComplianceItem, 0, len(allChainItems))
	for _, item := range allChainItems {
		item.Category = domain.NormalizeProductCategory(item.Category)
		if hasCatFilter && item.Category != targetCat {
			continue
		}
		categoryItems = append(categoryItems, item)
	}

	summaryTotal := len(categoryItems)
	compliantCount := 0
	violationCount := 0
	promoSum := 0.0
	promoCount := 0
	for _, item := range categoryItems {
		if item.ViolationType == "compliant" {
			compliantCount++
		} else {
			violationCount++
		}
		if item.IsPromoActive && item.PromoUpliftPct > 0 {
			promoSum += item.PromoUpliftPct
			promoCount++
		}
	}
	complianceRate := 100.0
	if summaryTotal > 0 {
		complianceRate = math.Round((float64(compliantCount)/float64(summaryTotal))*1000.0) / 10.0
	}
	avgPromoUplift := 0.0
	if promoCount > 0 {
		avgPromoUplift = math.Round((promoSum/float64(promoCount))*10.0) / 10.0
	}

	filteredItems := make([]domain.PricingComplianceItem, 0, len(categoryItems))
	for _, item := range categoryItems {
		if violationOnly && item.ViolationType == "compliant" {
			continue
		}
		if promoOnly && !item.IsPromoActive {
			continue
		}
		if searchQuery != "" {
			if !domain.MatchesProductSearchQuery(searchQuery, item.ItemCode, item.Barcode, item.SKUName, "", item.Category, "") {
				continue
			}
		}
		filteredItems = append(filteredItems, item)
	}

	totalCount := len(filteredItems)
	pageItems := make([]domain.PricingComplianceItem, 0)
	if offset < totalCount {
		end := offset + limit
		if end > totalCount {
			end = totalCount
		}
		pageItems = filteredItems[offset:end]
	}

	if !showCost {
		pageItems = redactPricingCost(pageItems)
	}

	// Elasticity is chain-wide revenue with no region filter, so region-scoped callers do not get it.
	var elasticityPoints []domain.MonthlyPriceElasticityPoint
	var elasticitySummaryPtr *domain.PriceElasticitySummary
	if scopeRegion == "" {
		points, summary, _ := h.bqRepo.GetMonthlyPriceElasticity(r.Context(), tenantID, bigquery.PricingComplianceFilter{
			RetailerChain: effectiveChain,
			Category:      targetCat,
			Year:          year,
			Month:         month,
			StartDate:     startDate,
			EndDate:       endDate,
		})
		elasticityPoints, elasticitySummaryPtr = points, &summary
	}

	resp := PaginatedPricingComplianceResponse{
		Items:               pageItems,
		TotalCount:          totalCount,
		SummaryTotalCount:   summaryTotal,
		Limit:               limit,
		Offset:              offset,
		CompliantCount:      compliantCount,
		ViolationCount:      violationCount,
		ComplianceRatePct:   complianceRate,
		AvgPromoUpliftPct:   avgPromoUplift,
		AvailableCategories: availableCategories,
		MonthlyElasticity:   elasticityPoints,
		ElasticitySummary:   elasticitySummaryPtr,
	}
	if showCost {
		chains := make([]string, 0, len(categoryItems))
		for _, item := range categoryItems {
			chains = append(chains, item.RetailerChain)
		}
		resp.ChainsWithoutDiscountProfile = h.chainsWithoutProfile(tenantID, chains)
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(resp)
}

// HandleGetProductMaster serves GET /api/v1/product-master to return the canonical Adeco Product Master & Price List.
func (h *AnalyticsHandler) HandleGetProductMaster(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}
	scopeChain, _, ok := readScope(w, r)
	if !ok {
		return
	}

	q := r.URL.Query()
	prefix := strings.TrimSpace(q.Get("prefix"))
	if prefix == "" {
		prefix = strings.TrimSpace(q.Get("category"))
	}
	itemType := strings.TrimSpace(q.Get("item_type"))
	if itemType == "" {
		itemType = strings.TrimSpace(q.Get("type"))
	}
	searchQuery := strings.TrimSpace(q.Get("q"))
	if searchQuery == "" {
		searchQuery = strings.TrimSpace(q.Get("search"))
	}

	pullStatus := strings.TrimSpace(q.Get("pull_status"))
	if pullStatus == "" {
		pullStatus = strings.TrimSpace(q.Get("status"))
	}
	priceChange := strings.TrimSpace(q.Get("price_change"))

	summary, err := h.bqRepo.GetProductMaster(r.Context(), tenantID, bigquery.ProductMasterFilter{
		Prefix:        prefix,
		Brand:         strings.TrimSpace(q.Get("brand")),
		ItemType:      itemType,
		PackagingType: strings.TrimSpace(q.Get("packaging")),
		PullStatus:    pullStatus,
		PriceChange:   priceChange,
		SearchQuery:   searchQuery,
	})
	if err != nil {
		http.Error(w, `{"error":"failed to query product master"}`, http.StatusInternalServerError)
		return
	}
	summary = applyProductMasterRoleView(summary, scopeChain, requestCanSeeCost(r))

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(summary)
}

// HandleUpdateProductMasterItem serves PUT /api/v1/product-master/item to upsert a single SKU in the Product Master.
func (h *AnalyticsHandler) HandleUpdateProductMasterItem(w http.ResponseWriter, r *http.Request) {
	if _, ok := requireWriteRole(w, r, ingestWriteRoles); !ok {
		return
	}
	if r.Method != http.MethodPut && r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	var item domain.ProductMasterItem
	if err := json.NewDecoder(r.Body).Decode(&item); err != nil {
		http.Error(w, `{"error":"invalid json payload"}`, http.StatusBadRequest)
		return
	}

	if _, err := h.bqRepo.UpsertProductMasterItem(r.Context(), tenantID, item); err != nil {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusBadRequest)
		_ = json.NewEncoder(w).Encode(map[string]string{
			"error":   "upsert_failed",
			"message": err.Error(),
		})
		return
	}

	summary, err := h.bqRepo.GetProductMaster(r.Context(), tenantID, bigquery.ProductMasterFilter{})
	if err != nil {
		http.Error(w, `{"error":"failed to reload product master"}`, http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(summary)
}

// HandleCPFRDashboard serves GET /api/v1/analytics/cpfr for Sell-In vs. Sell-Out reconciliation,
// estimated inventory balances, smart replenishment PO generation, W1+W2 -> EXP forecasting,
// promotions & returns analytics, and field sales rep scorecards.
func (h *AnalyticsHandler) HandleCPFRDashboard(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	filter, bad := parseCPFRFilter(r.URL.Query())
	if bad != "" {
		writeCPFRError(w, http.StatusBadRequest, bad)
		return
	}
	if _, _, ok := readScope(w, r); !ok {
		return
	}
	applyCPFRRoleScope(r, &filter)
	// sections only trims the response: every section shares one cached computation per filter.
	sections, ok := bigquery.ParseCPFRSections(r.URL.Query().Get("sections"))
	if !ok {
		writeCPFRError(w, http.StatusBadRequest, "القسم المطلوب غير معروف")
		return
	}

	var payload *domain.CPFRDashboardPayload
	if cached, ok := h.bqRepo.(precomputedAnalytics); ok {
		// Served from the precomputed layer; recomputed only when a source changed.
		var version int64
		payload, version, err = cached.GetCPFRDashboardCached(r.Context(), tenantID, filter)
		w.Header().Set("X-Analytics-Version", strconv.FormatInt(version, 10))
	} else {
		payload, err = h.bqRepo.GetCPFRDashboard(r.Context(), tenantID, filter)
	}
	if err != nil {
		writeCPFRError(w, http.StatusInternalServerError, "تعذر حساب بيانات التوريد والتصريف. حاول تاني بعد شوية.")
		return
	}
	payload = bigquery.TrimCPFRPayload(payload, sections)

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(payload)
}

func writeCPFRError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]any{"error": msg})
}

// parseCPFRFilter validates GET /api/v1/analytics/cpfr.
//
// year: absent / 0 = every year in the monthly list (legacy callers), "latest" = latest year with
// data, else 2000..2100. month: absent / 0 = whole year, "latest" = latest month with data, else
// 1..12. lead_time_days 1..60, safety_stock_days 0..60 (absent = 4 / 7). po_limit: absent = 250,
// "all" or 0 = every row, else 1..100000. Bad values → Arabic message (400).
func parseCPFRFilter(q map[string][]string) (bigquery.CPFRFilter, string) {
	get := func(k string) string {
		if v := q[k]; len(v) > 0 {
			return strings.TrimSpace(v[0])
		}
		return ""
	}
	chain := get("chain")
	if chain == "" {
		chain = get("retailer_chain")
	}
	search := get("q")
	if search == "" {
		search = get("search")
	}
	f := bigquery.CPFRFilter{
		RetailerChain: chain,
		Sector:        get("sector"),
		RegionCode:    get("region"),
		Brand:         get("brand"),
		SalesRep:      get("rep"),
		StockStatus:   get("stock_status"),
		SearchQuery:   search,
	}
	switch y := get("year"); {
	case y == "" || y == "0":
	case strings.EqualFold(y, "latest"):
		f.LatestYear = true
	default:
		v, err := strconv.Atoi(y)
		if err != nil || v < 2000 || v > 2100 {
			return f, "السنة غير صحيحة"
		}
		f.Year = v
	}
	switch m := get("month"); {
	case m == "":
	case strings.EqualFold(m, "latest"):
		f.Month = bigquery.CPFRMonthLatest
	default:
		v, err := strconv.Atoi(m)
		if err != nil || v < 0 || v > 12 {
			return f, "الشهر غير صحيح"
		}
		f.Month = v
	}
	if v := get("lead_time_days"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 || n > 60 {
			return f, "مدة التوريد لازم تكون من 1 لـ 60 يوم"
		}
		f.LeadTimeDays = n
	}
	if v := get("safety_stock_days"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 0 || n > 60 {
			return f, "أيام مخزون الأمان لازم تكون من 0 لـ 60 يوم"
		}
		f.SafetyStockDays = n
	}
	switch v := get("po_limit"); {
	case v == "":
	case strings.EqualFold(v, "all") || v == "0":
		f.POLimit = -1
	default:
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 || n > 100000 {
			return f, "عدد صفوف أوامر التوريد غير صحيح"
		}
		f.POLimit = n
	}
	if st := strings.ToLower(f.StockStatus); st != "" && st != "all" && st != "الكل" {
		switch st {
		case "urgent_replenishment", "optimal", "overstock", "no_sales":
		default:
			return f, "حالة المخزون غير صحيحة"
		}
	}
	return f, ""
}

// applyCPFRRoleScope pins chain KAMs to their chain and field supervisors to their region, and
// hides financial detail (cost, margin, rep / manager names) from roles outside costRoles.
// Requests without claims (internal callers) are unscoped.
func applyCPFRRoleScope(r *http.Request, f *bigquery.CPFRFilter) {
	claims, ok := middleware.GetUserClaims(r.Context())
	if !ok || claims == nil {
		return
	}
	chain, region := middleware.ScopeOf(claims)
	if chain != "" {
		f.ScopeChain = chain
		f.RetailerChain = chain
	}
	if region != "" {
		f.ScopeRegion = region
		f.RegionCode = region
	}
	f.HideFinancials = !canSeeCost(claims.Role)
}

// yearMonthRange turns ?year=&month= into an inclusive YYYY-MM-DD range (string-compared dates).
func yearMonthRange(yr, mo int) (string, string, bool) {
	if yr <= 0 {
		return "", "", false
	}
	if mo > 0 && mo <= 12 {
		return fmt.Sprintf("%04d-%02d-01", yr, mo), fmt.Sprintf("%04d-%02d-31", yr, mo), true
	}
	return fmt.Sprintf("%04d-01-01", yr), fmt.Sprintf("%04d-12-31", yr), true
}
