package bigquery

import (
	"math"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/branchnorm"
)

// Return-rate thresholds (returns ÷ gross, %) used to tag cells, rows and KPIs.
// Error is the long-standing 10% "high returns" line; warning starts at half of it.
const (
	ReturnRateWarningPct = 5.0
	ReturnRateErrorPct   = 10.0
)

// TopReturnedProductsLimit caps the top returned products in the response.
const TopReturnedProductsLimit = 10

// SellInReturnsFilter scopes the المرتجعات report. Branch, Product and
// ProductGroup are exact keys from the option lists, never substrings.
type SellInReturnsFilter struct {
	// Year must be > 0 unless LatestYear is set (then the latest year with data in scope).
	Year       int
	LatestYear bool
	Month      int    // 0 = every month of Year
	Chain      string // canonical chain key (domain.CanonicalChainKey)
	// ScopeChain limits rows and options to one chain (Chain KAM RLS).
	ScopeChain string
	// Region limits rows to one region (field supervisor RLS); unallocated rows have no region.
	Region       string
	Branch       string // branch key (customer branch code, else customer name)
	Product      string // product key (item code, else barcode, else item name)
	ProductGroup string // product group name (see productGroupNameOf)
	// Now decides whether a month is still running; zero means time.Now().
	Now time.Time
}

// SellInReturnsCell is one bucket (branch × month, month, total).
//
// Net is signed: gross − returns, where invoice reversals and the sale copies they cancel
// net to zero. ReturnPctOfGross is returns ÷ gross × 100, nil when gross is 0.
type SellInReturnsCell struct {
	GrossValueEGP    float64  `json:"gross_value_egp"`
	ReturnsValueEGP  float64  `json:"returns_value_egp"` // positive amount
	ReturnsQty       float64  `json:"returns_qty"`       // positive cases, 2 decimals
	NetValueEGP      float64  `json:"net_value_egp"`
	ReturnPctOfGross *float64 `json:"return_pct_of_gross"`
	// Invoice reversals (إلغاء فاتورة) cancel a duplicated invoice. They are not returns and are
	// excluded from returns and gross.
	ReversalsValueEGP float64 `json:"reversals_value_egp"`
	ReversalsQty      float64 `json:"reversals_qty"`
}

// SellInReturnsBranchRow is one branch across the visible months.
type SellInReturnsBranchRow struct {
	BranchKey  string                       `json:"branch_key"`
	BranchName string                       `json:"branch_name"`
	Chain      string                       `json:"retailer_chain"`
	ChainName  string                       `json:"retailer_chain_name"`
	Region     string                       `json:"region"`
	ByMonth    map[string]SellInReturnsCell `json:"by_month"` // key = "1".."12"; absent = no data
	Total      SellInReturnsCell            `json:"total"`
}

// SellInReturnsMonthPoint is one month of the monthly table (all filters except month).
type SellInReturnsMonthPoint struct {
	Year     int    `json:"year"`
	MonthNum int    `json:"month_num"`
	MonthAR  string `json:"month_ar"`
	// Partial is true while the calendar month has not ended yet.
	Partial bool `json:"partial"`
	SellInReturnsCell
}

// SellInReturnsKPI is the KPI strip for the selected period.
type SellInReturnsKPI struct {
	SellInReturnsCell
	// MoM compares the returns value of the focus month with the previous calendar month
	// (January is compared with December of the year before). Nil when either month has no
	// data or the previous month has no returns.
	MomChangePct        *float64 `json:"mom_change_pct"`
	MomDirection        string   `json:"mom_direction"` // up | down | flat | n/a
	FocusYear           int      `json:"focus_year"`
	FocusMonth          int      `json:"focus_month"`   // 0 when there is no data
	FocusPartial        bool     `json:"focus_partial"` // focus month has not ended
	FocusReturnsEGP     float64  `json:"focus_returns_value_egp"`
	PrevYear            int      `json:"prev_year"`
	PrevMonth           int      `json:"prev_month"`
	PrevHasData         bool     `json:"prev_has_data"`
	PrevReturnsValueEGP float64  `json:"prev_returns_value_egp"`
}

