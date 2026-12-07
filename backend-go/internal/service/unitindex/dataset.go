package unitindex

import (
	"math"
	"regexp"
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Spec constants (docs/design-system/phase3-pages.md «المقارنة»).
const (
	BandMin           = 0.5  // competitor pack ≥ 0.5× the Adeco pack
	BandMax           = 2.0  // competitor pack ≤ 2× the Adeco pack
	EqualBand         = 1.5  // index within 100 ± 1.5 reads «مساوي»
	LowCoverageN      = 3    // fewer peers than this is low coverage / branch fallback
	OutlierFactor     = 6.0  // isolated peers outside [wmedian/6, wmedian×6] leave the reference
	tierFactor        = 2.0  // a peer with a neighbour within ×/÷2 belongs to a price tier, not an outlier
	MismatchTolerance = 0.05 // price×qty vs revenue gap that drops a row
	priceCheckLow     = 0.55
	priceCheckHigh    = 1.6
)

// Row is one Sell-Out fact as the engine needs it.
type Row struct {
	Barcode     string
	Name        string
	RawName     string
	Category    string
	Chain       string
	ChainLabel  string
	StoreID     string
	StoreName   string
	Date        string
	ItemType    string
	IngestedAt  string
	IsOwn       bool
	Unallocated bool
	// CompetitorBranch marks a competitor row stored per branch (domain.CompetitorScopeBranch).
	CompetitorBranch bool
	Units            float64
	Revenue          float64
	UnitPrice        float64
}

// ExclusionStats counts the rows Prepare dropped, by reason.
type ExclusionStats struct {
	Rows          int `json:"rows"`
	Kept          int `json:"kept"`
	Duplicates    int `json:"duplicates"`
	Unallocated   int `json:"unallocated"`
	NonPositive   int `json:"non_positive"`
	PriceMismatch int `json:"price_mismatch"`
	BadDate       int `json:"bad_date"`
}

// Item is one barcode with its resolved pack size.
type Item struct {
	Barcode  string
	Name     string
	RawName  string
	Category string
	Brand    string
	IsOwn    bool
	IsOffer  bool
	Form     Form
	Parsed   PackSize
	Pack     PackSize
	lastDate string
}

type cell struct {
	barcode string
	store   string
	chain   string
	month   string
	units   float64
	revenue float64
}

// StoreInfo is a branch seen in the data.
type StoreInfo struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	Chain string `json:"chain"`
}

// Dataset is the prepared, deduplicated and aggregated fact set for one tenant.
type Dataset struct {
	cells       []cell
	byMonth     map[string][2]int
	Items       map[string]*Item
	Stores      map[string]*StoreInfo
	ChainLabels map[string]string
	Exclusions  ExclusionStats
	// scope is the per chain x month competitor-scope index, built once in Prepare from the raw
	// rows (the unallocated gap rows included).
	scope domain.CompetitorScopeIndex
}

// CompetitorBranchLevel reports whether the chain-month holds branch-level competitor rows only.
func (ds *Dataset) CompetitorBranchLevel(chain, month string) bool {
	return ds.scope.BranchLevel(chain, month)
}

// CompetitorBranchLevelPeriod is true when every month of the period that holds competitor rows is
// branch-level (and at least one does).
func (ds *Dataset) CompetitorBranchLevelPeriod(chain string, months []string) bool {
	return ds.scope.BranchLevelPeriod(chain, months)
}

