package handlers

import (
	"context"
	"log"
	"math"
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

// recordsBQTimeout bounds the BigQuery path; past it the request falls back to the in-memory path.
const recordsBQTimeout = 8 * time.Second

// WithRecordsQuerier lets /analytics/records compute totals, SKU summaries and the page in BigQuery.
// A nil querier keeps the in-memory path.
func (h *AnalyticsHandler) WithRecordsQuerier(q bqsink.RecordsQuerier) *AnalyticsHandler {
	h.records = q
	return h
}

func filterIsAll(s string) bool {
	s = strings.TrimSpace(s)
	return s == "" || strings.EqualFold(s, "all") || s == "الكل"
}

// recordsFromBigQuery answers the explorer from BigQuery. ok=false means "use the in-memory path":
// no querier, a search-text filter (still Go-side), a BigQuery error or timeout, or an empty
// BigQuery result (memory may still hold rows, e.g. right after an upload). Category is pushed
// into BigQuery via NormalizeProductCategory aliases so the explorer stays sub-second.
func (h *AnalyticsHandler) recordsFromBigQuery(ctx context.Context, tenantID string, f bigquery.RecordFilter, limit, offset int) (*PaginatedRecordsResponse, bool) {
	if h.records == nil || strings.TrimSpace(f.SearchQuery) != "" {
		return nil, false
	}
	c, cancel := context.WithTimeout(ctx, recordsBQTimeout)
	defer cancel()
	cost := h.sellOutCost(tenantID, f.RetailerChain)
	res, err := h.records.QuerySellOutRecords(c, bqsink.RecordsQuery{
		TenantID: tenantID, Chain: f.RetailerChain, Store: f.StoreID, Category: f.Category, Supplier: f.Supplier,
		StartDate: f.StartDate, EndDate: f.EndDate, Limit: limit, Offset: offset, CostFrom: cost.effectiveFrom,
	})
	if err != nil {
		log.Printf("WARN [records] BigQuery path failed, serving from memory: %v", err)
		return nil, false
	}
	if res.Totals.TotalCount == 0 {
		return nil, false
	}
	resp := buildRecordsResponseFromBQ(res, limit, offset, cost)
	resp.ChainsWithoutDiscountProfile = h.chainsWithoutProfile(tenantID, recordsViewChains(res, cost.defaultChain))
	return resp, true
}

// recordsViewChains are the chains a BigQuery explorer result covers: the filtered chain, else the
// chains of its SKU buckets and page rows.
func recordsViewChains(res *bqsink.RecordsResult, filterChain string) []string {
	if filterChain != "" {
		return []string{filterChain}
	}
	var out []string
	for _, b := range res.SKUs {
		for _, ch := range b.Chains {
			out = append(out, ch.Chain)
		}
	}
	for _, r := range res.Page {
		out = append(out, r.RetailerChain)
	}
	return out
}

// sellOutCostSource prices Sell-Out rows from the current price list and the chain's terms (net unit
// cost excl. VAT after the off-invoice rebate), so the explorer does not depend on cost columns
// materialised in BigQuery with an older formula.
type sellOutCostSource interface {
	SellOutUnitCostExclVAT(tenantID, chain, itemCode string) (float64, bool)
	ProductMasterEffectiveFrom(tenantID string) string
}

// recordsCost reprices BigQuery Sell-Out rows. A zero value keeps the stored cost columns.
type recordsCost struct {
	effectiveFrom string
	// defaultChain prices SKU buckets that carry no per-chain split (the filter's chain, else the
	// tenant's own chain).
	defaultChain string
	unitCost     func(chain, itemCode string) (float64, bool)
}

func (h *AnalyticsHandler) sellOutCost(tenantID, filterChain string) recordsCost {
	cs, ok := h.bqRepo.(sellOutCostSource)
	if !ok {
		return recordsCost{}
	}
	chain := ""
	if !filterIsAll(filterChain) {
		chain = strings.ToLower(strings.TrimSpace(filterChain))
	}
	return recordsCost{
		effectiveFrom: cs.ProductMasterEffectiveFrom(tenantID),
		defaultChain:  chain,
		unitCost: func(chain, code string) (float64, bool) {
			return cs.SellOutUnitCostExclVAT(tenantID, chain, code)
		},
	}
}

// skuUnitCost reprices one SKU bucket: each chain's costed units at that chain's unit cost, returned as
// the units-weighted unit cost (exactly the chain's cost when one chain sold it).
func (cost recordsCost) skuUnitCost(b bqsink.RecordsSKU) (float64, bool) {
	if len(b.Chains) == 0 || b.CostedUnits <= 0 {
		return cost.unitCost(cost.defaultChain, b.ItemCode)
	}
	if len(b.Chains) == 1 {
		return cost.unitCost(b.Chains[0].Chain, b.ItemCode)
	}
	var total float64
	var units int64
	for _, ch := range b.Chains {
		uc, loaded := cost.unitCost(ch.Chain, b.ItemCode)
		if !loaded {
			return 0, false
		}
		total += float64(ch.CostedUnits) * uc
		units += ch.CostedUnits
	}
	if units <= 0 {
		return cost.unitCost(cost.defaultChain, b.ItemCode)
	}
	return total / float64(units), true
}

func buildRecordsResponseFromBQ(res *bqsink.RecordsResult, limit, offset int, cost recordsCost) *PaginatedRecordsResponse {
	t := res.Totals
	summaries := make([]domain.SellOutSKUSummary, 0, len(res.SKUs))
	repriced := false
	var skuCost, skuGP, skuCostedRev float64
	for _, b := range res.SKUs {
		s := domain.SellOutSKUSummary{
			ItemCode:             b.ItemCode,
			Barcode:              b.Barcode,
			SKUName:              b.SKUName,
			RetailerRawSKUName:   b.RetailerRawSKUName,
			Brand:                domain.InferBrandFromItemName(b.SKUName, domain.NormalizeProductCategory(b.Category)),
			Category:             domain.NormalizeProductCategory(b.Category),
			ItemType:             b.ItemType,
			UnitsPerCarton:       b.UnitsPerCarton,
			OfficialConsumerRSP:  b.RecommendedPrice,
			CartonPriceInclVAT:   b.CartonPriceInclVAT,
			FactoryUnitCost:      b.FactoryUnitCost,
			NetCartonInvoiceCost: b.NetCartonInvoiceCost,
			InvoiceDiscountPct:   b.InvoiceDiscountPct,
			TotalUnitsSold:       int(b.UnitsSold),
			TotalCartonsSold:     b.CartonsSold,
			TotalNetRevenue:      b.NetRevenue,
			ActiveStoresCount:    b.Stores,
			CostedUnitsSold:      int(b.CostedUnits),
			CostedNetRevenue:     b.CostedRevenue,
		}
		if cost.effectiveFrom == "" {
			s.CostedUnitsSold, s.CostedNetRevenue = s.TotalUnitsSold, s.TotalNetRevenue
		}
		if cost.unitCost != nil {
			if uc, loaded := cost.skuUnitCost(b); loaded {
				s.FactoryUnitCost = uc
				repriced = true
			}
		}
		finalizeSKUSummary(&s)
		if s.CostAvailable {
			skuCost += s.TotalFactoryCost
			skuGP += s.RetailerGrossProfit
			skuCostedRev += s.CostedNetRevenue
		}
		summaries = append(summaries, s)
	}
	coverage := domain.CostCoverage{From: t.CostFrom, To: t.CostTo}
	if repriced {
		t.FactoryCost, t.GrossProfit, t.MatchedRevForMargin = skuCost, skuGP, skuCostedRev
		coverage = repricedCoverage(cost.effectiveFrom, t.MinDate, t.MaxDate, skuCost > 0)
	}
	sort.Slice(summaries, func(i, j int) bool {
		if summaries[i].TotalNetRevenue != summaries[j].TotalNetRevenue {
			return summaries[i].TotalNetRevenue > summaries[j].TotalNetRevenue
		}
		return summaries[i].SKUName < summaries[j].SKUName
	})
	page := res.Page
	if page == nil {
		page = []domain.SellOutFact{}
	}
	for i := range page {
		page[i].Category = domain.NormalizeProductCategory(page[i].Category)
		if repriced {
			uc, _ := cost.unitCost(page[i].RetailerChain, page[i].ItemCode)
			domain.ApplySellOutCost(&page[i], uc, cost.effectiveFrom)
		}
	}
	avgMargin := 0.0
	if t.MatchedRevForMargin > 0 {
		avgMargin = math.Round(((t.GrossProfit/t.MatchedRevForMargin)*100)*100) / 100
	}
	return &PaginatedRecordsResponse{
		Records:                  page,
		TotalCount:               t.TotalCount,
		Limit:                    limit,
		Offset:                   offset,
		TotalNetRevenue:          math.Round(t.NetRevenue*100) / 100,
		TotalUnitsSold:           int(t.UnitsSold),
		TotalCartonsSold:         math.Round(t.CartonsSold*100) / 100,
		TotalFactoryCost:         math.Round(t.FactoryCost*100) / 100,
		TotalRetailerGrossProfit: math.Round(t.GrossProfit*100) / 100,
		AvgRetailerMarginPct:     avgMargin,
		ActiveStoresCount:        t.Stores,
		ActiveSKUsCount:          t.SKUs,
		MatchedSKUsCount:         t.MatchedSKUs,
		MinDate:                  t.MinDate,
		MaxDate:                  t.MaxDate,
		TopBranchName:            t.TopBranchName,
		TopBranchRevenue:         math.Round(t.TopBranchRevenue*100) / 100,
		SKUSummaries:             summaries,
		CostAvailableFrom:        cost.effectiveFrom,
		CostCoverageFrom:         coverage.From,
		CostCoverageTo:           coverage.To,
	}
}

// repricedCoverage is the month range a read-time repricing covers: from the later of the price
// list's month and the first sale month, to the last sale month.
func repricedCoverage(effectiveFrom, minDate, maxDate string, hasCost bool) domain.CostCoverage {
	var c domain.CostCoverage
	if !hasCost || len(minDate) < 7 || len(maxDate) < 7 {
		return c
	}
	from := minDate[:7]
	if len(effectiveFrom) >= 7 && effectiveFrom[:7] > from {
		from = effectiveFrom[:7]
	}
	if from > maxDate[:7] {
		return c
	}
	return domain.CostCoverage{From: from, To: maxDate[:7]}
}

func setRecordsSource(w http.ResponseWriter, source string) {
	w.Header().Set("X-Records-Source", source)
}

// finalizeSKUSummary derives averages, cartons, cost, margin and price status from a summed SKU bucket.
func finalizeSKUSummary(s *domain.SellOutSKUSummary) {
	if s.TotalUnitsSold > 0 {
		s.AvgSellingPrice = math.Round((s.TotalNetRevenue/float64(s.TotalUnitsSold))*100) / 100
	}
	if s.UnitsPerCarton > 0 && s.TotalUnitsSold > 0 {
		s.TotalCartonsSold = math.Round((float64(s.TotalUnitsSold)/float64(s.UnitsPerCarton))*100) / 100
	} else {
		s.TotalCartonsSold = math.Round(s.TotalCartonsSold*100) / 100
	}
	s.TotalNetRevenue = math.Round(s.TotalNetRevenue*100) / 100
	s.TotalFactoryCost, s.RetailerGrossProfit, s.RetailerMarginPct, s.CostAvailable = 0, 0, 0, false
	costedAvgPrice := 0.0
	if s.FactoryUnitCost > 0 && s.CostedUnitsSold > 0 {
		s.CostAvailable = true
		s.TotalFactoryCost = math.Round((float64(s.CostedUnitsSold)*s.FactoryUnitCost)*100) / 100
		s.RetailerGrossProfit = math.Round((s.CostedNetRevenue-s.TotalFactoryCost)*100) / 100
		if s.CostedNetRevenue > 0 {
			s.RetailerMarginPct = math.Round(((s.RetailerGrossProfit/s.CostedNetRevenue)*100)*100) / 100
		}
		costedAvgPrice = s.CostedNetRevenue / float64(s.CostedUnitsSold)
	}
	s.CostedNetRevenue = math.Round(s.CostedNetRevenue*100) / 100
	if s.OfficialConsumerRSP > 0 && s.AvgSellingPrice > 0 {
		s.PriceDeltaPct = math.Round((((s.AvgSellingPrice-s.OfficialConsumerRSP)/s.OfficialConsumerRSP)*100)*100) / 100
	}
	switch {
	case s.CostAvailable && costedAvgPrice > 0 && costedAvgPrice < s.FactoryUnitCost:
		s.PriceStatus = "below_cost"
	case s.PriceDeltaPct <= -5.0:
		s.PriceStatus = "promo_discount"
	case s.PriceDeltaPct >= 5.0:
		s.PriceStatus = "above_rsp"
	default:
		s.PriceStatus = "compliant"
	}
}