// SellInReturnsTopProduct is one of the top returned products of the period.
type SellInReturnsTopProduct struct {
	Rank             int      `json:"rank"`
	ProductCode      string   `json:"product_code"`
	ProductName      string   `json:"product_name"`
	ProductGroup     string   `json:"product_group"`
	ReturnsValueEGP  float64  `json:"returns_value_egp"`
	ReturnsQty       float64  `json:"returns_qty"`
	GrossValueEGP    float64  `json:"gross_value_egp"`
	NetValueEGP      float64  `json:"net_value_egp"`
	ReturnPctOfGross *float64 `json:"return_pct_of_gross"`
	ShareOfReturns   *float64 `json:"share_of_returns"` // % of the period's returns value
}

// SellInReturnsUnallocated sums rows with no branch («غير موزع على فرع» or a blank branch).
// They count in the KPIs and the monthly table but are not a branch row.
type SellInReturnsUnallocated struct {
	Rows    int                          `json:"rows"`
	ByMonth map[string]SellInReturnsCell `json:"by_month"`
	Total   SellInReturnsCell            `json:"total"`
}

// SellInReturnsOption is one value of a filter list.
type SellInReturnsOption struct {
	Key   string `json:"key"`
	Name  string `json:"name"`
	Group string `json:"group,omitempty"` // product options only
	Chain string `json:"chain,omitempty"` // branch options only
}

// SellInReturnsAppliedFilters echoes the filters that produced the report. A requested
// value that is not an option in the new scope is dropped here (and from the data).
type SellInReturnsAppliedFilters struct {
	Month        int    `json:"month"`
	Chain        string `json:"chain"`
	Branch       string `json:"branch"`
	Product      string `json:"product"`
	ProductGroup string `json:"product_group"`
}

// SellInReturnsThresholds are the return-rate tag thresholds (%).
type SellInReturnsThresholds struct {
	WarningPct float64 `json:"warning_pct"`
	ErrorPct   float64 `json:"error_pct"`
}

// SellInReturnsReport is GET /api/v1/analytics/sell-in-returns.
type SellInReturnsReport struct {
	DataReady           bool                            `json:"data_ready"`
	Year                int                             `json:"year"`
	Month               int                             `json:"month"`
	Months              []int                           `json:"months"` // pivot columns
	KPIs                SellInReturnsKPI                `json:"kpis"`
	Monthly             []SellInReturnsMonthPoint       `json:"monthly"`
	Branches            []SellInReturnsBranchRow        `json:"branches"`
	ColumnTotals        map[string]SellInReturnsCell    `json:"column_totals"` // branch rows only
	GrandTotal          SellInReturnsCell               `json:"grand_total"`   // branch rows only
	Unallocated         SellInReturnsUnallocated        `json:"unallocated"`
	TopReturnedProducts []SellInReturnsTopProduct       `json:"top_returned_products"`
	AvailableYears      []int                           `json:"available_years"`
	AvailableMonths     []int                           `json:"available_months"`
	Chains              []domain.StoreMatrixChainOption `json:"chains"`
	BranchOptions       []SellInReturnsOption           `json:"branch_options"`
	ProductGroups       []SellInReturnsOption           `json:"product_groups"`
	ProductOptions      []SellInReturnsOption           `json:"product_options"` // limited to the applied group
	Applied             SellInReturnsAppliedFilters     `json:"applied_filters"`
	Thresholds          SellInReturnsThresholds         `json:"thresholds"`
	ReturnRuleAR        string                          `json:"return_rule"`
}

var arabicMonthNamesReturns = []string{
	"", "يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو",
	"يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر",
}

const sellInReturnRuleAR = "المرتجع = أي سطر Sell-In كميته أو قيمته بالسالب أو نوعه «مرتجع». " +
	"إلغاء الفاتورة المكررة (موقع ‎*-SHIP DT‎) مش مرتجع وبيتشال هو والفاتورة اللي بيلغيها من الإجمالي. " +
	"الصافي = الإجمالي − المرتجعات، ونسبة المرتجع = المرتجعات ÷ الإجمالي."

