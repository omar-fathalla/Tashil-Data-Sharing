package bigquery

import (
	"context"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// cpfrSellThroughThresholdPct is the one sell-through bar used by the month health label and
// the UI tone: at or above it Sell-Out keeps pace with Sell-In.
const cpfrSellThroughThresholdPct = 75.0

// cpfrOverstockMinDOI is the minimum cover (days) above which a row counts as overstock; it is
// raised to lead time + safety stock when those are longer.
const cpfrOverstockMinDOI = 30

const cpfrDefaultLeadTimeDays = 4
const cpfrDefaultSafetyStockDays = 7

// cpfrW1W2Days is the span the W1+W2 Sell-In rows cover (first two weeks of the month).
const cpfrW1W2Days = 14.0

// cpfrDerivedSellThrough converts Cashier Sell-Out into an estimated Sell-In for demo chains
// that have Sell-Out but no Sell-In sheet. Rows built this way are flagged estimated.
const cpfrDerivedSellThrough = 0.918

const cpfrGuessedUnitsPerCarton = 12

var cpfrMonthNamesAR = [...]string{"يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"}
var cpfrMonthNamesEN = [...]string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}

func cpfrMonthAR(m int) string {
	if m < 1 || m > 12 {
		return ""
	}
	return cpfrMonthNamesAR[m-1]
}

// cpfrRegionLabels names the GP SOP branch codes. The Sell-In parser stores the governorate of
// unknown codes as «الاسكندرية», so the label must come from the code, never the governorate.
var cpfrRegionLabels = map[string]string{
	"ALX": "الإسكندرية",
	"BRG": "برج العرب",
	"CIR": "القاهرة",
	"CAI": "القاهرة",
	"GIZ": "الجيزة",
	"TNT": "طنطا",
	"BHR": "البحيرة",
	"MNS": "المنصورة",
	"LXR": "الأقصر",
	"ASW": "أسوان",
	"ASY": "أسيوط",
	"SOH": "سوهاج",
	"QNA": "قنا",
	"MNY": "المنيا",
	"ISM": "الإسماعيلية",
	"SUZ": "السويس",
	"PSD": "بورسعيد",
	"DMT": "دمياط",
	"MTR": "مطروح",
	"HRG": "الغردقة",
}

var arabicLetterRE = regexp.MustCompile(`[\x{0600}-\x{06FF}]`)

// CPFRRegionLabel is the Arabic name of a Sell-In region code («فرع XYZ» for unknown codes).
func CPFRRegionLabel(code string) string {
	c := strings.ToUpper(strings.TrimSpace(code))
	if c == "" {
		return "غير محدد"
	}
	if l, ok := cpfrRegionLabels[c]; ok {
		return l
	}
	if arabicLetterRE.MatchString(code) {
		return strings.TrimSpace(code)
	}
	return "فرع " + c
}

// cpfrSectorLabels: MT is the detergents / home-care division, CC is car care (Rapido) — the
// same meaning the Sell-In parser and inferBrandAndSectorFromSKU use.
var cpfrSectorLabels = map[string]string{
	"MT": "المنظفات والعناية المنزلية",
	"CC": "العناية بالسيارات",
}

// CPFRSectorLabel is the Arabic name of a sector code.
func CPFRSectorLabel(code string) string {
	c := strings.ToUpper(strings.TrimSpace(code))
	if l, ok := cpfrSectorLabels[c]; ok {
		return l
	}
	if c == "" {
		return "غير محدد"
	}
	return strings.TrimSpace(code)
}

// isQATestChain reports QA / test chains that must never reach production lists or totals.
func isQATestChain(chain string) bool {
	k := strings.ReplaceAll(domain.CanonicalChainKey(chain), "-", "")
	if strings.Contains(k, "qatest") || strings.HasPrefix(k, "testchain") {
		return true
	}
	d := strings.ToLower(getRetailChainDisplayName(chain))
	return strings.Contains(d, "qa test") || strings.Contains(d, "qa-test")
}

// cpfrChainLabel is the Arabic chain name without the Latin parenthetical.
func cpfrChainLabel(chain string) string {
	return domain.ArabicChainLabel(getRetailChainDisplayName(chain))
}

// parseCPFRSellOutDate reads a Sell-Out transaction date strictly. Unparseable dates are
// rejected (counted, never booked into a default month).
func parseCPFRSellOutDate(s string) (int, int, bool) {
	s = strings.TrimSpace(s)
	if s == "" {
		return 0, 0, false
	}
	if t, err := time.Parse(time.RFC3339, s); err == nil {
		return validCPFRYearMonth(t.Year(), int(t.Month()))
	}
	for _, layout := range []string{"2006-01-02", "2006/01/02", "2006-1-2", "2006/1/2", "02/01/2006", "02-01-2006", "2/1/2006", "2-1-2006"} {
		cand := s
		if i := strings.IndexAny(cand, " T"); i > 0 {
			cand = cand[:i]
		}
		if t, err := time.Parse(layout, cand); err == nil {
			return validCPFRYearMonth(t.Year(), int(t.Month()))
		}
	}
	for _, layout := range []string{"2006-01", "2006/01"} {
		if t, err := time.Parse(layout, s); err == nil {
			return validCPFRYearMonth(t.Year(), int(t.Month()))
		}
	}
	return 0, 0, false
}

func validCPFRYearMonth(y, m int) (int, int, bool) {
	if y < 2000 || y > 2100 || m < 1 || m > 12 {
		return 0, 0, false
	}
	return y, m, true
}

// cpfrFold folds Arabic letter variants, diacritics and Latin case so region / chain names
// typed differently still match.
func cpfrFold(s string) string {
	s = regexp.MustCompile("[\u064B-\u065F\u0670\u0640]").ReplaceAllString(s, "")
	s = strings.NewReplacer("أ", "ا", "إ", "ا", "آ", "ا", "ٱ", "ا", "ة", "ه", "ى", "ي").Replace(s)
	return strings.Join(strings.Fields(strings.ToLower(s)), " ")
}

type cpfrYM struct{ year, month int }

type cpfrFamYM struct {
	ym  cpfrYM
	fam string
}

func (a cpfrYM) before(b cpfrYM) bool {
	return a.year < b.year || (a.year == b.year && a.month < b.month)
}

func daysInMonth(year, month int) int {
	return time.Date(year, time.Month(month)+1, 0, 0, 0, 0, 0, time.UTC).Day()
}

type cpfrSellOutRow struct {
	chain         string
	ym            cpfrYM
	units         int
	revenue       float64
	cases         float64
	upcGuessed    bool
	famKey        string
	brand         string
	sector        string
	costIncl      float64
	costExcl      float64
	hasCost       bool
	missingReason string
	itemCode      string
	barcode       string
	sku           string
	rawSKU        string
	category      string
	pm            domain.ProductMasterItem
	pmOk          bool
	seed          bool
}

type cpfrSellInRow struct {
	rec     domain.SellInRecord
	chain   string
	ym      cpfrYM
	region  string
	sector  string
	brand   string
	product string
	famKey  string
	upc     int
	derived bool
}

type cpfrSnapshot struct {
	tenant          string
	filename        string
	sellOut         []cpfrSellOutRow
	sellIn          []cpfrSellInRow
	rejectedSellOut int
}

