package domain

import (
	"fmt"
	"math"
	"regexp"
	"sort"
	"strings"
	"time"
)

// StoreBenchmarkItem represents comparative matrix benchmarking for a retail branch.
type StoreBenchmarkItem struct {
	StoreID             string  `json:"store_id"`
	StoreName           string  `json:"store_name"`
	RetailerChain       string  `json:"retailer_chain"`
	RetailerChainName   string  `json:"retailer_chain_name,omitempty"`
	Region              string  `json:"region"` // شرق الإسكندرية, غرب الإسكندرية, القاهرة الكبرى
	Tier                string  `json:"tier"`   // 'Tier A', 'Tier B', 'Tier C' (see DetermineStoreTierMonthly)
	TotalRevenue        float64 `json:"total_revenue"`
	TotalUnits          int     `json:"total_units"`
	VelocityUnitsPerDay float64 `json:"velocity_units_per_day"`
	Rank                int     `json:"rank"`
	// MonthlyAvgRevenue is the revenue the tier is computed from: all own-brand
	// revenue of the store in the period divided by MonthsWithData.
	MonthlyAvgRevenue float64 `json:"monthly_avg_revenue"`
	MonthsWithData    int     `json:"months_with_data"`
	// FirstMonth is the first "YYYY-MM" in which the store has data in the period;
	// the UI shows it when MonthsWithData is lower than the period's month count.
	FirstMonth string `json:"first_month,omitempty"`
	// DaysCovered is the calendar-day count of the months with data (clipped to
	// the period's start/end date); velocity = TotalUnits / DaysCovered.
	DaysCovered int `json:"days_covered"`
}

// Store tier thresholds in EGP per month (see DetermineStoreTierMonthly).
const (
	StoreTierAMonthlyMin = 600000.0
	StoreTierBMonthlyMin = 300000.0
)

// UnallocatedBranchName is the synthetic branch used when a wide Sell-Out sheet's
// الاجمالى differs from the sum of its branch columns. It is not a branch.
const UnallocatedBranchName = "غير موزع على فرع"

// StoreMatrixUnallocated sums the «غير موزع على فرع» rows of the selected
// period/chain scope. They are excluded from ranking, tiers and counts.
type StoreMatrixUnallocated struct {
	TotalRevenue float64 `json:"total_revenue"`
	TotalUnits   int     `json:"total_units"`
	// Items is one bucket per chain (Rank 0, no Tier) for callers that still
	// want the rows, e.g. chain totals that must match the uploaded file.
	Items []StoreBenchmarkItem `json:"items"`
}

// StoreMatrixPeriod describes the resolved period and the period options that have data.
type StoreMatrixPeriod struct {
	Year            int      `json:"year"`  // 0 = all years
	Month           int      `json:"month"` // 0 = all months
	StartDate       string   `json:"start_date,omitempty"`
	EndDate         string   `json:"end_date,omitempty"`
	Months          []string `json:"months"` // YYYY-MM with data in the scope
	AvailableYears  []int    `json:"available_years"`
	AvailableMonths []int    `json:"available_months"` // months with data in Year (any year when Year == 0)
}

// StoreMatrixChainOption is one chain that has own-brand Sell-Out data.
type StoreMatrixChainOption struct {
	Key         string `json:"key"`
	DisplayName string `json:"display_name"`
}

// StoreMatrixTierSummary is one tier's count and revenue in the scope before the tier filter.
type StoreMatrixTierSummary struct {
	Tier         string  `json:"tier"`
	Stores       int     `json:"stores"`
	TotalRevenue float64 `json:"total_revenue"`
}

// StoreMatrixTierRule documents how tiers are assigned, so clients never re-derive it.
type StoreMatrixTierRule struct {
	Basis      string  `json:"basis"`
	TierAMin   float64 `json:"tier_a_min"`
	TierBMin   float64 `json:"tier_b_min"`
	DescribeAR string  `json:"describe_ar"`
}

// StoreMatrixResult is the store-matrix response envelope.
type StoreMatrixResult struct {
	Stores      []StoreBenchmarkItem     `json:"stores"`
	Unallocated StoreMatrixUnallocated   `json:"unallocated"`
	Period      StoreMatrixPeriod        `json:"period"`
	Total       int                      `json:"total"`
	Chains      []StoreMatrixChainOption `json:"chains"`
	Tiers       []StoreMatrixTierSummary `json:"tiers"`
	TierRule    StoreMatrixTierRule      `json:"tier_rule"`
}