// IsSellInReturn is what counts as a return: a Sell-In row with a negative quantity or value,
// or whose transaction type is «مرتجع» / "return". Return rows are stored as-is; callers must
// not drop them. Invoice reversals among them are split off by classifySellInRows.
func IsSellInReturn(r domain.SellInRecord) bool {
	if r.NetQtyCases < 0 || r.NetValueEGP < 0 {
		return true
	}
	tx := strings.TrimSpace(r.TransactionType)
	if strings.Contains(tx, "مرتجع") || strings.EqualFold(tx, "return") {
		return true
	}
	return false
}

// sellInChainOf is the chain of a row; rows without one belong to the default chain (fathalla).
func sellInChainOf(r domain.SellInRecord) string {
	if c := strings.TrimSpace(r.RetailerChain); c != "" {
		return c
	}
	return "fathalla"
}

func branchKeyOf(r domain.SellInRecord) string {
	if id := strings.TrimSpace(r.CustomerBranchCode); id != "" {
		return id
	}
	return strings.TrimSpace(r.CustomerName)
}

// isUnallocatedSellIn reports rows with no branch: blank code and name, or «غير موزع على فرع».
func isUnallocatedSellIn(r domain.SellInRecord) bool {
	return branchKeyOf(r) == "" || domain.IsUnallocatedStore(r.CustomerBranchCode, r.CustomerName)
}

// productKeyOf is the stable product identity: item code, then barcode, then item name.
func productKeyOf(r domain.SellInRecord) string {
	if c := strings.TrimSpace(r.ItemCode); c != "" {
		return c
	}
	if b := strings.TrimSpace(r.Barcode); b != "" {
		return b
	}
	return strings.TrimSpace(r.ItemName)
}

func productNameOf(r domain.SellInRecord) string {
	for _, s := range []string{r.OfficialItemName, r.ItemName} {
		if t := strings.TrimSpace(s); t != "" {
			return t
		}
	}
	return productKeyOf(r)
}

var itemCodeLike = regexp.MustCompile(`^[A-Za-z]{2,}-[A-Za-z0-9]+(-[A-Za-z0-9]+)*$`)

func isCodeLike(s string) bool {
	s = strings.TrimSpace(s)
	if s == "" {
		return false
	}
	if itemCodeLike.MatchString(s) && strings.ContainsAny(s, "0123456789") {
		return true
	}
	return domain.CleanBarcode(s) == s && len(s) >= 8
}

// productGroupNameOf is the product group shown and filtered on. The GP SOP parser stores the
// item number in ItemGroup (e.g. FGCC-0001-0002), which is a code, not a group, so a code-like
// ItemGroup is skipped for the Product Master department (القسم), the department of the item
// code prefix, the file's family / sub-category, and only then the raw code.
func productGroupNameOf(r domain.SellInRecord) string {
	if g := strings.TrimSpace(r.ItemGroup); g != "" && !isCodeLike(g) {
		return g
	}
	if d := strings.TrimSpace(r.DepartmentAr); d != "" {
		return d
	}
	for _, code := range []string{r.ItemCode, r.ItemGroup} {
		code = strings.TrimSpace(code)
		if itemCodeLike.MatchString(code) {
			return domain.InferDepartmentArFromPrefix(strings.SplitN(code, "-", 2)[0])
		}
	}
	for _, s := range []string{r.ProductFamily, r.SubCategory} {
		if t := strings.TrimSpace(s); t != "" && !isCodeLike(t) {
			return t
		}
	}
	for _, s := range []string{r.ItemGroup, r.ItemCode} {
		if t := strings.TrimSpace(s); t != "" {
			return t
		}
	}
	return ""
}

// sellInRegionOf prefers the branch catalog, then the row's governorate, then the name guess
// used by the Store Matrix.
func sellInRegionOf(r domain.SellInRecord) string {
	name := strings.TrimSpace(r.CustomerName)
	if res := branchnorm.Resolve(name); res.MatchKind != branchnorm.KindUnknown {
		if region := regionFromGovernorate(res.Governorate, res.City); region != "" {
			return region
		}
	}
	if region := regionFromGovernorate(r.Governorate, name); region != "" {
		return region
	}
	return getStoreRegion(r.CustomerBranchCode, name)
}

// rowClass is how a Sell-In row is treated by the returns report.
type rowClass uint8