// Prepare drops unallocated / non-positive / price-mismatch rows, keeps the
// latest of duplicate (barcode, branch, date) rows, aggregates per
// barcode × branch × month and parses every barcode's pack size.
func Prepare(rows []Row) *Dataset {
	ds := &Dataset{Items: map[string]*Item{}, Stores: map[string]*StoreInfo{}, ChainLabels: map[string]string{}}
	ds.Exclusions.Rows = len(rows)

	type key struct{ barcode, store, date string }
	latest := make(map[key]int, len(rows))
	for i, r := range rows {
		if !r.IsOwn && len(r.Date) >= 7 {
			ds.scope.Note(r.Chain, r.Date[:7], r.CompetitorBranch)
		}
		k := key{strings.TrimSpace(r.Barcode), strings.TrimSpace(r.StoreID), r.Date}
		if j, ok := latest[k]; ok {
			ds.Exclusions.Duplicates++
			if rows[j].IngestedAt > r.IngestedAt {
				continue
			}
		}
		latest[k] = i
	}
	keep := make([]int, 0, len(latest))
	for _, i := range latest {
		keep = append(keep, i)
	}
	sort.Ints(keep)

	agg := map[[3]string]*cell{}
	for _, i := range keep {
		r := rows[i]
		barcode := strings.TrimSpace(r.Barcode)
		if barcode == "" || len(r.Date) < 7 || r.Date[4] != '-' {
			ds.Exclusions.BadDate++
			continue
		}
		if r.Unallocated {
			ds.Exclusions.Unallocated++
			continue
		}
		rev := r.Revenue
		if r.Units <= 0 || (rev <= 0 && r.UnitPrice <= 0) || rev < 0 {
			ds.Exclusions.NonPositive++
			continue
		}
		if rev <= 0 {
			rev = r.UnitPrice * r.Units
		} else if r.UnitPrice > 0 && math.Abs(r.UnitPrice*r.Units-rev)/rev > MismatchTolerance {
			ds.Exclusions.PriceMismatch++
			continue
		}
		ds.Exclusions.Kept++
		month := r.Date[:7]
		store := strings.TrimSpace(r.StoreID)
		k := [3]string{barcode, store, month}
		c := agg[k]
		if c == nil {
			c = &cell{barcode: barcode, store: store, chain: r.Chain, month: month}
			agg[k] = c
		}
		c.units += r.Units
		c.revenue += rev

		if _, ok := ds.ChainLabels[r.Chain]; !ok && r.Chain != "" {
			ds.ChainLabels[r.Chain] = firstNonEmpty(strings.TrimSpace(r.ChainLabel), r.Chain)
		}
		if _, ok := ds.Stores[store]; !ok || r.StoreName != "" {
			ds.Stores[store] = &StoreInfo{ID: store, Name: firstNonEmpty(r.StoreName, store), Chain: r.Chain}
		}
		it := ds.Items[barcode]
		if it == nil {
			it = &Item{Barcode: barcode}
			ds.Items[barcode] = it
		}
		if r.Date >= it.lastDate {
			it.lastDate = r.Date
			it.Name = firstNonEmpty(strings.TrimSpace(r.Name), it.Name)
			it.RawName = firstNonEmpty(strings.TrimSpace(r.RawName), it.RawName)
			it.Category = firstNonEmpty(strings.TrimSpace(r.Category), it.Category)
		}
		it.IsOwn = it.IsOwn || r.IsOwn
		if strings.Contains(r.ItemType, "عرض") {
			it.IsOffer = true
		}
	}
	ds.cells = make([]cell, 0, len(agg))
	for _, c := range agg {
		ds.cells = append(ds.cells, *c)
	}
	sort.Slice(ds.cells, func(i, j int) bool {
		a, b := ds.cells[i], ds.cells[j]
		if a.month != b.month {
			return a.month < b.month
		}
		if a.store != b.store {
			return a.store < b.store
		}
		return a.barcode < b.barcode
	})
	ds.byMonth = map[string][2]int{}
	for i, c := range ds.cells {
		r, ok := ds.byMonth[c.month]
		if !ok {
			r[0] = i
		}
		r[1] = i + 1
		ds.byMonth[c.month] = r
	}
	for _, it := range ds.Items {
		it.IsOffer = it.IsOffer || strings.Contains(Normalize(it.Name), "عرض")
		it.Form = InferForm(it.Name+" "+it.RawName, it.Category)
		it.Brand = Brand(firstNonEmpty(it.Name, it.RawName))
		it.Parsed = bestParse(it)
		it.Pack = effectivePack(it.Parsed, it.Form)
	}
	ds.inferBareUnits()
	ds.priceCheckOwnOffers()
	return ds
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		if strings.TrimSpace(v) != "" {
			return v
		}
	}
	return ""
}

func confRank(c Confidence) int {
	switch c {
	case ConfOverride:
		return 5
	case ConfHigh:
		return 4
	case ConfMed:
		return 3
	case ConfReview:
		return 2
	default:
		return 1
	}
}

var reOfferMarker = regexp.MustCompile(`عرض|شرنك|ثنائي|ثلاثي|عبوتين|[&+*]|(?:^|[^a-z])x\s*\d|\d\s*x(?:\s|$)|\(\s*\d+\s*عبو[هة]?\s*\)`)

// hasPackMarker reports an offer, shrink or multipack marker in a name; when
// one is present the name's total size is authoritative.
func hasPackMarker(name string) bool {
	return reOfferMarker.MatchString(Normalize(name))
}

// bestParse reads the pack size from sku_name. The retailer's raw name is only
// a fallback: when sku_name carries no size at all, or an unreliable one and no
// offer/shrink/multipack marker explains it, the raw name may supply a usable
// size. A marked sku_name always wins, because the raw name often describes a
// single unit of the offer («فيبا 3 كجم 1 روائح عاديه + 1 روائح خاصه»).
func bestParse(it *Item) PackSize {
	best := Parse(ParseInput{Name: it.Name, IsOwn: it.IsOwn, IsOffer: it.IsOffer})
	if it.RawName == "" || Normalize(it.RawName) == Normalize(it.Name) {
		return best
	}
	if best.Qty > 0 && (best.Confidence.Usable() || hasPackMarker(it.Name)) {
		return best
	}
	alt := Parse(ParseInput{Name: it.RawName, IsOwn: it.IsOwn, IsOffer: it.IsOffer})
	if alt.Qty <= 0 && alt.BareNumber <= 0 {
		return best
	}
	if best.Qty <= 0 {
		if alt.Qty > 0 {
			return alt
		}
		return best
	}
	if confRank(alt.Confidence) > confRank(best.Confidence) {
		return alt
	}
	return best
}