// cpfrSnapshot copies and enriches the tenant's rows under the read lock; the aggregation runs
// afterwards without holding c.mu.
func (c *Client) cpfrSnapshot(normTenant string) *cpfrSnapshot {
	c.mu.RLock()
	defer c.mu.RUnlock()

	snap := &cpfrSnapshot{tenant: normTenant, filename: c.sellInFilename[normTenant]}
	qa := map[string]bool{}
	isQA := func(k string) bool {
		v, ok := qa[k]
		if !ok {
			v = isQATestChain(k)
			qa[k] = v
		}
		return v
	}

	chainsWithSellIn := map[string]bool{}
	for _, r := range c.sellInRecords[normTenant] {
		if r.IsSellInPlan() {
			continue
		}
		ch := enrichmentChainKey(r.CustomerName, r.RetailerChain, true)
		if ch == "" || isQA(ch) {
			continue
		}
		if _, _, ok := validCPFRYearMonth(r.Year, r.MonthNum); !ok {
			continue
		}
		rec := r
		if rec.TotalUnitsSupplied == 0 || rec.CanonicalFamilyKey == "" {
			c.enrichSellInRecordLocked(&rec)
		}
		rec.RetailerChain = ch
		chainsWithSellIn[ch] = true
		snap.sellIn = append(snap.sellIn, newCPFRSellInRow(rec, false))
	}

	type profEntry struct {
		p  domain.ChainDiscountProfile
		ok bool
	}
	profs := map[string]profEntry{}
	type derivedKey struct {
		chain string
		ym    cpfrYM
		sku   string
		store string
	}
	type derivedAcc struct {
		rev      float64
		units    int
		upc      int
		category string
		itemCode string
		barcode  string
	}
	derived := map[derivedKey]*derivedAcc{}
	var derivedOrder []derivedKey

	for _, r := range c.records {
		if !matchTenant(r.TenantID, normTenant) || !isOwnRecord(r) {
			continue
		}
		ch := enrichmentChainKey("", r.RetailerChain, false)
		if ch == "" || isQA(ch) {
			continue
		}
		y, m, ok := parseCPFRSellOutDate(r.TransactionDate)
		if !ok {
			snap.rejectedSellOut++
			continue
		}
		pm, pmOk := c.lookupProductMasterLocked(normTenant, r.ItemCode, r.Barcode, r.SKUName)
		upc := r.UnitsPerCarton
		guessed := false
		if upc <= 0 {
			if pmOk && pm.UnitsPerCarton > 0 {
				upc = pm.UnitsPerCarton
			} else {
				upc = cpfrGuessedUnitsPerCarton
				guessed = true
			}
		}
		pe, seen := profs[ch]
		if !seen {
			p, ok := c.chainDiscountProfile(normTenant, ch)
			pe = profEntry{p, ok}
			profs[ch] = pe
		}
		unitCostIncl, _, missingReason := resolveFactoryUnitCostForChain(r.FactoryUnitCost, pm, pmOk, pe.p, pe.ok)
		vat := chainVATRate(pe.p, pe.ok, pm, pmOk)
		brand, sector := inferBrandAndSectorFromSKU(r.SKUName, r.Category)
		var fam string
		if pmOk {
			fam = CanonicalSellInFamilyKey(&pm, r.SKUName)
		} else {
			fam = CanonicalSellInFamilyKey(nil, r.SKUName)
		}
		snap.sellOut = append(snap.sellOut, cpfrSellOutRow{
			chain: ch, ym: cpfrYM{y, m}, units: r.QuantitySold, revenue: r.NetRevenue,
			cases: float64(r.QuantitySold) / float64(upc), upcGuessed: guessed, famKey: fam,
			brand: brand, sector: sector,
			costIncl: float64(r.QuantitySold) * unitCostIncl, costExcl: float64(r.QuantitySold) * unitCostIncl / (1.0 + vat),
			hasCost: unitCostIncl > 0, missingReason: missingReason,
			itemCode: r.ItemCode, barcode: r.Barcode, sku: r.SKUName, rawSKU: r.RetailerRawSKUName, category: r.Category,
			pm: pm, pmOk: pmOk, seed: strings.HasPrefix(r.IngestionBatchID, "batch_seed_"),
		})

		if normTenant != "tenant-adeco" && !chainsWithSellIn[ch] && r.NetRevenue > 0 {
			dk := derivedKey{chain: ch, ym: cpfrYM{y, m}, sku: r.SKUName, store: r.StoreName}
			acc := derived[dk]
			if acc == nil {
				acc = &derivedAcc{upc: upc, category: r.Category, itemCode: r.ItemCode, barcode: r.Barcode}
				derived[dk] = acc
				derivedOrder = append(derivedOrder, dk)
			}
			acc.rev += r.NetRevenue
			acc.units += r.QuantitySold
		}
	}

	for _, dk := range derivedOrder {
		acc := derived[dk]
		brand, sector := inferBrandAndSectorFromSKU(dk.sku, acc.category)
		cases := float64(acc.units) / float64(acc.upc) / cpfrDerivedSellThrough
		rec := domain.SellInRecord{
			TenantID: normTenant, RetailerChain: dk.chain, Year: dk.ym.year, MonthNum: dk.ym.month,
			PeriodWeek: "Full Month", Sector: sector, Brand: brand, SubCategory: acc.category,
			CustomerName: cpfrChainLabel(dk.chain), CustomerBranchCode: dk.store,
			ItemCode: acc.itemCode, Barcode: acc.barcode, ItemName: dk.sku, UnitsPerCarton: acc.upc,
			PromotionType: "عادي", NetQtyCases: cases, NetValueEGP: acc.rev / cpfrDerivedSellThrough,
			TransactionType: "مسحوبات بيع (Sale)",
		}
		c.enrichSellInRecordLocked(&rec)
		rec.RetailerChain = dk.chain
		snap.sellIn = append(snap.sellIn, newCPFRSellInRow(rec, true))
	}
	return snap
}

func newCPFRSellInRow(rec domain.SellInRecord, derived bool) cpfrSellInRow {
	brand, sector := rec.Brand, strings.ToUpper(strings.TrimSpace(rec.Sector))
	if brand == "" || brand == "عام" || strings.EqualFold(brand, "other") || strings.EqualFold(brand, "general") || brand == "منتجات الشركة" {
		ib, is := inferBrandAndSectorFromSKU(rec.ItemName, rec.SubCategory)
		brand = ib
		if sector == "" || sector == "عام" {
			sector = is
		}
	}
	if sector == "" {
		_, sector = inferBrandAndSectorFromSKU(rec.ItemName, rec.SubCategory)
	}
	fam := rec.CanonicalFamilyKey
	if fam == "" {
		fam = CanonicalSellInFamilyKey(nil, rec.ItemName)
	}
	return cpfrSellInRow{
		rec: rec, chain: rec.RetailerChain, ym: cpfrYM{rec.Year, rec.MonthNum},
		region: strings.ToUpper(strings.TrimSpace(rec.RegionCode)), sector: sector, brand: brand,
		product: productKeyOf(rec), famKey: fam, upc: rec.UnitsPerCarton, derived: derived,
	}
}

// GetCPFRDashboard computes the CPFR page: Sell-In vs. Cashier Sell-Out per month, the running
// stock balance, SKU × region replenishment, the month-end forecast, brands / regions / reps and
// returns, for the requested chain, period and role scope.
func (c *Client) GetCPFRDashboard(ctx context.Context, tenantID string, filter CPFRFilter) (*domain.CPFRDashboardPayload, error) {
	_ = ctx
	normTenant := normalizeTenantKey(tenantID)
	snap := c.cpfrSnapshot(normTenant)
	chain := cpfrEffectiveChain(filter)
	var prof domain.ChainDiscountProfile
	var hasProf bool
	if chain != "" {
		prof, hasProf = c.chainDiscountProfile(normTenant, chain)
	}
	return buildCPFRDashboard(snap, filter, prof, hasProf, time.Now()), nil
}

func cpfrCleanChain(v string) string {
	v = strings.TrimSpace(v)
	if isAllValue(v) {
		return ""
	}
	return enrichmentChainKey("", v, false)
}

func cpfrEffectiveChain(f CPFRFilter) string {
	if s := cpfrCleanChain(f.ScopeChain); s != "" {
		return s
	}
	return cpfrCleanChain(f.RetailerChain)
}

func cpfrRegionMatches(code, filter string) bool {
	if filter == "" {
		return true
	}
	if strings.EqualFold(strings.TrimSpace(code), strings.TrimSpace(filter)) {
		return true
	}
	return cpfrFold(CPFRRegionLabel(code)) == cpfrFold(filter)
}