const (
	classSale         rowClass = iota // counts toward gross
	classReturn                       // real return (counts toward returns)
	classReversal                     // credit note cancelling a duplicated invoice
	classReversedSale                 // sale cancelled by a reversal (netted out of gross)
)

// IsInvoiceReversalLocation reports whether a GP Location Code marks an invoice-cancellation
// credit note ("AL-SHIP DT" and the like) rather than goods coming back ("*-DMG" / "*-FG").
func IsInvoiceReversalLocation(code string) bool {
	norm := strings.ToUpper(strings.Join(strings.Fields(code), " "))
	return strings.HasSuffix(norm, "-SHIP DT")
}

type reversalKey struct {
	year, month int
	branch      string
	item        string
	valueCents  int64
	qtyCents    int64
}

func reversalKeyOf(r domain.SellInRecord) reversalKey {
	return reversalKey{
		year:       r.Year,
		month:      r.MonthNum,
		branch:     branchKeyOf(r),
		item:       productKeyOf(r),
		valueCents: int64(math.Round(math.Abs(r.NetValueEGP) * 100)),
		qtyCents:   int64(math.Round(math.Abs(r.NetQtyCases) * 100)),
	}
}

// classifySellInRows labels every row. Invoice reversals are:
//   - return rows whose Location Code is "*-SHIP DT" (case-insensitive), or
//   - for rows with no Location Code (legacy ingests), a return line that exactly cancels a sale that
//     appears more than once (same customer/branch, item, month, absolute value and qty). At most
//     (copies − 1) such credit lines per sale are reversals so one copy of the sale always remains.
//
// Each reversal nets out one matching sale copy from gross, so the duplicate sale and its reversal drop
// out of both gross and returns while net sales stay the same.
func classifySellInRows(recs []domain.SellInRecord) []rowClass {
	out := make([]rowClass, len(recs))
	sales := map[reversalKey][]int{}
	for i, r := range recs {
		if IsSellInReturn(r) {
			out[i] = classReturn
			continue
		}
		if r.NetValueEGP > 0 {
			k := reversalKeyOf(r)
			sales[k] = append(sales[k], i)
		}
	}
	taken := map[reversalKey]int{}
	for i, r := range recs {
		if out[i] != classReturn {
			continue
		}
		loc := strings.TrimSpace(r.LocationCode)
		k := reversalKeyOf(r)
		copies := sales[k]
		switch {
		case loc != "" && IsInvoiceReversalLocation(loc):
			out[i] = classReversal
		case loc == "" && len(copies) > 1 && taken[k] < len(copies)-1:
			out[i] = classReversal
		default:
			continue
		}
		if taken[k] < len(copies) {
			out[copies[taken[k]]] = classReversedSale
			taken[k]++
		}
	}
	return out
}

// returnsAcc accumulates unrounded amounts; finalize rounds once.
type returnsAcc struct {
	gross, returns, qty, net, reversals, reversalsQty float64
	rows                                              int
}

// add books one row. Signs are forced by class so a return stored with a positive value (type
// «مرتجع») still lowers net: sale +|v|, return −|v|, reversal −|v|, reversed sale +|v|.
func (a *returnsAcc) add(r domain.SellInRecord, cls rowClass) {
	v, q := math.Abs(r.NetValueEGP), math.Abs(r.NetQtyCases)
	a.rows++
	switch cls {
	case classReturn:
		a.returns += v
		a.qty += q
		a.net -= v
	case classReversal:
		a.reversals += v
		a.reversalsQty += q
		a.net -= v
	case classReversedSale:
		a.net += v
	default:
		a.gross += v
		a.net += v
	}
}

func (a *returnsAcc) merge(b *returnsAcc) {
	a.gross += b.gross
	a.returns += b.returns
	a.qty += b.qty
	a.net += b.net
	a.reversals += b.reversals
	a.reversalsQty += b.reversalsQty
	a.rows += b.rows
}

// returnPct is returns ÷ gross × 100 (2 decimals), nil when gross is 0.
func returnPct(returns, gross float64) *float64 {
	if gross <= 0.005 {
		return nil
	}
	p := round2(returns / gross * 100)
	return &p
}