// StoreTierRule is the rule DetermineStoreTierMonthly applies.
func StoreTierRule() StoreMatrixTierRule {
	return StoreMatrixTierRule{
		Basis:    "monthly_average_revenue",
		TierAMin: StoreTierAMonthlyMin,
		TierBMin: StoreTierBMonthlyMin,
		DescribeAR: "الفئة حسب متوسط المبيعات الشهري للفرع في الفترة (إجمالي مبيعات أصناف الشركة ÷ عدد الشهور اللي فيها بيانات للفرع): " +
			"فئة أ من 600 ألف ج.م، فئة ب من 300 ألف ج.م، وفئة ج أقل من ذلك. فلتر السلسلة أو العلامة التجارية لا يغيّر فئة الفرع.",
	}
}

// DetermineStoreTierMonthly classifies a store from its monthly average revenue:
// totalRevenue / monthsWithData (months of the period in which the store has data).
// Tier A ≥ 600,000 EGP/month, Tier B ≥ 300,000 EGP/month, otherwise Tier C.
func DetermineStoreTierMonthly(totalRevenue float64, monthsWithData int) string {
	return DetermineStoreTier(MonthlyAverage(totalRevenue, monthsWithData))
}

// MonthlyAverage is total / months, or 0 when there are no months.
func MonthlyAverage(total float64, months int) float64 {
	if months <= 0 {
		return 0
	}
	return total / float64(months)
}

// DaysInMonth returns the calendar days of month (1..12) in year (Feb 28/29, 30, 31).
func DaysInMonth(year, month int) int {
	if month < 1 || month > 12 {
		return 0
	}
	return time.Date(year, time.Month(month)+1, 0, 0, 0, 0, 0, time.UTC).Day()
}

// CalendarDaysCovered sums the calendar days of the YYYY-MM months, each clipped
// to [startDate, endDate] (YYYY-MM-DD, either may be empty). Bad keys are skipped.
func CalendarDaysCovered(months []string, startDate, endDate string) int {
	start, hasStart := parseISODate(startDate)
	end, hasEnd := parseISODate(endDate)
	total := 0
	for _, m := range months {
		t, err := time.ParseInLocation("2006-01", m, time.UTC)
		if err != nil {
			continue
		}
		first := t
		last := t.AddDate(0, 1, -1)
		if hasStart && start.After(first) {
			first = start
		}
		if hasEnd && end.Before(last) {
			last = end
		}
		if last.Before(first) {
			continue
		}
		total += int(last.Sub(first).Hours()/24) + 1
	}
	return total
}

func parseISODate(s string) (time.Time, bool) {
	s = strings.TrimSpace(s)
	if len(s) < 10 {
		return time.Time{}, false
	}
	t, err := time.ParseInLocation("2006-01-02", s[:10], time.UTC)
	return t, err == nil
}

// VelocityPerDay is units / days rounded to one decimal, 0 when days <= 0.
func VelocityPerDay(units, days int) float64 {
	if days <= 0 {
		return 0
	}
	return math.Round(float64(units)/float64(days)*10) / 10
}

// foldArabicKey unifies spellings for identity checks: hamza seats, ى/ي, ة/ه,
// tatweel and spaces.
func foldArabicKey(s string) string {
	r := strings.NewReplacer(
		"أ", "ا", "إ", "ا", "آ", "ا",
		"ى", "ي", "ة", "ه", "ـ", "",
		" ", "", "\u00a0", "",
	)
	return strings.ToLower(r.Replace(strings.TrimSpace(s)))
}

// IsUnallocatedStore reports whether a Sell-Out store is the synthetic
// «غير موزع على فرع» reconciliation bucket (ID `<prefix>_unallocated` or the name,
// in any of its spellings such as «غير موزع علي فرع»).
func IsUnallocatedStore(storeID, storeName string) bool {
	id := strings.ToLower(strings.TrimSpace(storeID))
	if id == "unallocated" || strings.HasSuffix(id, "_unallocated") {
		return true
	}
	return storeName != "" && foldArabicKey(storeName) == foldArabicKey(UnallocatedBranchName)
}

// ActiveStoreKey is the key a Sell-Out row's branch counts under in "active branches": the store ID,
// else its name. "" for a blank store and for the «غير موزع على فرع» bucket, which is not a branch.
func ActiveStoreKey(storeID, storeName string) string {
	if IsUnallocatedStore(storeID, storeName) {
		return ""
	}
	if id := strings.TrimSpace(storeID); id != "" {
		return id
	}
	return strings.TrimSpace(storeName)
}