// classSign is +1 for rows that add to net Sell-In (sales, reversed sales) and −1 for returns
// and invoice reversals, so a return stored with a positive value still lowers net.
func classSign(cls rowClass) float64 {
	if cls == classReturn || cls == classReversal {
		return -1
	}
	return 1
}

type cpfrSellInAcc struct {
	netEGP, netCases, gross, returns, returnCases float64
	units                                         float64
	grossInclVAT, vat, tons, expCases, expEGP     float64
	rows                                          int
	weekly, derived                               bool
	skus                                          map[string]bool
	mt, cc                                        float64
}

func (a *cpfrSellInAcc) add(r *cpfrSellInRow, cls rowClass) {
	s := classSign(cls)
	v, q := math.Abs(r.rec.NetValueEGP), math.Abs(r.rec.NetQtyCases)
	a.rows++
	a.netEGP += s * v
	a.netCases += s * q
	a.units += s * math.Abs(float64(r.rec.TotalUnitsSupplied))
	a.grossInclVAT += s * math.Abs(r.rec.GrossValueInclVATEGP)
	a.vat += s * math.Abs(r.rec.VATAmountEGP)
	a.tons += r.rec.WeightTons
	a.expCases += r.rec.ExpectedQtyCases
	a.expEGP += r.rec.ExpectedValueEGP
	switch cls {
	case classReturn:
		a.returns += v
		a.returnCases += q
	case classSale:
		a.gross += v
	}
	if r.rec.PeriodWeek == "W1" || r.rec.PeriodWeek == "W2" {
		a.weekly = true
	}
	if r.derived {
		a.derived = true
	}
	if a.skus == nil {
		a.skus = map[string]bool{}
	}
	if r.product != "" {
		a.skus[r.product] = true
	}
	if r.sector == "CC" {
		a.cc += s * v
	} else {
		a.mt += s * v
	}
}

type cpfrSellOutAcc struct {
	units, missingUnits                float64
	revenue, cases, costIncl, costExcl float64
	revWithCost, missingRev            float64
	seed, upcGuessed                   bool
}

func (a *cpfrSellOutAcc) addRow(r *cpfrSellOutRow) {
	a.units += float64(r.units)
	a.revenue += r.revenue
	a.cases += r.cases
	a.costIncl += r.costIncl
	a.costExcl += r.costExcl
	if r.hasCost {
		a.revWithCost += r.revenue
	} else {
		a.missingRev += r.revenue
		a.missingUnits += float64(r.units)
	}
	a.seed = a.seed || r.seed
	a.upcGuessed = a.upcGuessed || r.upcGuessed
}

func (a *cpfrSellOutAcc) addScaled(b *cpfrSellOutAcc, share float64) {
	a.units += b.units * share
	a.missingUnits += b.missingUnits * share
	a.revenue += b.revenue * share
	a.cases += b.cases * share
	a.costIncl += b.costIncl * share
	a.costExcl += b.costExcl * share
	a.revWithCost += b.revWithCost * share
	a.missingRev += b.missingRev * share
	a.seed = a.seed || b.seed
	a.upcGuessed = a.upcGuessed || b.upcGuessed
}

func (a *cpfrSellOutAcc) has() bool { return a != nil && (a.units > 0 || a.revenue > 0) }

func pctPtr(num, den float64) *float64 {
	if den <= 0.005 || num == 0 && den == 0 {
		return nil
	}
	p := round2(num / den * 100)
	return &p
}

func f64Ptr(v float64) *float64 {
	r := round2(v)
	return &r
}

type cpfrNoteSet struct {
	seen  map[string]bool
	notes []string
}

func (n *cpfrNoteSet) add(s string) {
	if n.seen == nil {
		n.seen = map[string]bool{}
	}
	if !n.seen[s] {
		n.seen[s] = true
		n.notes = append(n.notes, s)
	}
}

const (
	cpfrNoteDerived   = "التوريد في بعض السلاسل متقدَّر من مبيعات الكاشير لأن مفيش شيت توريد مرفوع لها."
	cpfrNoteSeed      = "مبيعات الكاشير المعروضة بيانات تجريبية، مش شيت كاشير مرفوع."
	cpfrNoteUPC       = "بعض الأصناف مفيش لها عدد قطع في الكرتونة في دليل الأصناف، فاتحسبت 12 قطعة."
	cpfrNoteRegion    = "مبيعات الكاشير مش متسجلة بالمنطقة، فمبيعات المنطقة متوزعة حسب نصيبها من التوريد لكل عائلة أصناف."
	cpfrNoteAllocated = "مبيعات الكاشير متسجلة بعائلة الصنف، فبتتوزع على الأصناف والمناطق حسب نصيب كل واحد من التوريد؛ الرصيد والتغطية تقديرية."
	cpfrNoteRep       = "فلتر المندوب بيطبق على التوريد بس؛ مبيعات الكاشير مش متسجلة بالمندوب."
)