func (a *returnsAcc) cell() SellInReturnsCell {
	return SellInReturnsCell{
		GrossValueEGP:     round2(a.gross),
		ReturnsValueEGP:   round2(a.returns),
		ReturnsQty:        round2(a.qty),
		NetValueEGP:       round2(a.net),
		ReturnPctOfGross:  returnPct(a.returns, a.gross),
		ReversalsValueEGP: round2(a.reversals),
		ReversalsQty:      round2(a.reversalsQty),
	}
}

var cairoLocation = func() *time.Location {
	if loc, err := time.LoadLocation("Africa/Cairo"); err == nil {
		return loc
	}
	return time.FixedZone("EET", 2*60*60)
}()

// monthIsPartial reports whether (year, month) has not ended yet at now (Cairo time).
func monthIsPartial(year, month int, now time.Time) bool {
	if year <= 0 || month < 1 || month > 12 {
		return false
	}
	end := time.Date(year, time.Month(month)+1, 1, 0, 0, 0, 0, cairoLocation)
	return now.In(cairoLocation).Before(end)
}

func previousMonth(year, month int) (int, int) {
	if month <= 1 {
		return year - 1, 12
	}
	return year, month - 1
}

func monthKey(m int) string { return strconv.Itoa(m) }

func isAllValue(v string) bool {
	v = strings.TrimSpace(v)
	return v == "" || strings.EqualFold(v, "all") || v == "الكل"
}

func cleanFilterValue(v string) string {
	if isAllValue(v) {
		return ""
	}
	return strings.TrimSpace(v)
}

// emptySellInReturnsReport is a well-formed report with no rows (all lists non-nil).
func emptySellInReturnsReport(year int) SellInReturnsReport {
	return SellInReturnsReport{
		DataReady:           true,
		Year:                year,
		Months:              []int{},
		KPIs:                SellInReturnsKPI{MomDirection: "n/a"},
		Monthly:             []SellInReturnsMonthPoint{},
		Branches:            []SellInReturnsBranchRow{},
		ColumnTotals:        map[string]SellInReturnsCell{},
		Unallocated:         SellInReturnsUnallocated{ByMonth: map[string]SellInReturnsCell{}},
		TopReturnedProducts: []SellInReturnsTopProduct{},
		AvailableYears:      []int{},
		AvailableMonths:     []int{},
		Chains:              []domain.StoreMatrixChainOption{},
		BranchOptions:       []SellInReturnsOption{},
		ProductGroups:       []SellInReturnsOption{},
		ProductOptions:      []SellInReturnsOption{},
		Thresholds:          SellInReturnsThresholds{WarningPct: ReturnRateWarningPct, ErrorPct: ReturnRateErrorPct},
		ReturnRuleAR:        sellInReturnRuleAR,
	}
}