// CanonicalChainKey makes "beet_elgomla", "beet-elgomla", "Beet ElGomla " and
// "beet elgomla" the same key. Filter sentinels ("all", "الكل") become "".
func CanonicalChainKey(chain string) string {
	k := strings.ToLower(strings.TrimSpace(chain))
	k = strings.NewReplacer("_", "-", " ", "-").Replace(k)
	for strings.Contains(k, "--") {
		k = strings.ReplaceAll(k, "--", "-")
	}
	k = strings.Trim(k, "-")
	if k == "all" || k == "الكل" {
		return ""
	}
	return k
}

var latinParenthetical = regexp.MustCompile(`\s*\([^)]*[A-Za-z][^)]*\)`)

// ArabicChainLabel drops Latin parentheticals ("بيت الجملة (Beet El Gomla)" →
// "بيت الجملة"). A label that is only Latin stays as it is.
func ArabicChainLabel(display string) string {
	cleaned := strings.TrimSpace(latinParenthetical.ReplaceAllString(display, ""))
	if cleaned == "" {
		return strings.TrimSpace(display)
	}
	return cleaned
}

// RankStores sorts stores by revenue desc, then units desc, then store ID asc,
// and assigns ranks 1..n. Ties therefore always rank the same way.
func RankStores(stores []StoreBenchmarkItem) {
	sort.SliceStable(stores, func(i, j int) bool {
		a, b := stores[i], stores[j]
		if a.TotalRevenue != b.TotalRevenue {
			return a.TotalRevenue > b.TotalRevenue
		}
		if a.TotalUnits != b.TotalUnits {
			return a.TotalUnits > b.TotalUnits
		}
		return a.StoreID < b.StoreID
	})
	for i := range stores {
		stores[i].Rank = i + 1
	}
}

// SummarizeTiers counts stores and revenue per tier (A, B, C order).
func SummarizeTiers(stores []StoreBenchmarkItem) []StoreMatrixTierSummary {
	out := []StoreMatrixTierSummary{{Tier: "Tier A"}, {Tier: "Tier B"}, {Tier: "Tier C"}}
	for _, s := range stores {
		for i := range out {
			if strings.EqualFold(out[i].Tier, s.Tier) {
				out[i].Stores++
				out[i].TotalRevenue += s.TotalRevenue
			}
		}
	}
	for i := range out {
		out[i].TotalRevenue = math.Round(out[i].TotalRevenue*100) / 100
	}
	return out
}

// ValidateStoreMatrixPeriod checks year (0 = all, else 2000..2100), month (0..12)
// and same-months year. The returned message is Arabic for the client.
func ValidateStoreMatrixPeriod(year, month, sameMonthsAs int, startDate, endDate string) error {
	if year != 0 && (year < 2000 || year > 2100) {
		return fmt.Errorf("السنة غير صحيحة: %d", year)
	}
	if month < 0 || month > 12 {
		return fmt.Errorf("الشهر غير صحيح: %d", month)
	}
	if sameMonthsAs != 0 && (sameMonthsAs < 2000 || sameMonthsAs > 2100) {
		return fmt.Errorf("سنة المقارنة غير صحيحة: %d", sameMonthsAs)
	}
	for _, d := range []string{startDate, endDate} {
		if d == "" {
			continue
		}
		if _, ok := parseISODate(d); !ok || len(strings.TrimSpace(d)) != 10 {
			return fmt.Errorf("التاريخ غير صحيح: %s", d)
		}
	}
	return nil
}

// PricingComplianceItem represents SKU-level price monitoring and promotional uplift.
type PricingComplianceItem struct {
	TenantID           string  `json:"tenant_id,omitempty"`
	ItemCode           string  `json:"item_code,omitempty"`
	SKUName            string  `json:"sku_name"`
	RetailerRawSKUName string  `json:"retailer_raw_sku_name,omitempty"`
	Barcode            string  `json:"barcode"`
	Category           string  `json:"category"`
	RetailerChain      string  `json:"retailer_chain"`
	StoreName          string  `json:"store_name"`
	ActualPrice        float64 `json:"actual_price"`
	RecommendedPrice   float64 `json:"recommended_price"` // RRP
	FactoryUnitCost    float64 `json:"factory_unit_cost,omitempty"`
	RetailerMarginPct  float64 `json:"retailer_margin_pct,omitempty"`
	UnitsPerCarton     int     `json:"units_per_carton,omitempty"`
	ItemType           string  `json:"item_type,omitempty"`
	PriceDeltaPct      float64 `json:"price_delta_pct"`
	ViolationType      string  `json:"violation_type"` // 'compliant', 'under_cutting', 'price_gouging'
	IsPromoActive      bool    `json:"is_promo_active"`
	PromoUpliftPct     float64 `json:"promo_uplift_pct"`
	TransactionDate    string  `json:"transaction_date,omitempty"`

	// Derived at enrichment time; see SellOutFact.ItemMatchStatus.
	ItemMatchStatus   string `json:"item_match_status,omitempty" bq:"-"`
	SuggestedItemCode string `json:"suggested_item_code,omitempty" bq:"-"`
	SuggestedItemName string `json:"suggested_item_name,omitempty" bq:"-"`
}