func buildCPFRDashboard(snap *cpfrSnapshot, filter CPFRFilter, poProf domain.ChainDiscountProfile, poHasProf bool, now time.Time) *domain.CPFRDashboardPayload {
	chainF := cpfrEffectiveChain(filter)
	regionF := strings.TrimSpace(filter.ScopeRegion)
	if regionF == "" && !isAllValue(filter.RegionCode) {
		regionF = strings.TrimSpace(filter.RegionCode)
	}
	sectorF := strings.ToUpper(cleanFilterValue(filter.Sector))
	brandF := cleanFilterValue(filter.Brand)
	repF := cleanFilterValue(filter.SalesRep)
	statusF := strings.ToLower(cleanFilterValue(filter.StockStatus))
	searchQ := strings.TrimSpace(filter.SearchQuery)
	lead := filter.LeadTimeDays
	if lead <= 0 {
		lead = cpfrDefaultLeadTimeDays
	}
	safety := filter.SafetyStockDays
	if safety <= 0 {
		safety = cpfrDefaultSafetyStockDays
	}
	hide := filter.HideFinancials

	chainOK := func(ch string) bool {
		return chainF == "" || domain.CanonicalChainKey(ch) == domain.CanonicalChainKey(chainF)
	}
	scopeRegion := strings.TrimSpace(filter.ScopeRegion)

	var notes cpfrNoteSet

	// Row classes (sale / return / reversal) follow the Returns page.
	recs := make([]domain.SellInRecord, len(snap.sellIn))
	for i := range snap.sellIn {
		recs[i] = snap.sellIn[i].rec
	}
	classes := classifySellInRows(recs)

	// base = chain / sector / brand / rep / search; the region filter is applied separately
	// because Sell-Out allocation needs every region's supply.
	var base []int
	optYears := map[int]bool{}
	optMonthsByYear := map[int]map[int]bool{}
	optChains := map[string]bool{}
	optSectors := map[string]bool{}
	for i := range snap.sellIn {
		r := &snap.sellIn[i]
		if scopeOK := cpfrScopeChainOK(filter, r.chain); scopeOK && cpfrRegionMatches(r.region, scopeRegion) {
			optChains[r.chain] = true
		}
		if !chainOK(r.chain) {
			continue
		}
		if cpfrRegionMatches(r.region, scopeRegion) {
			optYears[r.ym.year] = true
			if optMonthsByYear[r.ym.year] == nil {
				optMonthsByYear[r.ym.year] = map[int]bool{}
			}
			optMonthsByYear[r.ym.year][r.ym.month] = true
			if r.sector != "" {
				optSectors[r.sector] = true
			}
		}
		if sectorF != "" && !strings.EqualFold(r.sector, sectorF) {
			continue
		}
		if brandF != "" && !strings.EqualFold(r.brand, brandF) {
			continue
		}
		if repF != "" && !strings.EqualFold(strings.TrimSpace(r.rec.SalesRep), repF) {
			continue
		}
		if searchQ != "" && !domain.MatchesProductSearchQuery(searchQ, r.rec.ItemCode, r.rec.Barcode, r.rec.ItemName, r.rec.DepartmentAr, r.rec.SubCategory, r.brand) {
			continue
		}
		base = append(base, i)
	}
	if repF != "" {
		notes.add(cpfrNoteRep)
	}

	var soBase []int
	for i := range snap.sellOut {
		r := &snap.sellOut[i]
		if cpfrScopeChainOK(filter, r.chain) && scopeRegion == "" {
			optChains[r.chain] = true
		}
		if !chainOK(r.chain) {
			continue
		}
		if scopeRegion == "" {
			optYears[r.ym.year] = true
			if optMonthsByYear[r.ym.year] == nil {
				optMonthsByYear[r.ym.year] = map[int]bool{}
			}
			optMonthsByYear[r.ym.year][r.ym.month] = true
			if r.sector != "" {
				optSectors[r.sector] = true
			}
		}
		if sectorF != "" && !strings.EqualFold(r.sector, sectorF) {
			continue
		}
		if brandF != "" && !strings.EqualFold(r.brand, brandF) {
			continue
		}
		if searchQ != "" && !domain.MatchesProductSearchQuery(searchQ, r.itemCode, r.barcode, r.sku, r.rawSKU, r.category, r.brand) {
			continue
		}
		soBase = append(soBase, i)
	}

	// Period resolution.
	years := make([]int, 0, len(optYears))
	for y := range optYears {
		years = append(years, y)
	}
	sort.Ints(years)
	year := filter.Year
	if year <= 0 && len(years) > 0 {
		year = years[len(years)-1]
	}
	months := make([]int, 0, 12)
	for m := range optMonthsByYear[year] {
		months = append(months, m)
	}
	sort.Ints(months)
	month := filter.Month
	switch {
	case month == CPFRMonthLatest:
		month = 0
		if len(months) > 0 {
			month = months[len(months)-1]
		}
	case month < 0 || month > 12:
		month = 0
	}
	endMonth := month
	if endMonth == 0 {
		endMonth = 12
	}
	windowEnd := cpfrYM{year, endMonth}
	inPeriod := func(ym cpfrYM) bool {
		if ym.year != year {
			return false
		}
		return month == 0 || ym.month == month
	}

	// Monthly Sell-In (region-filtered).
	siMonth := map[cpfrYM]*cpfrSellInAcc{}
	for _, i := range base {
		r := &snap.sellIn[i]
		if cpfrRegionMatches(r.region, regionF) {
			acc := siMonth[r.ym]
			if acc == nil {
				acc = &cpfrSellInAcc{}
				siMonth[r.ym] = acc
			}
			acc.add(r, classes[i])
		}
	}

	// Monthly Sell-Out (chain / sector / brand / search) and per family.
	soMonthAll := map[cpfrYM]*cpfrSellOutAcc{}
	soFam := map[cpfrFamYM]*cpfrSellOutAcc{}
	for _, i := range soBase {
		r := &snap.sellOut[i]
		acc := soMonthAll[r.ym]
		if acc == nil {
			acc = &cpfrSellOutAcc{}
			soMonthAll[r.ym] = acc
		}
		acc.addRow(r)
		fk := cpfrFamYM{r.ym, r.famKey}
		fa := soFam[fk]
		if fa == nil {
			fa = &cpfrSellOutAcc{}
			soFam[fk] = fa
		}
		fa.addRow(r)
	}
	soMonth := soMonthAll
	if regionF != "" {
		// Cashier rows carry no region: each family's Sell-Out goes to the region by the
		// region's share of that family's positive net supply up to the end of the period.
		famAll, famRegion := cpfrFamilyRegionSupply(snap, base, classes, windowEnd, regionF)
		soMonth = map[cpfrYM]*cpfrSellOutAcc{}
		for fk, fa := range soFam {
			all := famAll[fk.fam]
			if all <= 0 {
				continue
			}
			share := famRegion[fk.fam] / all
			if share <= 0 {
				continue
			}
			acc := soMonth[fk.ym]
			if acc == nil {
				acc = &cpfrSellOutAcc{}
				soMonth[fk.ym] = acc
			}
			acc.addScaled(fa, share)
		}
	}

	// Chronological months with any data; the running balance moves only on matched months.
	ymSet := map[cpfrYM]bool{}
	for ym := range siMonth {
		ymSet[ym] = true
	}
	for ym, a := range soMonth {
		if a.has() {
			ymSet[ym] = true
		}
	}
	allYMs := make([]cpfrYM, 0, len(ymSet))
	for ym := range ymSet {
		allYMs = append(allYMs, ym)
	}
	sort.Slice(allYMs, func(i, j int) bool { return allYMs[i].before(allYMs[j]) })

	type monthCalc struct {
		item    domain.ReconciliationMonthItem
		matched bool
		si      *cpfrSellInAcc
		so      *cpfrSellOutAcc
	}
	calcs := make([]monthCalc, 0, len(allYMs))
	var runCases, cumNetEGP, cumNetCases float64
	hasRun := false
	for _, ym := range allYMs {
		si := siMonth[ym]
		if si == nil {
			si = &cpfrSellInAcc{}
		}
		so := soMonth[ym]
		if so == nil {
			so = &cpfrSellOutAcc{}
		}
		hasSI := si.rows > 0
		hasSO := so.has()
		matched := hasSI && hasSO
		partial := si.weekly || monthIsPartial(ym.year, ym.month, now)
		it := domain.ReconciliationMonthItem{
			Year: ym.year, MonthNum: ym.month, MonthEN: cpfrMonthNamesEN[ym.month-1], MonthAR: cpfrMonthAR(ym.month),
			HasActualSellOut: hasSO, ActiveSKUsCount: len(si.skus),
			SellInCases: round2(si.netCases), SellInUnits: int(math.Round(si.units)), SellInValueEGP: round2(si.netEGP),
			SellInGrossInclVATEGP: round2(si.grossInclVAT), SellInVATAmountEGP: round2(si.vat),
			SellInGrossEGP: round2(si.gross), SellInReturnsEGP: round2(si.returns),
			WeightTons: round2(si.tons), ExpectedCases: round2(si.expCases), ExpectedValueEGP: round2(si.expEGP),
			Partial: partial, Estimated: si.derived || so.seed || so.upcGuessed || (regionF != "" && hasSO),
		}
		if partial {
			it.PeriodStatus = "جزئي"
		} else {
			it.PeriodStatus = "شهر كامل"
		}
		if hasSO {
			it.SellOutUnits = int(math.Round(so.units))
			it.SellOutEstCases = round2(so.cases)
			it.SellOutValueEGP = round2(so.revenue)
			it.SellOutValueWithCostEGP = round2(so.revWithCost)
			it.SellOutMissingCostValueEGP = round2(so.missingRev)
			it.SellOutMissingCostUnits = int(math.Round(so.missingUnits))
			if !hide {
				it.SellOutFactoryCostExclVATEGP = round2(so.costExcl)
				it.SellOutFactoryCostInclVATEGP = round2(so.costIncl)
				if so.revWithCost > 0 {
					it.ChainGrossMarginEGP = round2(so.revWithCost - so.costExcl)
					it.ChainGrossMarginPct = round2((so.revWithCost - so.costExcl) / so.revWithCost * 100)
				}
			}
		}
		if hasRun {
			it.OpeningStockCases = round2(runCases)
			if cumNetCases > 0 {
				it.OpeningStockValueEGP = round2(runCases * cumNetEGP / cumNetCases)
			}
		}
		if matched {
			if si.netCases > 0 && so.cases > 0 {
				it.SellThroughRatePct = round2(so.cases / si.netCases * 100)
				it.SellThroughDefined = true
			}
			it.MonthlyNetCases = round2(si.netCases - so.cases)
			if !hide {
				it.MonthlyNetValueEGP = round2(si.netEGP - so.costExcl)
				it.InventoryGapEGP = it.MonthlyNetValueEGP
			}
			runCases += si.netCases - so.cases
			cumNetEGP += si.netEGP
			cumNetCases += si.netCases
			hasRun = true
			it.ClosingKnown = true
			it.ClosingStockCases = round2(runCases)
			if cumNetCases > 0 {
				it.ClosingStockValueEGP = round2(runCases * cumNetEGP / cumNetCases)
			}
		}
		switch {
		case hasSI && !hasSO:
			it.StockHealthStatus, it.StockHealthLabelAr = "awaiting_sell_out", "بانتظار مبيعات الكاشير"
		case !hasSI && hasSO:
			it.StockHealthStatus, it.StockHealthLabelAr = "awaiting_sell_in", "بانتظار شيت التوريد"
		case !it.SellThroughDefined:
			it.StockHealthStatus, it.StockHealthLabelAr = "awaiting_sell_out", "بانتظار مبيعات الكاشير"
		case it.SellThroughRatePct >= 100:
			it.StockHealthStatus, it.StockHealthLabelAr = "drawdown", "سحب من الرصيد"
		case it.SellThroughRatePct >= cpfrSellThroughThresholdPct:
			it.StockHealthStatus, it.StockHealthLabelAr = "balanced", "تصريف متوازن"
		default:
			it.StockHealthStatus, it.StockHealthLabelAr = "accumulation", "تراكم مخزون"
		}
		calcs = append(calcs, monthCalc{item: it, matched: matched, si: si, so: so})
	}
	// Same-month last-year Sell-Out (YoY), from the unallocated monthly totals.
	for i := range calcs {
		it := &calcs[i].item
		prev := soMonth[cpfrYM{it.Year - 1, it.MonthNum}]
		if prev.has() {
			it.PrevYearSellOutUnits = int(math.Round(prev.units))
			it.PrevYearSellOutValueEGP = round2(prev.revenue)
			if it.HasActualSellOut && prev.revenue > 0 {
				it.YoYSellOutGrowthPct = round2((it.SellOutValueEGP - prev.revenue) / prev.revenue * 100)
				it.YoYDefined = true
			}
		}
	}

	allMonthsInList := filter.Year <= 0 && !filter.LatestYear
	monthly := make([]domain.ReconciliationMonthItem, 0, len(calcs))
	for _, mc := range calcs {
		ym := cpfrYM{mc.item.Year, mc.item.MonthNum}
		if allMonthsInList || (ym.year == year && ym.month <= endMonth) {
			monthly = append(monthly, mc.item)
		}
	}

	// Period summary and the legacy matched / YTD fields.
	var sum domain.CPFRPeriodSummary
	var periodSI cpfrSellInAcc
	var matchedSI cpfrSellInAcc
	var matchedSO cpfrSellOutAcc
	var periodSOAny bool
	var periodSO cpfrSellOutAcc
	var yoyCur, yoyPrev, yoyCurUnits, yoyPrevUnits float64
	var matchedFirst, matchedLast, pendingFirst, pendingLast int
	var pendingMonths []int
	var pendingCases, pendingEGP float64
	var closing *monthCalc
	periodSKUs := map[string]bool{}
	for i := range calcs {
		mc := &calcs[i]
		ym := cpfrYM{mc.item.Year, mc.item.MonthNum}
		if ym.year == year && ym.month <= endMonth && mc.matched {
			if month == 0 || ym.month == month {
				closing = mc
			}
		}
		if !inPeriod(ym) {
			continue
		}
		mergeSellInAcc(&periodSI, mc.si)
		for k := range mc.si.skus {
			periodSKUs[k] = true
		}
		if mc.so.has() {
			periodSOAny = true
			periodSO.addScaled(mc.so, 1)
		}
		if mc.item.Estimated {
			sum.Estimated = true
		}
		if mc.matched {
			mergeSellInAcc(&matchedSI, mc.si)
			matchedSO.addScaled(mc.so, 1)
			sum.MatchedMonths++
			if matchedFirst == 0 {
				matchedFirst = ym.month
			}
			matchedLast = ym.month
			if mc.item.PrevYearSellOutValueEGP > 0 {
				yoyCur += mc.item.SellOutValueEGP
				yoyPrev += mc.item.PrevYearSellOutValueEGP
				yoyCurUnits += float64(mc.item.SellOutUnits)
				yoyPrevUnits += float64(mc.item.PrevYearSellOutUnits)
			}
		} else if mc.si.rows > 0 {
			sum.PendingMonths++
			pendingMonths = append(pendingMonths, ym.month)
			pendingCases += mc.si.netCases
			pendingEGP += mc.si.netEGP
			if pendingFirst == 0 {
				pendingFirst = ym.month
			}
			pendingLast = ym.month
		}
	}
	sum.SellInNetEGP = round2(periodSI.netEGP)
	sum.SellInGrossEGP = round2(periodSI.gross)
	sum.SellInReturnsEGP = round2(periodSI.returns)
	sum.SellInCases = round2(periodSI.netCases)
	sum.MTNetEGP = round2(periodSI.mt)
	sum.CCNetEGP = round2(periodSI.cc)
	sum.ActiveSKUs = len(periodSKUs)
	sum.PendingSellInEGP = round2(pendingEGP)
	sum.ReturnRatePct = returnPct(periodSI.returns, periodSI.gross)
	if periodSOAny {
		sum.SellOutEGP = f64Ptr(periodSO.revenue)
		sum.SellOutCases = f64Ptr(periodSO.cases)
	}
	if matchedSI.netCases > 0 && matchedSO.cases > 0 {
		sum.SellThroughPct = pctPtr(matchedSO.cases, matchedSI.netCases)
	}
	if closing != nil {
		sum.ClosingStockCases = f64Ptr(closing.item.ClosingStockCases)
		sum.ClosingStockEGP = f64Ptr(closing.item.ClosingStockValueEGP)
		sum.ClosingMonth = closing.item.MonthNum
	}
	if !hide && matchedSO.revWithCost > 0 {
		sum.ChainMarginEGP = f64Ptr(matchedSO.revWithCost - matchedSO.costExcl)
		sum.ChainMarginPct = pctPtr(matchedSO.revWithCost-matchedSO.costExcl, matchedSO.revWithCost)
	}
	if yoyPrev > 0 {
		sum.YoYSellOutPct = f64Ptr((yoyCur - yoyPrev) / yoyPrev * 100)
	}
	if sum.Estimated {
		if periodSI.derived {
			notes.add(cpfrNoteDerived)
		}
		if periodSO.seed {
			notes.add(cpfrNoteSeed)
		}
		if periodSO.upcGuessed {
			notes.add(cpfrNoteUPC)
		}
		if regionF != "" && periodSOAny {
			notes.add(cpfrNoteRegion)
		}
	}

	// Forecast month: the selected month, else the latest month of the year with Sell-In.
	fc := domain.CPFRForecast{Year: year, Basis: "none", BasisLabel: "مفيش توريد في الفترة"}
	fm := month
	if fm == 0 {
		for _, mc := range calcs {
			if mc.item.Year == year && mc.si.rows > 0 {
				fm = mc.item.MonthNum
			}
		}
	}
	if fm > 0 {
		fc.Month = fm
		fc.PeriodLabel = fmt.Sprintf("%s %d", cpfrMonthAR(fm), year)
		if si := siMonth[cpfrYM{year, fm}]; si != nil && si.rows > 0 {
			fc.ActualEGP = round2(si.netEGP)
			fc.ActualCases = round2(si.netCases)
			fc.Partial = si.weekly || monthIsPartial(year, fm, now)
			if si.weekly {
				fc.PeriodLabel += " (W1+W2)"
			}
			dim := float64(daysInMonth(year, fm))
			switch {
			case si.expEGP > 0:
				fc.Basis, fc.BasisLabel = "exp", "القيمة المتوقعة من شيت التوريد (EXP)"
				fc.ProjectedEGP = round2(si.expEGP)
				fc.ProjectedCases = round2(si.expCases)
				if fc.ProjectedCases <= 0 && si.netEGP > 0 {
					fc.ProjectedCases = round2(si.netCases * si.expEGP / si.netEGP)
				}
			case si.weekly:
				fc.Basis, fc.BasisLabel = "run_rate", "معدل أول أسبوعين (W1+W2) على أيام الشهر"
				fc.ProjectedEGP = round2(si.netEGP * dim / cpfrW1W2Days)
				fc.ProjectedCases = round2(si.netCases * dim / cpfrW1W2Days)
			case fc.Partial:
				elapsed := float64(now.In(cairoLocation).Day())
				if elapsed < 1 {
					elapsed = 1
				}
				fc.Basis, fc.BasisLabel = "run_rate", "معدل الأيام اللي فاتت من الشهر"
				fc.ProjectedEGP = round2(si.netEGP * dim / elapsed)
				fc.ProjectedCases = round2(si.netCases * dim / elapsed)
			default:
				fc.Basis, fc.BasisLabel = "actual", "الشهر مكتمل: الفعلي هو النهائي"
				fc.ProjectedEGP = fc.ActualEGP
				fc.ProjectedCases = fc.ActualCases
			}
		}
	}

	// Brands, regions, reps, promotions and returns over the period (region-filtered Sell-In).
	type brandAgg struct {
		sector, brand        string
		skus                 map[string]bool
		act, actC, exp, expC float64
		tons                 float64
	}
	type regionAgg struct {
		code                 string
		gov                  string
		records              int
		act, actC, exp, expC float64
		tons                 float64
	}
	type repAgg struct {
		rep, officer, mgr, region, gov string
		branches, skus                 map[string]bool
		records                        int
		act, actC, exp, expC, tons     float64
		promo, gross, ret, retC        float64
		mt, cc                         float64
	}
	type retAgg struct {
		name, brand, sector, region, gov, rep, product string
		gross, ret, retC                               float64
	}
	brands := map[string]*brandAgg{}
	regions := map[string]*regionAgg{}
	reps := map[string]*repAgg{}
	rets := map[string]*retAgg{}
	var promo domain.PromoAndReturnSummary
	var promoGross float64
	periodRecords := 0
	activeReps := map[string]bool{}
	salesMgr, kaOfficer := "", ""
	for _, i := range base {
		r := &snap.sellIn[i]
		if !inPeriod(r.ym) || !cpfrRegionMatches(r.region, regionF) {
			continue
		}
		cls := classes[i]
		s := classSign(cls)
		v, q := math.Abs(r.rec.NetValueEGP), math.Abs(r.rec.NetQtyCases)
		periodRecords++
		if salesMgr == "" && r.rec.SalesManager != "" {
			salesMgr = r.rec.SalesManager
		}
		if kaOfficer == "" && r.rec.KAOfficer != "" {
			kaOfficer = r.rec.KAOfficer
		}

		bk := r.sector + "|" + r.brand
		ba := brands[bk]
		if ba == nil {
			ba = &brandAgg{sector: r.sector, brand: r.brand, skus: map[string]bool{}}
			brands[bk] = ba
		}
		ba.skus[r.product] = true
		ba.act += s * v
		ba.actC += s * q
		ba.exp += r.rec.ExpectedValueEGP
		ba.expC += r.rec.ExpectedQtyCases
		ba.tons += r.rec.WeightTons

		ra := regions[r.region]
		if ra == nil {
			ra = &regionAgg{code: r.region, gov: r.rec.Governorate}
			regions[r.region] = ra
		}
		ra.records++
		ra.act += s * v
		ra.actC += s * q
		ra.exp += r.rec.ExpectedValueEGP
		ra.expC += r.rec.ExpectedQtyCases
		ra.tons += r.rec.WeightTons

		repName := strings.TrimSpace(r.rec.SalesRep)
		if repName == "" {
			repName = "غير محدد"
		} else {
			activeReps[repName] = true
		}
		rk := repName + "|" + r.region
		rp := reps[rk]
		if rp == nil {
			rp = &repAgg{rep: repName, officer: r.rec.KAOfficer, mgr: r.rec.SalesManager, region: r.region, gov: r.rec.Governorate,
				branches: map[string]bool{}, skus: map[string]bool{}}
			reps[rk] = rp
		}
		rp.records++
		if b := branchKeyOf(r.rec); b != "" {
			rp.branches[b] = true
		}
		rp.skus[r.product] = true
		rp.act += s * v
		rp.actC += s * q
		rp.exp += r.rec.ExpectedValueEGP
		rp.expC += r.rec.ExpectedQtyCases
		rp.tons += r.rec.WeightTons
		if r.sector == "CC" {
			rp.cc += s * v
		} else {
			rp.mt += s * v
		}

		isPromo := strings.Contains(r.rec.PromotionType, "عرض")
		switch cls {
		case classSale:
			rp.gross += v
			promoGross += v
			if isPromo {
				rp.promo += v
				promo.PromoRecordsCount++
				promo.PromoCases += q
				promo.PromoValueEGP += v
				promo.PromoTons += r.rec.WeightTons
			} else {
				promo.RegularRecordsCount++
				promo.RegularCases += q
				promo.RegularValueEGP += v
				promo.RegularTons += r.rec.WeightTons
			}
		case classReturn:
			rp.ret += v
			rp.retC += q
			promo.ReturnRecordsCount++
			promo.TotalReturnCases += q
			promo.TotalReturnValueEGP += v
		}

		// Two passes are not needed: gross and returns accumulate on the same key in any order.
		if cls == classSale || cls == classReturn {
			k := r.product + "|" + r.region
			ri := rets[k]
			if ri == nil {
				ri = &retAgg{name: r.rec.ItemName, brand: r.brand, sector: r.sector, region: r.region, gov: r.rec.Governorate, rep: strings.TrimSpace(r.rec.SalesRep), product: r.product}
				rets[k] = ri
			}
			if cls == classSale {
				ri.gross += v
			} else {
				ri.ret += v
				ri.retC += q
			}
		}
	}
	totalAct := periodSI.netEGP

	brandList := make([]domain.BrandForecastItem, 0, len(brands))
	for _, b := range brands {
		it := domain.BrandForecastItem{
			Sector: b.sector, SectorNameAr: CPFRSectorLabel(b.sector), Brand: b.brand, ActiveSKUsCount: len(b.skus),
			ActualCases: round2(b.actC), ActualValueEGP: round2(b.act), ExpectedCases: round2(b.expC), ExpectedValueEGP: round2(b.exp),
			WeightTons: round2(b.tons), AchievementRatePct: pctPtr(b.act, b.exp),
		}
		if b.exp > 0 {
			it.ForecastUpliftEGP = round2(b.exp - b.act)
		}
		if totalAct > 0 {
			it.ShareOfTotalPct = round2(b.act / totalAct * 100)
		}
		brandList = append(brandList, it)
	}
	sort.Slice(brandList, func(i, j int) bool {
		if brandList[i].ActualValueEGP != brandList[j].ActualValueEGP {
			return brandList[i].ActualValueEGP > brandList[j].ActualValueEGP
		}
		return brandList[i].Brand < brandList[j].Brand
	})

	regionList := make([]domain.RegionPerformanceItem, 0, len(regions))
	for _, ra := range regions {
		label := CPFRRegionLabel(ra.code)
		it := domain.RegionPerformanceItem{
			RegionCode: ra.code, Governorate: label, RegionLabel: label, RecordsCount: ra.records,
			ActualCases: round2(ra.actC), ActualValueEGP: round2(ra.act), ExpectedCases: round2(ra.expC), ExpectedValueEGP: round2(ra.exp),
			WeightTons: round2(ra.tons), AchievementPct: pctPtr(ra.act, ra.exp),
		}
		if totalAct > 0 {
			it.SharePct = round2(ra.act / totalAct * 100)
		}
		regionList = append(regionList, it)
	}
	sort.Slice(regionList, func(i, j int) bool {
		if regionList[i].ActualValueEGP != regionList[j].ActualValueEGP {
			return regionList[i].ActualValueEGP > regionList[j].ActualValueEGP
		}
		return regionList[i].RegionCode < regionList[j].RegionCode
	})

	repList := make([]domain.SalesRepScorecard, 0, len(reps))
	if !hide {
		for _, rp := range reps {
			label := CPFRRegionLabel(rp.region)
			it := domain.SalesRepScorecard{
				SalesRep: rp.rep, KAOfficer: rp.officer, SalesManager: rp.mgr, RegionCode: rp.region, Governorate: label, RegionLabel: label,
				ServedBranchesCount: len(rp.branches), ActiveSKUsCount: len(rp.skus), RecordsCount: rp.records,
				ActualCases: round2(rp.actC), ActualValueEGP: round2(rp.act), ExpectedCases: round2(rp.expC), ExpectedValueEGP: round2(rp.exp),
				AchievementPct: pctPtr(rp.act, rp.exp), WeightTons: round2(rp.tons),
				PromoValueEGP: round2(rp.promo), ReturnCases: round2(rp.retC), ReturnValueEGP: round2(rp.ret),
				ReturnRatePct: returnPct(rp.ret, rp.gross), GrossValueEGP: round2(rp.gross),
				MTValueEGP: round2(rp.mt), CCValueEGP: round2(rp.cc),
			}
			if rp.gross > 0 {
				it.PromoSharePct = round2(rp.promo / rp.gross * 100)
			}
			repList = append(repList, it)
		}
		sort.Slice(repList, func(i, j int) bool {
			if repList[i].ActualValueEGP != repList[j].ActualValueEGP {
				return repList[i].ActualValueEGP > repList[j].ActualValueEGP
			}
			return repList[i].SalesRep+repList[i].RegionCode < repList[j].SalesRep+repList[j].RegionCode
		})
	}

	retList := make([]domain.ReturnItemSummary, 0)
	for _, ri := range rets {
		if ri.ret <= 0 {
			continue
		}
		rep := ri.rep
		if hide {
			rep = ""
		}
		retList = append(retList, domain.ReturnItemSummary{
			ItemName: ri.name, Brand: ri.brand, Sector: ri.sector, RegionCode: ri.region, Governorate: CPFRRegionLabel(ri.region),
			RegionLabel: CPFRRegionLabel(ri.region), SalesRep: rep, ReturnCases: round2(ri.retC), ReturnValueEGP: round2(ri.ret),
			ReturnRatePct: returnPct(ri.ret, ri.gross), GrossValueEGP: round2(ri.gross), ProductKey: ri.product,
		})
	}
	sort.Slice(retList, func(i, j int) bool {
		if retList[i].ReturnValueEGP != retList[j].ReturnValueEGP {
			return retList[i].ReturnValueEGP > retList[j].ReturnValueEGP
		}
		return retList[i].ProductKey+retList[i].RegionCode < retList[j].ProductKey+retList[j].RegionCode
	})
	if len(retList) > 25 {
		retList = retList[:25]
	}
	promo.TopReturnItems = retList
	promo.GrossSalesValueEGP = round2(promoGross)
	promo.OverallReturnPct = returnPct(promo.TotalReturnValueEGP, promoGross)
	if promoGross > 0 {
		promo.PromoValueSharePct = round2(promo.PromoValueEGP / promoGross * 100)
	}
	if vol := promo.PromoCases + promo.RegularCases; vol > 0 {
		promo.PromoVolumeSharePct = round2(promo.PromoCases / vol * 100)
	}
	if promo.PromoCases > 0 {
		promo.AvgPromoCaseTons = round2(promo.PromoTons / promo.PromoCases)
	}
	promo.PromoCases = round2(promo.PromoCases)
	promo.PromoValueEGP = round2(promo.PromoValueEGP)
	promo.PromoTons = round2(promo.PromoTons)
	promo.RegularCases = round2(promo.RegularCases)
	promo.RegularValueEGP = round2(promo.RegularValueEGP)
	promo.RegularTons = round2(promo.RegularTons)
	promo.TotalReturnCases = round2(promo.TotalReturnCases)
	promo.TotalReturnValueEGP = round2(promo.TotalReturnValueEGP)

	// SKU × region replenishment.
	po := buildCPFRPOItems(snap, base, classes, soFam, soMonthAll, year, windowEnd, regionF, lead, safety, hide, poProf, poHasProf, &notes)

	counts := domain.CPFRStockCounts{OverstockDOIDays: cpfrOverstockDOI(lead, safety)}
	urgentSKUs, distinctSKUs := map[string]bool{}, map[string]bool{}
	var totStockC, totStockV, totPOV, totPOT float64
	var totPOC int
	items := make([]domain.SKUBranchInventoryItem, 0, len(po))
	for _, it := range po {
		counts.Rows++
		distinctSKUs[it.ProductKey] = true
		switch it.StockStatus {
		case "urgent_replenishment":
			counts.Urgent++
			urgentSKUs[it.ProductKey] = true
		case "optimal":
			counts.Optimal++
		case "overstock":
			counts.Overstock++
		case "no_sales":
			counts.NoSales++
		}
		totStockC += it.EstimatedStockCases
		totStockV += it.EstimatedStockValueEGP
		totPOC += it.SuggestedPOCases
		totPOV += it.SuggestedPOValueEGP
		totPOT += it.SuggestedPOTons
		if statusF == "" || it.StockStatus == statusF {
			items = append(items, it)
		}
	}
	counts.UrgentSKUs = len(urgentSKUs)
	counts.DistinctSKUs = len(distinctSKUs)
	poTotal := len(items)
	limit := filter.POLimit
	if limit == 0 {
		limit = cpfrDefaultPOLimit
	}
	if limit > 0 && len(items) > limit {
		items = items[:limit]
	}

	// Filter options.
	chainOpts := make([]domain.CPFROption, 0, len(optChains))
	for ch := range optChains {
		chainOpts = append(chainOpts, domain.CPFROption{Value: ch, Label: cpfrChainLabel(ch)})
	}
	sort.Slice(chainOpts, func(i, j int) bool {
		if chainOpts[i].Label != chainOpts[j].Label {
			return chainOpts[i].Label < chainOpts[j].Label
		}
		return chainOpts[i].Value < chainOpts[j].Value
	})
	regionSet := map[string]bool{}
	for i := range snap.sellIn {
		r := &snap.sellIn[i]
		if r.region == "" || !chainOK(r.chain) || r.ym.year != year || !cpfrRegionMatches(r.region, scopeRegion) {
			continue
		}
		regionSet[r.region] = true
	}
	regionOpts := make([]domain.CPFROption, 0, len(regionSet))
	for code := range regionSet {
		regionOpts = append(regionOpts, domain.CPFROption{Value: code, Label: CPFRRegionLabel(code)})
	}
	sort.Slice(regionOpts, func(i, j int) bool { return regionOpts[i].Value < regionOpts[j].Value })
	sectorOpts := make([]domain.CPFROption, 0, len(optSectors))
	for code := range optSectors {
		sectorOpts = append(sectorOpts, domain.CPFROption{Value: code, Label: CPFRSectorLabel(code)})
	}
	sort.Slice(sectorOpts, func(i, j int) bool { return sectorOpts[i].Value > sectorOpts[j].Value })

	var missing []domain.MissingCostItem
	if !hide {
		acc := map[string]*domain.MissingCostItem{}
		for _, i := range soBase {
			r := &snap.sellOut[i]
			if r.hasCost || !inPeriod(r.ym) {
				continue
			}
			accumulateMissingCostItem(acc, r.itemCode, r.barcode, r.sku, r.chain, r.missingReason, r.pm, r.pmOk, r.units, r.revenue)
		}
		missing = finalizeMissingCostItems(acc)
	} else {
		missing = []domain.MissingCostItem{}
	}

	periodLabel := ""
	if year > 0 {
		if month > 0 {
			periodLabel = fmt.Sprintf("%s %d", cpfrMonthAR(month), year)
		} else {
			periodLabel = fmt.Sprintf("سنة %d", year)
		}
	}
	matchedLabel := ""
	if sum.MatchedMonths > 0 {
		matchedLabel = cpfrRangeLabel(matchedFirst, matchedLast, year)
	}
	pendingLabel := ""
	if sum.PendingMonths > 0 {
		pendingLabel = cpfrRangeLabel(pendingFirst, pendingLast, year)
	}
	if pendingMonths == nil {
		pendingMonths = []int{}
	}

	filename := snap.filename
	if filename == "" {
		filename = "—"
	}
	if hide {
		salesMgr, kaOfficer = "", ""
	}

	p := &domain.CPFRDashboardPayload{
		TenantID: snap.tenant, RetailerChain: chainF, SourceFilename: filename,
		TotalRecords: periodRecords, ActiveSKUsCount: sum.ActiveSKUs, ActiveRepsCount: len(activeReps),
		SalesManagerName: salesMgr, KAOfficerName: kaOfficer,

		Jan2026SellInEGP: round2(matchedSI.netEGP), Jan2026SellOutEGP: round2(matchedSO.revenue),
		Jan2026GapEGP:    round2(matchedSI.netEGP - matchedSO.revenue),
		YTD2026SellInEGP: sum.SellInNetEGP, YTD2026SellInCases: sum.SellInCases, YTD2026WeightTons: round2(periodSI.tons),
		YTD2026ExpectedEGP: round2(periodSI.expEGP), YTD2026GrossInclVATEGP: round2(periodSI.grossInclVAT),
		YTD2026VATAmountEGP: round2(periodSI.vat), YTD2026TotalUnits: int(math.Round(periodSI.units)),
		OctW1W2ActualEGP: fc.ActualEGP, OctW1W2ActualCases: fc.ActualCases,
		OctProjectedMonthEndEGP: fc.ProjectedEGP, OctProjectedCases: fc.ProjectedCases,
		MTRevenueEGP: sum.MTNetEGP, CCRevenueEGP: sum.CCNetEGP,

		TotalEstimatedStockCases: round2(totStockC), TotalEstimatedStockEGP: round2(totStockV),
		TotalSuggestedPOCases: totPOC, TotalSuggestedPOEGP: round2(totPOV), TotalSuggestedPOTons: round2(totPOT),
		UrgentReplenishmentCount: counts.Urgent, OverstockAlertCount: counts.Overstock,
		LeadTimeDays: lead, SafetyStockDays: safety,

		MatchedMonthsCount: sum.MatchedMonths, MatchedPeriodLabel: matchedLabel,
		MatchedSellInCases: round2(matchedSI.netCases), MatchedSellInValueExclVATEGP: round2(matchedSI.netEGP),
		MatchedSellInGrossInclVATEGP: round2(matchedSI.grossInclVAT),
		MatchedSellOutUnits:          int(math.Round(matchedSO.units)), MatchedSellOutCases: round2(matchedSO.cases),
		MatchedSellOutPOSValueEGP:      round2(matchedSO.revenue),
		MatchedSellOutValueWithCostEGP: round2(matchedSO.revWithCost), MatchedMissingCostSellOutEGP: round2(matchedSO.missingRev),
		MatchedMissingCostSellOutUnits: int(math.Round(matchedSO.missingUnits)),
		MissingCostItems:               missing,
		PendingSellOutMonthsCount:      sum.PendingMonths, PendingSellOutPeriodLabel: pendingLabel,
		PendingSellOutCases: round2(pendingCases), PendingSellOutValueEGP: round2(pendingEGP),

		MonthlyReconciliation: monthly, InventoryAndPOItems: items, BrandForecasts: brandList,
		RegionPerformances: regionList, SalesRepScorecards: repList, PromoAndReturns: promo,

		DataReady: len(snap.sellIn) > 0 || len(snap.sellOut) > 0,
		Year:      year, Month: month, PeriodLabel: periodLabel,
		AvailableYears: years, AvailableMonths: months,
		ChainOptions: chainOpts, RegionOptions: regionOpts, SectorOptions: sectorOpts,
		Applied: domain.CPFRAppliedFilters{
			Chain: chainF, Sector: sectorF, Region: strings.ToUpper(regionF), StockStatus: statusF,
			Year: year, Month: month, LeadTimeDays: lead, SafetyStockDays: safety,
		},
		Scope: domain.CPFRScope{
			ChainLocked: cpfrCleanChain(filter.ScopeChain) != "", Chain: cpfrCleanChain(filter.ScopeChain),
			RegionLocked: scopeRegion != "", Region: scopeRegion, ShowFinancials: !hide,
		},
		Summary: sum, Forecast: fc, StockCounts: counts, POTotalItems: poTotal,
		SellThroughThresholdPct: cpfrSellThroughThresholdPct,
		RejectedSellOutRows:     snap.rejectedSellOut,
		PendingSellOutMonths:    pendingMonths,
	}
	if sum.SellThroughPct != nil {
		p.Jan2026SellThroughPct = *sum.SellThroughPct
		p.MatchedSellThroughPct = *sum.SellThroughPct
	}
	if totalAct != 0 {
		p.MTSharePct = round2(sum.MTNetEGP / totalAct * 100)
		p.CCSharePct = round2(sum.CCNetEGP / totalAct * 100)
	}
	if closing != nil {
		p.MatchedRemainingCases = closing.item.ClosingStockCases
		p.MatchedRemainingFactoryValueEGP = closing.item.ClosingStockValueEGP
	}
	if !hide {
		p.MatchedSellOutFactoryCostEGP = round2(matchedSO.costIncl)
		p.MatchedSellOutFactoryCostExclVATEGP = round2(matchedSO.costExcl)
		if sum.ChainMarginEGP != nil {
			p.MatchedChainGrossMarginEGP = *sum.ChainMarginEGP
		}
		if sum.ChainMarginPct != nil {
			p.MatchedChainGrossMarginPct = *sum.ChainMarginPct
		}
	}
	if yoyPrev > 0 {
		p.MatchedYoYAvailable = true
		p.MatchedYoYValueGrowthPct = round2((yoyCur - yoyPrev) / yoyPrev * 100)
		if yoyPrevUnits > 0 {
			p.MatchedYoYUnitsGrowthPct = round2((yoyCurUnits - yoyPrevUnits) / yoyPrevUnits * 100)
		}
	}
	p.EstimateNotes = notes.notes
	if p.EstimateNotes == nil {
		p.EstimateNotes = []string{}
	}
	p.IsEstimated = len(p.EstimateNotes) > 0
	if p.AvailableYears == nil {
		p.AvailableYears = []int{}
	}
	return p
}