// effectivePack applies form rules to a parse: dual labels pick the kg side
// for powders, and a powder mixing kg with L cannot be summed.
func effectivePack(p PackSize, form Form) PackSize {
	if p.AltQty > 0 && form == FormPowder && p.Unit != UnitKg && p.AltUnit == UnitKg {
		p.Qty, p.PerPack, p.Unit = p.AltQty*float64(p.Multiplier), p.AltQty, UnitKg
	}
	if p.MixedKgL && !form.KgEqualsL() && p.Confidence.Usable() {
		p.Confidence = ConfReview
		p.Notes = append(append([]string(nil), p.Notes...), "mixed_kg_l_powder")
	}
	return p
}

// inferBareUnits resolves names like «فيبا 700 منظف» by borrowing the unit
// of a same-brand, same-category sibling written «700 جم».
func (ds *Dataset) inferBareUnits() {
	type sib struct{ category, brand string }
	known := map[sib]map[float64]Unit{}
	for _, it := range ds.Items {
		if !it.Pack.Confidence.Usable() || len(it.Pack.Parts) != 1 || it.Pack.Multiplier != 1 {
			continue
		}
		k := sib{it.Category, it.Brand}
		if known[k] == nil {
			known[k] = map[float64]Unit{}
		}
		sub := math.Round(it.Pack.PerPack * 1000)
		if it.Pack.Unit == UnitKg || it.Pack.Unit == UnitL {
			known[k][sub] = it.Pack.Unit
		}
	}
	for _, it := range ds.Items {
		if it.Pack.Confidence != ConfNone || it.Pack.BareNumber <= 0 {
			continue
		}
		u, ok := known[sib{it.Category, it.Brand}][it.Pack.BareNumber]
		p := it.Pack
		if !ok {
			p.Confidence = ConfReview
			p.Notes = append(append([]string(nil), p.Notes...), "unit_missing")
			it.Pack = p
			continue
		}
		q := it.Pack.BareNumber / 1000
		p.Qty, p.PerPack, p.Unit, p.Multiplier = q, q, u, 1
		p.Parts = []Part{{Qty: q, Unit: u}}
		p.Confidence, p.Rule = ConfMed, "sibling_unit"
		p.Notes = append(append([]string(nil), p.Notes...), "unit_from_sibling")
		it.Pack = p
	}
}

// priceCheckOwnOffers verifies own multi-pack readings against the
// same-brand single-pack price per kg/L; a reading off by more than the
// band (e.g. «3*1» read as three packs when it is one) goes to review.
func (ds *Dataset) priceCheckOwnOffers() {
	type sums struct{ units, revenue float64 }
	tot := map[string]*sums{}
	for _, c := range ds.cells {
		s := tot[c.barcode]
		if s == nil {
			s = &sums{}
			tot[c.barcode] = s
		}
		s.units += c.units
		s.revenue += c.revenue
	}
	unitPrice := func(it *Item) float64 {
		s := tot[it.Barcode]
		if s == nil || s.units <= 0 || it.Pack.Qty <= 0 {
			return 0
		}
		return s.revenue / (s.units * it.Pack.Qty)
	}
	type sib struct{ category, brand string }
	singles := map[sib][]*Item{}
	for _, it := range ds.Items {
		if it.IsOwn && it.Pack.Confidence == ConfHigh && it.Pack.Kind == KindSingle && it.Pack.Multiplier == 1 && unitPrice(it) > 0 {
			k := sib{it.Category, it.Brand}
			singles[k] = append(singles[k], it)
		}
	}
	for _, it := range ds.Items {
		if !it.IsOwn || !it.Pack.Confidence.Usable() || it.Pack.Kind == KindBundle {
			continue
		}
		n := Normalize(it.Name)
		risky := it.Pack.Multiplier > 1 || it.Pack.NeedsPriceCheck ||
			(it.Pack.Rule == "single" && strings.ContainsAny(n, "+&"))
		if !risky {
			continue
		}
		up := unitPrice(it)
		if up <= 0 {
			continue
		}
		var near []float64
		per := it.Pack.Qty / float64(max(it.Pack.Multiplier, 1))
		for _, s := range singles[sib{it.Category, it.Brand}] {
			if s.Barcode == it.Barcode || s.Pack.Unit != it.Pack.Unit {
				continue
			}
			if s.Pack.Qty >= per*0.8 && s.Pack.Qty <= per*1.25 {
				near = append(near, unitPrice(s))
			}
		}
		ref := median(near)
		if ref == 0 {
			continue
		}
		ratio := up / ref
		p := it.Pack
		if ratio < priceCheckLow || ratio > priceCheckHigh {
			p.Confidence = ConfReview
			p.Notes = append(append([]string(nil), p.Notes...), "price_mismatch")
		} else {
			p.NeedsPriceCheck = false
		}
		it.Pack = p
	}
}