// MonthlyPriceElasticityPoint represents monthly average price vs. revenue and volume performance.
type MonthlyPriceElasticityPoint struct {
	MonthKey          string  `json:"month_key"`          // e.g. "2026-01"
	MonthLabel        string  `json:"month_label"`        // e.g. "يناير 2026"
	AveragePrice      float64 `json:"average_price"`      // Average actual selling price in EGP
	RecommendedPrice  float64 `json:"recommended_price"`  // Average RRP in EGP
	TotalRevenue      float64 `json:"total_revenue"`      // Total sales revenue in EGP
	TotalUnits        int     `json:"total_units"`        // Total units sold
	PriceChangePct    float64 `json:"price_change_pct"`   // MoM price change %
	RevenueChangePct  float64 `json:"revenue_change_pct"` // MoM revenue change %
	UnitsChangePct    float64 `json:"units_change_pct"`   // MoM volume change %
	ElasticityVerdict string  `json:"elasticity_verdict"` // Strategic analytical verdict
}

// PriceElasticitySummary provides an executive overview of the price-to-revenue correlation.
type PriceElasticitySummary struct {
	OverallVerdict      string  `json:"overall_verdict"`
	AvgPriceCurrent     float64 `json:"avg_price_current"`
	AvgPriceBaseline    float64 `json:"avg_price_baseline"`
	NetPriceChangePct   float64 `json:"net_price_change_pct"`
	NetRevenueGrowthPct float64 `json:"net_revenue_growth_pct"`
}

// DetermineStoreTier applies the tier thresholds to one month of revenue. The
// store matrix passes a monthly average (DetermineStoreTierMonthly), never a
// multi-month total.
func DetermineStoreTier(revenue float64) string {
	if revenue >= StoreTierAMonthlyMin {
		return "Tier A"
	} else if revenue >= StoreTierBMonthlyMin {
		return "Tier B"
	}
	return "Tier C"
}

// DefaultEgyptVATRate is the standard 14% VAT rate used when converting an
// incl-VAT RRP to an ex-VAT basis if no SKU-specific VAT rate is present.
const DefaultEgyptVATRate = 0.14

// RecommendedPriceExclVAT converts an incl-VAT RRP to an ex-VAT basis using
// vatRate (defaulting to 14% when vatRate <= 0).
func RecommendedPriceExclVAT(rrpInclVAT, vatRate float64) float64 {
	if rrpInclVAT <= 0 {
		return 0
	}
	if vatRate <= 0 {
		vatRate = DefaultEgyptVATRate
	}
	return math.Round((rrpInclVAT/(1.0+vatRate))*1000) / 1000
}

// CalculatePriceDeltaPct calculates the percentage deviation from recommended retail price (RRP).
func CalculatePriceDeltaPct(actualPrice, recommendedPrice float64) float64 {
	if recommendedPrice <= 0 {
		return 0
	}
	delta := ((actualPrice - recommendedPrice) / recommendedPrice) * 100.0
	return math.Round(delta*10) / 10
}

// CalculatePriceDeltaPctExVAT calculates the percentage deviation of an ex-VAT
// actual shelf price from an incl-VAT RRP converted to ex-VAT (TDS-22).
func CalculatePriceDeltaPctExVAT(actualPriceExclVAT, rrpInclVAT, vatRate float64) float64 {
	return CalculatePriceDeltaPct(actualPriceExclVAT, RecommendedPriceExclVAT(rrpInclVAT, vatRate))
}

// ClassifyPriceViolation determines if the actual price complies with RRP within tolerance (±2.0%).
func ClassifyPriceViolation(deltaPct float64) string {
	if deltaPct < -2.0 {
		return "under_cutting"
	} else if deltaPct > 2.0 {
		return "price_gouging"
	}
	return "compliant"
}