// cpfrScopeChainOK: chain options honour the role scope but not the user's own chain pick.
func cpfrScopeChainOK(f CPFRFilter, chain string) bool {
	s := cpfrCleanChain(f.ScopeChain)
	return s == "" || domain.CanonicalChainKey(chain) == domain.CanonicalChainKey(s)
}

func mergeSellInAcc(a, b *cpfrSellInAcc) {
	if b == nil {
		return
	}
	a.netEGP += b.netEGP
	a.netCases += b.netCases
	a.gross += b.gross
	a.returns += b.returns
	a.returnCases += b.returnCases
	a.units += b.units
	a.grossInclVAT += b.grossInclVAT
	a.vat += b.vat
	a.tons += b.tons
	a.expCases += b.expCases
	a.expEGP += b.expEGP
	a.rows += b.rows
	a.weekly = a.weekly || b.weekly
	a.derived = a.derived || b.derived
	a.mt += b.mt
	a.cc += b.cc
}

func cpfrRangeLabel(first, last, year int) string {
	if first == last {
		return fmt.Sprintf("%s %d", cpfrMonthAR(first), year)
	}
	return fmt.Sprintf("%s – %s %d", cpfrMonthAR(first), cpfrMonthAR(last), year)
}

func cpfrOverstockDOI(lead, safety int) int {
	if lead+safety > cpfrOverstockMinDOI {
		return lead + safety
	}
	return cpfrOverstockMinDOI
}