func median(vals []float64) float64 {
	if len(vals) == 0 {
		return 0
	}
	s := append([]float64(nil), vals...)
	sort.Float64s(s)
	n := len(s)
	if n%2 == 1 {
		return s[n/2]
	}
	return (s[n/2-1] + s[n/2]) / 2
}

// Override is an analyst-entered pack size for one barcode.
type Override struct {
	Barcode    string   `json:"barcode"`
	Qty        float64  `json:"qty"` // per pack
	Unit       Unit     `json:"unit"`
	Multiplier int      `json:"multiplier"`
	Kind       PackKind `json:"kind"`
	Note       string   `json:"note,omitempty"`
}

func (o Override) pack() PackSize {
	m := o.Multiplier
	if m < 1 {
		m = 1
	}
	kind := o.Kind
	if kind == "" {
		kind = KindSingle
		if m > 1 {
			kind = KindMultipack
		}
	}
	return PackSize{
		Qty: round6(o.Qty * float64(m)), PerPack: o.Qty, Unit: o.Unit, Multiplier: m,
		Parts: []Part{{Qty: o.Qty, Unit: o.Unit}}, Kind: kind, Confidence: ConfOverride, Rule: "override",
	}
}

// Months returns the sorted months (YYYY-MM) that have data for chain ("" = all).
func (ds *Dataset) Months(chain string) []string {
	set := map[string]bool{}
	for _, c := range ds.cells {
		if chain == "" || c.chain == chain {
			set[c.month] = true
		}
	}
	out := make([]string, 0, len(set))
	for m := range set {
		out = append(out, m)
	}
	sort.Strings(out)
	return out
}

// Chains lists the chain keys present in the data.
func (ds *Dataset) Chains() []string {
	set := map[string]bool{}
	for _, c := range ds.cells {
		if c.chain != "" {
			set[c.chain] = true
		}
	}
	out := make([]string, 0, len(set))
	for k := range set {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// OwnRevenue sums own sales revenue over every month for chain ("" = all).
func (ds *Dataset) OwnRevenue(chain string) float64 {
	total := 0.0
	for _, c := range ds.cells {
		if chain != "" && c.chain != chain {
			continue
		}
		if it := ds.Items[c.barcode]; it != nil && it.IsOwn {
			total += c.revenue
		}
	}
	return total
}

// Categories lists the categories that hold own SKUs in chain ("" = all).
func (ds *Dataset) Categories(chain string) []string {
	set := map[string]bool{}
	for _, c := range ds.cells {
		if chain != "" && c.chain != chain {
			continue
		}
		if it := ds.Items[c.barcode]; it != nil && it.IsOwn && it.Category != "" {
			set[it.Category] = true
		}
	}
	out := make([]string, 0, len(set))
	for k := range set {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// LatestCompleteMonth is the newest month before `current` (YYYY-MM) with
// own sales; a month with under half the previous month's own rows is treated
// as a partial upload and skipped.
func (ds *Dataset) LatestCompleteMonth(chain, current string) string {
	counts := map[string]int{}
	for _, c := range ds.cells {
		if (chain == "" || c.chain == chain) && c.month < current {
			if it := ds.Items[c.barcode]; it != nil && it.IsOwn {
				counts[c.month]++
			}
		}
	}
	months := make([]string, 0, len(counts))
	for m := range counts {
		months = append(months, m)
	}
	sort.Strings(months)
	for i := len(months) - 1; i >= 0; i-- {
		if i > 0 && counts[months[i]]*2 < counts[months[i-1]] {
			continue
		}
		return months[i]
	}
	return ""
}

// weightedMedian is the smallest value whose cumulative weight reaches half of
// the total weight; it falls back to the plain median without positive weights.
func weightedMedian(vals, weights []float64) float64 {
	type vw struct{ v, w float64 }
	list := make([]vw, 0, len(vals))
	total := 0.0
	for i, v := range vals {
		w := weights[i]
		if w > 0 {
			list = append(list, vw{v, w})
			total += w
		}
	}
	if total <= 0 {
		return median(vals)
	}
	sort.Slice(list, func(i, j int) bool { return list[i].v < list[j].v })
	acc := 0.0
	for _, x := range list {
		acc += x.w
		if acc >= total/2-1e-12 {
			return x.v
		}
	}
	return list[len(list)-1].v
}