// CalculatePromoUpliftPct computes the promotional volume uplift relative to baseline sales.
func CalculatePromoUpliftPct(promoQty, baselineQty int) float64 {
	if baselineQty <= 0 {
		return 0
	}
	uplift := (float64(promoQty-baselineQty) / float64(baselineQty)) * 100.0
	return math.Round(uplift*10) / 10
}

// spellingCategoryAliases restores a preferred sheet spelling after hamza/yeh
// folding. Keys are already folded (bare alef, alef maqsura). Values differ
// only by hamza or a missing space — never by category type, singular/plural,
// or an added or dropped word.
//
// ة/ه is not folded: no existing alias used that pair.
var spellingCategoryAliases = map[string]string{
	"كلور الوان": "كلور ألوان",
	"مطهرعام":    "مطهر عام",
}

func collapseCategoryWhitespace(raw string) string {
	clean := ""
	inSpace := false
	for _, r := range raw {
		if r == ' ' || r == '\t' || r == '\n' || r == '\r' {
			if clean != "" && !inSpace {
				clean += " "
				inSpace = true
			}
			continue
		}
		clean += string(r)
		inSpace = false
	}
	if len(clean) > 0 && clean[len(clean)-1] == ' ' {
		clean = clean[:len(clean)-1]
	}
	return clean
}

// foldCategorySpelling applies spelling-only folds: hamza seats (أ إ آ ٱ → ا)
// and a word-final yeh (ي → ى). It does not insert or drop words.
func foldCategorySpelling(s string) string {
	rs := []rune(s)
	for i, r := range rs {
		switch r {
		case 'أ', 'إ', 'آ', 'ٱ':
			rs[i] = 'ا'
		}
	}
	for i, r := range rs {
		if r == 'ي' && (i == len(rs)-1 || rs[i+1] == ' ') {
			rs[i] = 'ى'
		}
	}
	return string(rs)
}

// NormalizeProductCategory canonicalizes spelling only (whitespace, hamza, ى/ي,
// and the missing-space aliases above). Different category names stay different,
// including across chains. Singular/plural wording is not merged.
func NormalizeProductCategory(raw string) string {
	clean := collapseCategoryWhitespace(raw)
	if clean == "" {
		return ""
	}
	folded := foldCategorySpelling(clean)
	if canon, ok := spellingCategoryAliases[folded]; ok {
		return canon
	}
	return folded
}

// ProductCategoryMatchValues returns spellings that normalize to the same category
// as raw (canonical form, alias keys, and hamza / ى-ي preimages). Used by BigQuery
// IN UNNEST filters. It does not include a different category name.
func ProductCategoryMatchValues(raw string) []string {
	target := NormalizeProductCategory(raw)
	if target == "" {
		return nil
	}
	seen := map[string]struct{}{}
	var out []string
	add := func(s string) {
		s = collapseCategoryWhitespace(s)
		if s == "" {
			return
		}
		if _, ok := seen[s]; ok {
			return
		}
		if NormalizeProductCategory(s) != target {
			return
		}
		seen[s] = struct{}{}
		out = append(out, s)
	}
	add(target)
	add(raw)
	for alias, canon := range spellingCategoryAliases {
		if canon == target || NormalizeProductCategory(alias) == target {
			add(alias)
		}
	}
	for _, v := range spellingPreimages(target) {
		add(v)
	}
	return out
}

// spellingPreimages lists single-step hamza and word-final yeh variants of s.
// Each result is checked by the caller against NormalizeProductCategory.
func spellingPreimages(s string) []string {
	var out []string
	seen := map[string]bool{s: true}
	cur := []string{s}
	type swap struct{ a, b rune }
	swaps := []swap{{'ا', 'أ'}, {'إ', 'ا'}, {'آ', 'ا'}, {'ى', 'ي'}}
	for _, sw := range swaps {
		var next []string
		for _, item := range cur {
			rs := []rune(item)
			for i, r := range rs {
				if r != sw.a && r != sw.b {
					continue
				}
				if (sw.a == 'ى' || sw.b == 'ي') && !(i == len(rs)-1 || (i+1 < len(rs) && rs[i+1] == ' ')) {
					continue
				}
				cp := append([]rune(nil), rs...)
				if r == sw.a {
					cp[i] = sw.b
				} else {
					cp[i] = sw.a
				}
				v := string(cp)
				if seen[v] {
					continue
				}
				seen[v] = true
				next = append(next, v)
				out = append(out, v)
			}
		}
		cur = append(cur, next...)
	}
	return out
}
