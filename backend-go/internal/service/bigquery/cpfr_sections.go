package bigquery

import (
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// CPFR page sections. Summary, monthly rows, stock counts, options, banners and the chain
// breakdown are always returned; each section adds its own heavy lists.
const (
	CPFRSectionReconciliation = "reconciliation"
	CPFRSectionStock          = "stock"     // inventory_and_po_items
	CPFRSectionForecast       = "forecast"  // brand_forecasts
	CPFRSectionBreakdown      = "breakdown" // region / rep / returns lists
)

var cpfrSections = map[string]bool{
	CPFRSectionReconciliation: true, CPFRSectionStock: true, CPFRSectionForecast: true, CPFRSectionBreakdown: true,
}

// ParseCPFRSections reads a comma-separated sections list; empty means every section.
func ParseCPFRSections(raw string) ([]string, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" || strings.EqualFold(raw, "all") {
		return nil, true
	}
	seen := map[string]bool{}
	for _, p := range strings.Split(raw, ",") {
		p = strings.ToLower(strings.TrimSpace(p))
		if p == "" {
			continue
		}
		if !cpfrSections[p] {
			return nil, false
		}
		seen[p] = true
	}
	out := make([]string, 0, len(seen))
	for s := range seen {
		out = append(out, s)
	}
	sort.Strings(out)
	return out, true
}

// TrimCPFRPayload returns a shallow copy without the lists of sections that were not asked for.
// The cached payload is shared, so it is never modified.
func TrimCPFRPayload(p *domain.CPFRDashboardPayload, sections []string) *domain.CPFRDashboardPayload {
	if p == nil || len(sections) == 0 {
		return p
	}
	want := map[string]bool{}
	for _, s := range sections {
		want[s] = true
	}
	out := *p
	out.Sections = sections
	if !want[CPFRSectionStock] {
		out.InventoryAndPOItems = []domain.SKUBranchInventoryItem{}
	}
	if !want[CPFRSectionForecast] {
		out.BrandForecasts = []domain.BrandForecastItem{}
	}
	if !want[CPFRSectionBreakdown] {
		out.RegionPerformances = []domain.RegionPerformanceItem{}
		out.SalesRepScorecards = []domain.SalesRepScorecard{}
		out.PromoAndReturns.TopReturnItems = []domain.ReturnItemSummary{}
	}
	return &out
}