// AggregateSellInReturns builds the returns report from in-memory Sell-In rows of one tenant.
// Rows keep their sign; months come from each row's Year/MonthNum.
//
// Scope (RLS chain / region) limits everything. Options are computed in the scope for the
// selected year: chains; then, within the applied chain, months, branches, groups; products
// also within the applied group. A requested value missing from its options is dropped.
func AggregateSellInReturns(records []domain.SellInRecord, f SellInReturnsFilter) SellInReturnsReport {
	now := f.Now
	if now.IsZero() {
		now = time.Now()
	}
	scopeChain := domain.CanonicalChainKey(f.ScopeChain)
	region := cleanFilterValue(f.Region)
	regionMemo := map[string]string{}
	inScope := func(r domain.SellInRecord) bool {
		if scopeChain != "" && domain.CanonicalChainKey(sellInChainOf(r)) != scopeChain {
			return false
		}
		if region == "" {
			return true
		}
		if isUnallocatedSellIn(r) {
			return false
		}
		bk := branchKeyOf(r)
		reg, ok := regionMemo[bk]
		if !ok {
			reg = sellInRegionOf(r)
			regionMemo[bk] = reg
		}
		return reg == region
	}

	scoped := make([]domain.SellInRecord, 0, len(records))
	yearSet := map[int]bool{}
	for _, r := range records {
		if r.Year <= 0 || r.MonthNum < 1 || r.MonthNum > 12 || !inScope(r) {
			continue
		}
		scoped = append(scoped, r)
		yearSet[r.Year] = true
	}
	years := sortedInts(yearSet)

	year := f.Year
	if f.LatestYear {
		year = 0
		if len(years) > 0 {
			year = years[len(years)-1]
		}
	}
	rep := emptySellInReturnsReport(year)
	rep.AvailableYears = years
	if year <= 0 {
		return rep
	}

	// Chains in the scope and year.
	chainNames := map[string]string{}
	for _, r := range scoped {
		if r.Year != year {
			continue
		}
		raw := sellInChainOf(r)
		k := domain.CanonicalChainKey(raw)
		if _, ok := chainNames[k]; !ok {
			chainNames[k] = domain.ArabicChainLabel(getRetailChainDisplayName(raw))
		}
	}
	for _, k := range sortedKeys(chainNames) {
		rep.Chains = append(rep.Chains, domain.StoreMatrixChainOption{Key: k, DisplayName: chainNames[k]})
	}
	chain := domain.CanonicalChainKey(f.Chain)
	if _, ok := chainNames[chain]; !ok {
		chain = ""
	}

	// Months, branches, groups and products within the applied chain.
	monthSet := map[int]bool{}
	branchNames := map[string]string{}
	branchChains := map[string]string{}
	groupSet := map[string]bool{}
	type productOpt struct{ name, group string }
	products := map[string]productOpt{}
	for _, r := range scoped {
		if r.Year != year || (chain != "" && domain.CanonicalChainKey(sellInChainOf(r)) != chain) {
			continue
		}
		monthSet[r.MonthNum] = true
		if !isUnallocatedSellIn(r) {
			bk := branchKeyOf(r)
			name := strings.TrimSpace(r.CustomerName)
			if name == "" {
				name = bk
			}
			if cur, ok := branchNames[bk]; !ok || name < cur {
				branchNames[bk] = name
				branchChains[bk] = domain.CanonicalChainKey(sellInChainOf(r))
			}
		}
		g := productGroupNameOf(r)
		if g != "" {
			groupSet[g] = true
		}
		if pk := productKeyOf(r); pk != "" {
			name := productNameOf(r)
			if cur, ok := products[pk]; !ok || name < cur.name {
				products[pk] = productOpt{name: name, group: g}
			}
		}
	}
	rep.AvailableMonths = sortedInts(monthSet)
	for _, k := range sortedKeys(branchNames) {
		rep.BranchOptions = append(rep.BranchOptions, SellInReturnsOption{Key: k, Name: branchNames[k], Chain: branchChains[k]})
	}
	sort.SliceStable(rep.BranchOptions, func(i, j int) bool { return rep.BranchOptions[i].Name < rep.BranchOptions[j].Name })
	for _, g := range sortedStrings(groupSet) {
		rep.ProductGroups = append(rep.ProductGroups, SellInReturnsOption{Key: g, Name: g})
	}

	group := cleanFilterValue(f.ProductGroup)
	if !groupSet[group] {
		group = ""
	}
	for _, k := range sortedKeys(products) {
		p := products[k]
		if group != "" && p.group != group {
			continue
		}
		rep.ProductOptions = append(rep.ProductOptions, SellInReturnsOption{Key: k, Name: p.name, Group: p.group})
	}
	sort.SliceStable(rep.ProductOptions, func(i, j int) bool { return rep.ProductOptions[i].Name < rep.ProductOptions[j].Name })

	branch := cleanFilterValue(f.Branch)
	if _, ok := branchNames[branch]; !ok {
		branch = ""
	}
	product := cleanFilterValue(f.Product)
	if p, ok := products[product]; !ok || (group != "" && p.group != group) {
		product = ""
	}
	month := f.Month
	if month < 0 || month > 12 || (month > 0 && !monthSet[month]) {
		month = 0
	}
	rep.Month = month
	rep.Applied = SellInReturnsAppliedFilters{Month: month, Chain: chain, Branch: branch, Product: product, ProductGroup: group}

	matches := func(r domain.SellInRecord) bool {
		if chain != "" && domain.CanonicalChainKey(sellInChainOf(r)) != chain {
			return false
		}
		if branch != "" && (isUnallocatedSellIn(r) || branchKeyOf(r) != branch) {
			return false
		}
		if product != "" && productKeyOf(r) != product {
			return false
		}
		if group != "" && productGroupNameOf(r) != group {
			return false
		}
		return true
	}
	rows := make([]domain.SellInRecord, 0, len(scoped)/2+1)
	latestMonth := 0
	for _, r := range scoped {
		if r.Year == year && matches(r) {
			rows = append(rows, r)
			latestMonth = max(latestMonth, r.MonthNum)
		}
	}
	// MoM focus: the selected month, else the latest month with data under the filters. Its
	// previous calendar month may be December of the year before.
	focusYear, focusMonth := year, month
	if focusMonth == 0 {
		focusMonth = latestMonth
	}
	prevYear, prevMonth := previousMonth(focusYear, focusMonth)
	if focusMonth > 0 && prevYear != year {
		for _, r := range scoped {
			if r.Year == prevYear && r.MonthNum == prevMonth && matches(r) {
				rows = append(rows, r)
			}
		}
	}
	classes := classifySellInRows(rows)

	monthly := map[int]*returnsAcc{}
	var prevAcc returnsAcc
	branchAcc := map[string]map[int]*returnsAcc{}
	branchInfo := map[string]*SellInReturnsBranchRow{}
	unalloc := map[int]*returnsAcc{}
	type prodAgg struct {
		acc               returnsAcc
		name, code, group string
	}
	productAgg := map[string]*prodAgg{}

	for i, r := range rows {
		cls := classes[i]
		if r.Year != year {
			prevAcc.add(r, cls)
			continue
		}
		if r.Year == prevYear && r.MonthNum == prevMonth {
			prevAcc.add(r, cls)
		}
		m := r.MonthNum
		if monthly[m] == nil {
			monthly[m] = &returnsAcc{}
		}
		monthly[m].add(r, cls)
		if month > 0 && m != month {
			continue
		}

		pk := productKeyOf(r)
		pa := productAgg[pk]
		if pa == nil {
			pa = &prodAgg{name: productNameOf(r), code: pk, group: productGroupNameOf(r)}
			productAgg[pk] = pa
		}
		pa.acc.add(r, cls)

		if isUnallocatedSellIn(r) {
			if unalloc[m] == nil {
				unalloc[m] = &returnsAcc{}
			}
			unalloc[m].add(r, cls)
			continue
		}
		bk := branchKeyOf(r)
		if branchAcc[bk] == nil {
			branchAcc[bk] = map[int]*returnsAcc{}
			raw := sellInChainOf(r)
			branchInfo[bk] = &SellInReturnsBranchRow{
				BranchKey:  bk,
				BranchName: branchNames[bk],
				Chain:      domain.CanonicalChainKey(raw),
				ChainName:  domain.ArabicChainLabel(getRetailChainDisplayName(raw)),
				Region:     sellInRegionOf(r),
			}
			if branchInfo[bk].BranchName == "" {
				branchInfo[bk].BranchName = bk
			}
		}
		if branchAcc[bk][m] == nil {
			branchAcc[bk][m] = &returnsAcc{}
		}
		branchAcc[bk][m].add(r, cls)
	}

	// Pivot columns: the selected month, else every month with data under the filters.
	if month > 0 {
		rep.Months = []int{month}
	} else {
		rep.Months = sortedIntKeys(monthly)
	}

	colAcc := map[int]*returnsAcc{}
	var grandAcc returnsAcc
	for bk, byMonth := range branchAcc {
		row := branchInfo[bk]
		row.ByMonth = map[string]SellInReturnsCell{}
		var total returnsAcc
		for m, a := range byMonth {
			row.ByMonth[monthKey(m)] = a.cell()
			total.merge(a)
			if colAcc[m] == nil {
				colAcc[m] = &returnsAcc{}
			}
			colAcc[m].merge(a)
		}
		row.Total = total.cell()
		grandAcc.merge(&total)
		rep.Branches = append(rep.Branches, *row)
	}
	sort.SliceStable(rep.Branches, func(i, j int) bool {
		a, b := rep.Branches[i], rep.Branches[j]
		if a.Total.ReturnsValueEGP != b.Total.ReturnsValueEGP {
			return a.Total.ReturnsValueEGP > b.Total.ReturnsValueEGP
		}
		if a.BranchName != b.BranchName {
			return a.BranchName < b.BranchName
		}
		return a.BranchKey < b.BranchKey
	})
	for _, m := range rep.Months {
		if a := colAcc[m]; a != nil {
			rep.ColumnTotals[monthKey(m)] = a.cell()
		}
	}
	rep.GrandTotal = grandAcc.cell()

	var unallocTotal returnsAcc
	for m, a := range unalloc {
		rep.Unallocated.ByMonth[monthKey(m)] = a.cell()
		unallocTotal.merge(a)
	}
	rep.Unallocated.Rows = unallocTotal.rows
	rep.Unallocated.Total = unallocTotal.cell()

	// Monthly table and KPIs (branch rows + unallocated).
	var periodAcc returnsAcc
	for _, m := range sortedIntKeys(monthly) {
		a := monthly[m]
		rep.Monthly = append(rep.Monthly, SellInReturnsMonthPoint{
			Year:              year,
			MonthNum:          m,
			MonthAR:           arabicMonthNamesReturns[m],
			Partial:           monthIsPartial(year, m, now),
			SellInReturnsCell: a.cell(),
		})
		if month == 0 || m == month {
			periodAcc.merge(a)
		}
	}

	k := SellInReturnsKPI{SellInReturnsCell: periodAcc.cell(), MomDirection: "n/a"}
	if focus := monthly[focusMonth]; focusMonth > 0 && focus != nil {
		k.FocusYear, k.FocusMonth = focusYear, focusMonth
		k.FocusPartial = monthIsPartial(focusYear, focusMonth, now)
		k.FocusReturnsEGP = round2(focus.returns)
		k.PrevYear, k.PrevMonth = prevYear, prevMonth
		k.PrevHasData = prevAcc.rows > 0
		k.PrevReturnsValueEGP = round2(prevAcc.returns)
		if k.PrevHasData && prevAcc.returns > 0.005 {
			pct := round2((focus.returns - prevAcc.returns) / prevAcc.returns * 100)
			k.MomChangePct = &pct
			switch {
			case pct > 0.05:
				k.MomDirection = "up"
			case pct < -0.05:
				k.MomDirection = "down"
			default:
				k.MomDirection = "flat"
			}
		}
	}
	rep.KPIs = k

	for _, pa := range productAgg {
		if pa.acc.returns <= 0.005 {
			continue
		}
		var share *float64
		if periodAcc.returns > 0.005 {
			s := round2(pa.acc.returns / periodAcc.returns * 100)
			share = &s
		}
		c := pa.acc.cell()
		rep.TopReturnedProducts = append(rep.TopReturnedProducts, SellInReturnsTopProduct{
			ProductCode:      pa.code,
			ProductName:      pa.name,
			ProductGroup:     pa.group,
			ReturnsValueEGP:  c.ReturnsValueEGP,
			ReturnsQty:       c.ReturnsQty,
			GrossValueEGP:    c.GrossValueEGP,
			NetValueEGP:      c.NetValueEGP,
			ReturnPctOfGross: c.ReturnPctOfGross,
			ShareOfReturns:   share,
		})
	}
	sort.SliceStable(rep.TopReturnedProducts, func(i, j int) bool {
		a, b := rep.TopReturnedProducts[i], rep.TopReturnedProducts[j]
		if a.ReturnsValueEGP != b.ReturnsValueEGP {
			return a.ReturnsValueEGP > b.ReturnsValueEGP
		}
		if a.ProductName != b.ProductName {
			return a.ProductName < b.ProductName
		}
		return a.ProductCode < b.ProductCode
	})
	if len(rep.TopReturnedProducts) > TopReturnedProductsLimit {
		rep.TopReturnedProducts = rep.TopReturnedProducts[:TopReturnedProductsLimit]
	}
	for i := range rep.TopReturnedProducts {
		rep.TopReturnedProducts[i].Rank = i + 1
	}
	return rep
}

func sortedInts(m map[int]bool) []int {
	out := make([]int, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Ints(out)
	return out
}

func sortedIntKeys[V any](m map[int]V) []int {
	out := make([]int, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Ints(out)
	return out
}

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

func sortedStrings(m map[string]bool) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
