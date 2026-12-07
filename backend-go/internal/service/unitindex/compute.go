package unitindex

import (
	"fmt"
	"math"
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Query is one compare-page scope. The same evaluation runs for chain,
// branch and month scopes; only the fact filter changes.
type Query struct {
	Chain    string
	Store    string
	Year     int
	Month    int // 0 = every month of Year («كل الشهور»)
	Category string
	Search   string
	// BranchOnly keeps a branch view to that branch's own competitor sales (no chain fallback). It
	// only takes effect when the requested period is branch-level; on legacy data it is ignored.
	BranchOnly bool
	// AllowedStores limits every scope (own sales, peers and the chain
	// reference) to these store IDs; nil means no restriction.
	AllowedStores map[string]bool
}

// Options carries the analyst decisions stored in Firestore.
type Options struct {
	Pins      map[string]map[string]bool // own barcode → pinned competitor barcodes
	Excludes  map[string]map[string]bool // own barcode → excluded competitor barcodes
	Overrides map[string]Override
}

// Position buckets.
const (
	PosCheaper = "cheaper"
	PosEqual   = "equal"
	PosDearer  = "dearer"
)

// SKU status values explain why a SKU has (or has no) index.
const (
	StatusMatched    = "matched"
	StatusBundle     = "bundle"
	StatusSizeReview = "size_review"
	StatusNoSize     = "no_size"
	StatusNoPeers    = "no_peers"
)

// Ref sources.
const (
	RefBranch = "branch"
	RefChain  = "chain"
)

// Peer is one competitor SKU inside an Adeco SKU's comparison set.
type Peer struct {
	Barcode   string  `json:"barcode"`
	UnitPrice float64 `json:"unit_price"`
	PackPrice float64 `json:"pack_price"`
	Units     float64 `json:"units"`
	Revenue   float64 `json:"revenue"`
	Volume    float64 `json:"volume"`
	Outlier   bool    `json:"outlier,omitempty"`
	Pinned    bool    `json:"pinned,omitempty"`
	OutOfBand bool    `json:"out_of_band,omitempty"`
	Leader    bool    `json:"leader,omitempty"`
	Excluded  bool    `json:"excluded,omitempty"`
}

// SKURow is one Adeco SKU in scope.
type SKURow struct {
	Barcode     string     `json:"barcode"`
	Name        string     `json:"name"`
	Category    string     `json:"category"`
	Brand       string     `json:"brand"`
	Size        string     `json:"size"`
	Qty         float64    `json:"qty"`
	Unit        Unit       `json:"unit"`
	Form        Form       `json:"form"`
	Kind        PackKind   `json:"kind"`
	Confidence  Confidence `json:"confidence"`
	SizeRule    string     `json:"size_rule"`
	SizeNotes   []string   `json:"size_notes,omitempty"`
	Units       float64    `json:"units"`
	Revenue     float64    `json:"revenue"`
	Volume      float64    `json:"volume"`
	PackPrice   *float64   `json:"pack_price"`
	UnitPrice   *float64   `json:"unit_price"`
	RefWavg     *float64   `json:"ref_wavg"`
	RefMedian   *float64   `json:"ref_median"`
	RefLeader   *float64   `json:"ref_leader"`
	Index       *float64   `json:"index"`
	IndexMedian *float64   `json:"index_median"`
	IndexLeader *float64   `json:"index_leader"`
	Position    string     `json:"position"`
	NPeers      int        `json:"n_peers"`
	LowCoverage bool       `json:"low_coverage"`
	RefSource   string     `json:"ref_source"`
	Fallback    bool       `json:"chain_fallback"`
	Status      string     `json:"status"`
	Cheapest    string     `json:"cheapest_peer,omitempty"`
	InversionVs string     `json:"inversion_vs,omitempty"`
	Stores      int        `json:"stores"`
	Peers       []Peer     `json:"peers"`
}

// KPIs are the revenue-weighted roll-ups of matched SKUs (never filled to 100).
type KPIs struct {
	Index            *float64 `json:"index"`
	IndexMedian      *float64 `json:"index_median"`
	IndexLeader      *float64 `json:"index_leader"`
	IndexPrev        *float64 `json:"index_prev"`
	IndexDelta       *float64 `json:"index_delta"`
	PrevMonth        string   `json:"prev_month,omitempty"`
	Matched          int      `json:"matched"`
	Sold             int      `json:"sold"`
	CoverageRevPct   *float64 `json:"coverage_revenue_pct"`
	OwnRevenue       float64  `json:"own_revenue"`
	MatchedRevenue   float64  `json:"matched_revenue"`
	Cheaper          int      `json:"cheaper"`
	Equal            int      `json:"equal"`
	Dearer           int      `json:"dearer"`
	LowCoverage      int      `json:"low_coverage"`
	ChainFallback    int      `json:"chain_fallback"`
	LeaderMatched    int      `json:"leader_matched"`
	VolumeShare      *float64 `json:"volume_share"`
	OwnVolume        float64  `json:"own_volume"`
	CompetitorVolume float64  `json:"competitor_volume"`
}

// CategoryResult groups SKUs of one category with its own roll-up.
type CategoryResult struct {
	Category string      `json:"category"`
	Leader   string      `json:"leader_brand"`
	KPIs     KPIs        `json:"kpis"`
	SKUs     []SKURow    `json:"skus"`
	Ladder   []LadderRow `json:"ladder"`
}

// LadderRow is one SKU on a category's price ladder (EGP per kg / L, cheapest
// first): every Adeco SKU with a unit price plus the best-selling competitors.
type LadderRow struct {
	Barcode     string   `json:"barcode"`
	Name        string   `json:"name"`
	Line        string   `json:"line"`
	IsOwn       bool     `json:"is_own"`
	Size        string   `json:"size"`
	Qty         float64  `json:"qty"`
	Unit        Unit     `json:"unit"`
	Kind        PackKind `json:"kind"`
	UnitPrice   float64  `json:"unit_price"`
	Revenue     float64  `json:"revenue"`
	InversionVs string   `json:"inversion_vs,omitempty"`
	form        Form
}

// ladderCompetitors caps the competitor rows per category ladder.
const ladderCompetitors = 25

// CompetitorInfo describes a competitor barcode referenced by peers.
type CompetitorInfo struct {
	Barcode    string     `json:"barcode"`
	Name       string     `json:"name"`
	Brand      string     `json:"brand"`
	Category   string     `json:"category"`
	Size       string     `json:"size"`
	Qty        float64    `json:"qty"`
	Unit       Unit       `json:"unit"`
	Kind       PackKind   `json:"kind"`
	Confidence Confidence `json:"confidence"`
}

// OfferRow is an own promo / shrink / bundle SKU for «العروض والشرنك».
type OfferRow struct {
	Barcode         string   `json:"barcode"`
	Name            string   `json:"name"`
	Category        string   `json:"category"`
	Kind            PackKind `json:"kind"`
	Size            string   `json:"size"`
	Units           float64  `json:"units"`
	Revenue         float64  `json:"revenue"`
	PackPrice       *float64 `json:"pack_price"`
	UnitPrice       *float64 `json:"unit_price"`
	SingleUnitPrice *float64 `json:"single_unit_price"`
	DiscountPct     *float64 `json:"discount_pct"`
	InIndex         bool     `json:"in_index"`
	Index           *float64 `json:"index"`
	Status          string   `json:"status"`
}

// QualityItem is a SKU whose size the index could not trust.
type QualityItem struct {
	Barcode    string     `json:"barcode"`
	Name       string     `json:"name"`
	Category   string     `json:"category"`
	IsOwn      bool       `json:"is_own"`
	Confidence Confidence `json:"confidence"`
	Rule       string     `json:"rule"`
	Notes      []string   `json:"notes,omitempty"`
	Size       string     `json:"size"`
	BareNumber float64    `json:"bare_number,omitempty"`
	Revenue    float64    `json:"revenue"`
	Override   *Override  `json:"override,omitempty"`
}

// OutlierItem is a competitor SKU dropped from reference prices because its
// unit price was extreme and isolated (see markOutliers).
type OutlierItem struct {
	Barcode   string  `json:"barcode"`
	Name      string  `json:"name"`
	Category  string  `json:"category"`
	Unit      Unit    `json:"unit"`
	UnitPrice float64 `json:"unit_price"`
	RefMedian float64 `json:"ref_median"`
	Revenue   float64 `json:"revenue"`
	Rows      int     `json:"rows"`
}

// BranchCoverage reports how much competitor data a branch has.
type BranchCoverage struct {
	StoreID   string `json:"store_id"`
	StoreName string `json:"store_name"`
	OwnSKUs   int    `json:"own_skus"`
	// CompetitorSKUs / CompetitorShare are the branch's own competitor coverage. They are filled
	// only for a branch-level period; legacy competitor rows sit on one branch per product-month,
	// so a per-branch count would be misleading and they stay 0 (omitted).
	CompetitorSKUs  int     `json:"competitor_skus,omitempty"`
	OwnRevenue      float64 `json:"own_revenue"`
	CompetitorShare float64 `json:"competitor_revenue,omitempty"`
}

// Quality is the «جودة البيانات» tab.
type Quality struct {
	OwnIssues        []QualityItem    `json:"own_issues"`
	CompetitorIssues []QualityItem    `json:"competitor_issues"`
	CompetitorCounts map[string]int   `json:"competitor_counts"`
	OwnCounts        map[string]int   `json:"own_counts"`
	Exclusions       ExclusionStats   `json:"exclusions"`
	OutlierSKUs      int              `json:"outlier_skus"`
	Outliers         []OutlierItem    `json:"outliers"`
	Branches         []BranchCoverage `json:"branches"`
	Overrides        int              `json:"overrides"`
}

// Result is the full compare-page payload for one scope.
type Result struct {
	Query       Query                     `json:"-"`
	Months      []string                  `json:"months"`
	StoreName   string                    `json:"store_name,omitempty"`
	KPIs        KPIs                      `json:"kpis"`
	Categories  []CategoryResult          `json:"categories"`
	Competitors map[string]CompetitorInfo `json:"competitors"`
	Offers      []OfferRow                `json:"offers"`
	Quality     Quality                   `json:"quality"`
	// CompetitorBranchLevel is true when every month of the requested period holds branch-level
	// competitor rows (domain.CompetitorBranchLevel). It enables branch peers, branch-only and the
	// per-branch competitor coverage.
	CompetitorBranchLevel bool `json:"competitor_branch_level"`
	// CompetitorChainOnly is true in a branch view of a legacy / mixed period: competitor prices,
	// peers, ladder and quality counts are chain-level (the competitor total sits on one branch).
	CompetitorChainOnly bool   `json:"competitor_chain_only"`
	CompetitorNoteAR    string `json:"competitor_note_ar,omitempty"`
}

type agg struct {
	units   float64
	revenue float64
	stores  map[string]bool
}

type scopeAgg struct {
	chain map[string]*agg
	store map[string]*agg
}

func monthKey(y, m int) string { return fmt.Sprintf("%04d-%02d", y, m) }

// ScopeMonths returns the months a query covers among months with data.
func (ds *Dataset) ScopeMonths(q Query) []string {
	if q.Month > 0 {
		return []string{monthKey(q.Year, q.Month)}
	}
	prefix := fmt.Sprintf("%04d-", q.Year)
	var out []string
	for _, m := range ds.Months(q.Chain) {
		if strings.HasPrefix(m, prefix) {
			out = append(out, m)
		}
	}
	return out
}

func (ds *Dataset) aggregate(q Query, months map[string]bool) scopeAgg {
	chain, store := q.Chain, q.Store
	sa := scopeAgg{chain: map[string]*agg{}}
	if store != "" {
		sa.store = map[string]*agg{}
	}
	add := func(m map[string]*agg, c cell) {
		a := m[c.barcode]
		if a == nil {
			a = &agg{stores: map[string]bool{}}
			m[c.barcode] = a
		}
		a.units += c.units
		a.revenue += c.revenue
		a.stores[c.store] = true
	}
	for m := range months {
		r, ok := ds.byMonth[m]
		if !ok {
			continue
		}
		for _, c := range ds.cells[r[0]:r[1]] {
			if chain != "" && c.chain != chain {
				continue
			}
			if q.AllowedStores != nil && !q.AllowedStores[c.store] {
				continue
			}
			add(sa.chain, c)
			if store != "" && c.store == store {
				add(sa.store, c)
			}
		}
	}
	return sa
}

func (ds *Dataset) pack(it *Item, opts Options) PackSize {
	if o, ok := opts.Overrides[it.Barcode]; ok && o.Qty > 0 && o.Unit != "" {
		return o.pack()
	}
	return it.Pack
}

func compatible(a Unit, af Form, b Unit, bf Form) bool {
	if a == b {
		return true
	}
	kgL := (a == UnitKg && b == UnitL) || (a == UnitL && b == UnitKg)
	return kgL && af.KgEqualsL() && bf.KgEqualsL()
}

func ptr(v float64) *float64 {
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return nil
	}
	r := math.Round(v*100) / 100
	return &r
}

func positionOf(idx float64) string {
	switch {
	case idx < 100-EqualBand:
		return PosCheaper
	case idx > 100+EqualBand:
		return PosDearer
	default:
		return PosEqual
	}
}

type evaluator struct {
	ds        *Dataset
	q         Query
	opts      Options
	sa        scopeAgg
	compByCat map[string][]string
	leaders   map[string]string
	packs     map[string]PackSize
	outliers  map[string]*OutlierItem
	// branchLevel: every month of the evaluated period holds branch-level competitor rows.
	branchLevel bool
}

func (ds *Dataset) newEvaluator(q Query, opts Options, months []string) *evaluator {
	set := map[string]bool{}
	for _, m := range months {
		set[m] = true
	}
	e := &evaluator{ds: ds, q: q, opts: opts, sa: ds.aggregate(q, set),
		compByCat: map[string][]string{}, leaders: map[string]string{}, packs: map[string]PackSize{},
		outliers: map[string]*OutlierItem{}}
	e.branchLevel = len(months) > 0 && ds.scope.BranchLevelPeriod(q.Chain, months)
	brandRev := map[string]map[string]float64{}
	for bc, a := range e.sa.chain {
		it := ds.Items[bc]
		if it == nil || it.IsOwn {
			continue
		}
		p := e.packOf(it)
		if p.Confidence.Usable() && p.Kind != KindBundle && p.Qty > 0 {
			e.compByCat[it.Category] = append(e.compByCat[it.Category], bc)
		}
		if it.Brand != "" {
			if brandRev[it.Category] == nil {
				brandRev[it.Category] = map[string]float64{}
			}
			brandRev[it.Category][it.Brand] += a.revenue
		}
	}
	for cat, list := range e.compByCat {
		sort.Strings(list)
		e.compByCat[cat] = list
	}
	for cat, m := range brandRev {
		best, bestRev := "", 0.0
		for b, r := range m {
			if r > bestRev || (r == bestRev && b < best) {
				best, bestRev = b, r
			}
		}
		e.leaders[cat] = best
	}
	return e
}

func (e *evaluator) packOf(it *Item) PackSize {
	if p, ok := e.packs[it.Barcode]; ok {
		return p
	}
	p := e.ds.pack(it, e.opts)
	e.packs[it.Barcode] = p
	return p
}

// peers builds the comparison set of one own SKU from a fact scope.
// includeOutOfBand also returns same-category candidates outside the size
// band (for the pin picker in the SKU sheet).
func (e *evaluator) peers(own *Item, op PackSize, src map[string]*agg, includeOutOfBand bool) []Peer {
	pins := e.opts.Pins[own.Barcode]
	excl := e.opts.Excludes[own.Barcode]
	seen := map[string]bool{}
	var out []Peer
	consider := func(bc string, pinned bool) {
		if seen[bc] {
			return
		}
		seen[bc] = true
		it := e.ds.Items[bc]
		a := src[bc]
		if it == nil || it.IsOwn || a == nil || a.units <= 0 || a.revenue <= 0 {
			return
		}
		p := e.packOf(it)
		if !p.Confidence.Usable() || p.Kind == KindBundle || p.Qty <= 0 {
			return
		}
		if !compatible(op.Unit, own.Form, p.Unit, it.Form) {
			return
		}
		ratio := p.Qty / op.Qty
		inBand := ratio >= BandMin-1e-9 && ratio <= BandMax+1e-9
		excluded := excl[bc]
		if (!inBand && !pinned && !includeOutOfBand) || (excluded && !includeOutOfBand) {
			return
		}
		vol := a.units * p.Qty
		out = append(out, Peer{
			Barcode: bc, UnitPrice: a.revenue / vol, PackPrice: a.revenue / a.units,
			Units: a.units, Revenue: a.revenue, Volume: vol, Pinned: pinned, OutOfBand: !inBand,
			Leader: it.Brand != "" && it.Brand == e.leaders[own.Category], Excluded: excluded,
		})
	}
	for bc := range pins {
		consider(bc, true)
	}
	for _, bc := range e.compByCat[own.Category] {
		consider(bc, false)
	}
	markOutliers(out)
	sort.Slice(out, func(i, j int) bool {
		if out[i].UnitPrice != out[j].UnitPrice {
			return out[i].UnitPrice < out[j].UnitPrice
		}
		return out[i].Barcode < out[j].Barcode
	})
	return out
}

// markOutliers flags only extreme, isolated unit prices: beyond ×/÷OutlierFactor
// of the revenue-weighted median and with no neighbour within ×/÷2. Two price
// tiers in one category (cheap cleaners vs Dettol) are both kept, because a
// tier's members support each other.
func markOutliers(ps []Peer) {
	var prices, weights []float64
	for _, p := range ps {
		if !p.Excluded && (!p.OutOfBand || p.Pinned) {
			prices = append(prices, p.UnitPrice)
			weights = append(weights, p.Revenue)
		}
	}
	med := weightedMedian(prices, weights)
	if med <= 0 {
		return
	}
	for i := range ps {
		if ps[i].Excluded || (ps[i].OutOfBand && !ps[i].Pinned) {
			continue
		}
		up := ps[i].UnitPrice
		if up >= med/OutlierFactor && up <= med*OutlierFactor {
			continue
		}
		isolated := true
		for j, o := range ps {
			if j == i || o.Excluded || (o.OutOfBand && !o.Pinned) {
				continue
			}
			if o.UnitPrice >= up/tierFactor && o.UnitPrice <= up*tierFactor {
				isolated = false
				break
			}
		}
		ps[i].Outlier = isolated
	}
}

func counted(p Peer) bool { return !p.Outlier && !p.Excluded && (!p.OutOfBand || p.Pinned) }

func countPeers(ps []Peer) int {
	n := 0
	for _, p := range ps {
		if counted(p) {
			n++
		}
	}
	return n
}

type refs struct {
	wavg, med, leader float64
	n                 int
}

func refsOf(ps []Peer) refs {
	var rev, vol, lrev, lvol float64
	var prices []float64
	r := refs{}
	for _, p := range ps {
		if !counted(p) {
			continue
		}
		r.n++
		rev += p.Revenue
		vol += p.Volume
		prices = append(prices, p.UnitPrice)
		if p.Leader {
			lrev += p.Revenue
			lvol += p.Volume
		}
	}
	if vol > 0 {
		r.wavg = rev / vol
	}
	r.med = median(prices)
	if lvol > 0 {
		r.leader = lrev / lvol
	}
	return r
}

func (e *evaluator) noteOutliers(ps []Peer, refMedian float64) {
	for _, p := range ps {
		if !p.Outlier {
			continue
		}
		o := e.outliers[p.Barcode]
		if o == nil {
			it := e.ds.Items[p.Barcode]
			o = &OutlierItem{Barcode: p.Barcode, Unit: e.packOf(it).Unit, UnitPrice: round2(p.UnitPrice),
				RefMedian: round2(refMedian), Revenue: round2(p.Revenue)}
			if it != nil {
				o.Name, o.Category = firstNonEmpty(it.Name, it.RawName), it.Category
			}
			e.outliers[p.Barcode] = o
		}
		o.Rows++
	}
}

// branchPeers is true when a branch view reads the branch's own competitor sales: a branch is
// selected and the period is branch-level. Otherwise competitor facts are chain-level.
func (e *evaluator) branchPeers() bool { return e.q.Store != "" && e.branchLevel }

// competitorScope is where competitor facts are read: the selected branch in a branch-level period,
// else the chain (legacy competitor rows sit on one branch per product-month).
func (e *evaluator) competitorScope() map[string]*agg {
	if e.branchPeers() {
		return e.sa.store
	}
	return e.sa.chain
}

func (e *evaluator) ownScope() map[string]*agg {
	if e.q.Store != "" {
		return e.sa.store
	}
	return e.sa.chain
}

func (e *evaluator) matchesFilters(it *Item) bool {
	if e.q.Category != "" && Normalize(it.Category) != Normalize(e.q.Category) {
		return false
	}
	return MatchesSearch(e.q.Search, it.Name, it.RawName, it.Brand, it.Barcode)
}

func (e *evaluator) evalSKU(it *Item, a *agg, withPeers bool) SKURow {
	p := e.packOf(it)
	row := SKURow{
		Barcode: it.Barcode, Name: firstNonEmpty(it.Name, it.RawName), Category: it.Category, Brand: it.Brand,
		Size: p.Label(), Qty: p.Qty, Unit: p.Unit, Form: it.Form, Kind: p.Kind, Confidence: p.Confidence,
		SizeRule: p.Rule, SizeNotes: p.Notes, Units: a.units, Revenue: round2(a.revenue), Stores: len(a.stores),
		Peers: []Peer{},
	}
	if a.units > 0 {
		row.PackPrice = ptr(a.revenue / a.units)
	}
	switch {
	case p.Kind == KindBundle:
		row.Status = StatusBundle
		return row
	case p.Confidence == ConfNone && p.BareNumber == 0:
		row.Status = StatusNoSize
		return row
	case !p.Confidence.Usable() || p.Qty <= 0:
		row.Status = StatusSizeReview
		return row
	}
	row.Volume = a.units * p.Qty
	own := a.revenue / row.Volume
	row.UnitPrice = ptr(own)

	var ps []Peer
	row.RefSource = RefChain
	if e.branchPeers() {
		row.RefSource = RefBranch
		ps = e.peers(it, p, e.sa.store, false)
		if !e.q.BranchOnly && countPeers(ps) < LowCoverageN {
			chainPeers := e.peers(it, p, e.sa.chain, false)
			if countPeers(chainPeers) > countPeers(ps) {
				ps = chainPeers
				row.RefSource = RefChain
				row.Fallback = true
			}
		}
	} else {
		ps = e.peers(it, p, e.sa.chain, false)
	}
	r := refsOf(ps)
	e.noteOutliers(ps, r.med)
	row.NPeers = r.n
	row.LowCoverage = r.n < LowCoverageN
	if withPeers {
		row.Peers = ps
	}
	if r.n == 0 || r.wavg <= 0 {
		row.Status = StatusNoPeers
		return row
	}
	row.Status = StatusMatched
	row.RefWavg, row.RefMedian = ptr(r.wavg), ptr(r.med)
	idx := own / r.wavg * 100
	row.Index = ptr(idx)
	row.Position = positionOf(idx)
	if r.med > 0 {
		row.IndexMedian = ptr(own / r.med * 100)
	}
	if r.leader > 0 {
		row.RefLeader = ptr(r.leader)
		row.IndexLeader = ptr(own / r.leader * 100)
	}
	for _, pr := range ps {
		if counted(pr) {
			row.Cheapest = pr.Barcode
			break
		}
	}
	return row
}

func round2(v float64) float64 { return math.Round(v*100) / 100 }

// rollup computes revenue-weighted indices over matched SKUs only.
func rollup(rows []SKURow) KPIs {
	k := KPIs{}
	var wIdx, wMed, wLead, revMed, revLead float64
	for _, r := range rows {
		k.Sold++
		k.OwnRevenue += r.Revenue
		if r.Status != StatusMatched || r.Index == nil {
			continue
		}
		k.Matched++
		k.MatchedRevenue += r.Revenue
		wIdx += *r.Index * r.Revenue
		if r.IndexMedian != nil {
			wMed += *r.IndexMedian * r.Revenue
			revMed += r.Revenue
		}
		if r.IndexLeader != nil {
			wLead += *r.IndexLeader * r.Revenue
			revLead += r.Revenue
			k.LeaderMatched++
		}
		switch r.Position {
		case PosCheaper:
			k.Cheaper++
		case PosEqual:
			k.Equal++
		case PosDearer:
			k.Dearer++
		}
		if r.LowCoverage {
			k.LowCoverage++
		}
		if r.Fallback {
			k.ChainFallback++
		}
	}
	if k.MatchedRevenue > 0 {
		k.Index = ptr(wIdx / k.MatchedRevenue)
	}
	if revMed > 0 {
		k.IndexMedian = ptr(wMed / revMed)
	}
	if revLead > 0 {
		k.IndexLeader = ptr(wLead / revLead)
	}
	if k.OwnRevenue > 0 {
		k.CoverageRevPct = ptr(k.MatchedRevenue / k.OwnRevenue * 100)
	}
	k.OwnRevenue = round2(k.OwnRevenue)
	k.MatchedRevenue = round2(k.MatchedRevenue)
	return k
}

// skuRows evaluates every own SKU sold in scope that passes the filters.
func (e *evaluator) skuRows(withPeers bool) []SKURow {
	src := e.ownScope()
	keys := make([]string, 0, len(src))
	for bc := range src {
		keys = append(keys, bc)
	}
	sort.Strings(keys)
	var rows []SKURow
	for _, bc := range keys {
		it := e.ds.Items[bc]
		a := src[bc]
		if it == nil || !it.IsOwn || a.units <= 0 || !e.matchesFilters(it) {
			continue
		}
		rows = append(rows, e.evalSKU(it, a, withPeers))
	}
	return rows
}

// volumeShare is own kg/L volume over own + competitor volume in the
// categories of the given SKUs, from the own scope (no chain fallback).
func (e *evaluator) volumeShare(rows []SKURow) (share *float64, ownVol, compVol float64) {
	if e.q.Store != "" && !e.branchLevel {
		// Legacy competitor volume is chain-level only: a branch's own volume over the chain's
		// competitor volume would be a meaningless share, so none is shown in a branch view.
		return nil, 0, 0
	}
	cats := map[string]bool{}
	for _, r := range rows {
		cats[r.Category] = true
		if r.Volume > 0 && (r.Unit == UnitKg || r.Unit == UnitL) && r.Kind != KindBundle {
			ownVol += r.Volume
		}
	}
	for bc, a := range e.ownScope() {
		it := e.ds.Items[bc]
		if it == nil || it.IsOwn || !cats[it.Category] {
			continue
		}
		p := e.packOf(it)
		if p.Confidence.Usable() && p.Kind != KindBundle && (p.Unit == UnitKg || p.Unit == UnitL) {
			compVol += a.units * p.Qty
		}
	}
	if ownVol+compVol > 0 && compVol > 0 {
		share = ptr(ownVol / (ownVol + compVol) * 100)
	}
	return share, round2(ownVol), round2(compVol)
}

func markInversions(rows []SKURow) {
	type grp struct {
		brand string
		unit  Unit
		form  Form
	}
	groups := map[grp][]int{}
	for i, r := range rows {
		if r.UnitPrice == nil || r.Kind != KindSingle {
			continue
		}
		u := r.Unit
		if u == UnitL && r.Form.KgEqualsL() {
			u = UnitKg
		}
		g := grp{r.Brand, u, r.Form}
		groups[g] = append(groups[g], i)
	}
	for _, idx := range groups {
		sort.Slice(idx, func(a, b int) bool { return rows[idx[a]].Qty < rows[idx[b]].Qty })
		for j := 1; j < len(idx); j++ {
			big := &rows[idx[j]]
			for k := 0; k < j; k++ {
				small := rows[idx[k]]
				if small.Qty < big.Qty && *big.UnitPrice > *small.UnitPrice*(1+EqualBand/100) {
					big.InversionVs = small.Barcode
					break
				}
			}
		}
	}
}

// Compute evaluates the full compare payload for one scope.
func (ds *Dataset) Compute(q Query, opts Options) Result {
	months := ds.ScopeMonths(q)
	e := ds.newEvaluator(q, opts, months)
	rows := e.skuRows(false)

	res := Result{Query: q, Months: months, Competitors: map[string]CompetitorInfo{}, Categories: []CategoryResult{}, Offers: []OfferRow{}}
	if si := ds.Stores[q.Store]; si != nil {
		res.StoreName = si.Name
	}
	res.CompetitorBranchLevel = e.branchLevel
	if q.Store != "" && !e.branchLevel {
		res.CompetitorChainOnly = true
		res.CompetitorNoteAR = domain.CompetitorChainOnlyNoteAR
	}
	res.KPIs = rollup(rows)
	res.KPIs.VolumeShare, res.KPIs.OwnVolume, res.KPIs.CompetitorVolume = e.volumeShare(rows)

	if q.Month > 0 {
		py, pm := q.Year, q.Month-1
		if pm == 0 {
			py, pm = q.Year-1, 12
		}
		pq := q
		pq.Year, pq.Month = py, pm
		pe := ds.newEvaluator(pq, opts, []string{monthKey(py, pm)})
		prev := rollup(pe.skuRows(false))
		res.KPIs.PrevMonth = monthKey(py, pm)
		if prev.Index != nil {
			res.KPIs.IndexPrev = prev.Index
			if res.KPIs.Index != nil {
				res.KPIs.IndexDelta = ptr(*res.KPIs.Index - *prev.Index)
			}
		}
	}

	byCat := map[string][]SKURow{}
	for _, r := range rows {
		byCat[r.Category] = append(byCat[r.Category], r)
	}
	for cat, list := range byCat {
		markInversions(list)
		sort.SliceStable(list, func(i, j int) bool {
			if list[i].Revenue != list[j].Revenue {
				return list[i].Revenue > list[j].Revenue
			}
			return list[i].Barcode < list[j].Barcode
		})
		cr := CategoryResult{Category: cat, Leader: e.leaders[cat], KPIs: rollup(list), SKUs: list, Ladder: e.ladder(cat, list)}
		cr.KPIs.VolumeShare, cr.KPIs.OwnVolume, cr.KPIs.CompetitorVolume = e.volumeShare(list)
		res.Categories = append(res.Categories, cr)
		for _, r := range list {
			if r.Cheapest != "" {
				res.Competitors[r.Cheapest] = e.competitorInfo(r.Cheapest)
			}
		}
	}
	sort.Slice(res.Categories, func(i, j int) bool {
		if res.Categories[i].KPIs.OwnRevenue != res.Categories[j].KPIs.OwnRevenue {
			return res.Categories[i].KPIs.OwnRevenue > res.Categories[j].KPIs.OwnRevenue
		}
		return res.Categories[i].Category < res.Categories[j].Category
	})
	res.Offers = e.offers(rows)
	res.Quality = e.quality(rows)
	return res
}

// ladder orders a category's Adeco SKUs and top competitors by price per kg / L
// and flags inversions: within one line (brand, same unit and form) a bigger
// single pack that costs more per unit than a smaller one.
func (e *evaluator) ladder(cat string, rows []SKURow) []LadderRow {
	out := []LadderRow{}
	for _, r := range rows {
		if r.UnitPrice == nil || r.Kind == KindBundle || (r.Unit != UnitKg && r.Unit != UnitL) {
			continue
		}
		out = append(out, LadderRow{Barcode: r.Barcode, Name: r.Name, Line: r.Brand, IsOwn: true, Size: r.Size, Qty: r.Qty,
			Unit: r.Unit, Kind: r.Kind, UnitPrice: *r.UnitPrice, Revenue: r.Revenue, form: r.Form})
	}
	src := e.competitorScope()
	var comps []LadderRow
	for _, bc := range e.compByCat[cat] {
		a, it := src[bc], e.ds.Items[bc]
		if a == nil || it == nil || a.units <= 0 || a.revenue <= 0 {
			continue
		}
		p := e.packOf(it)
		if (p.Unit != UnitKg && p.Unit != UnitL) || p.Qty <= 0 {
			continue
		}
		comps = append(comps, LadderRow{Barcode: bc, Name: firstNonEmpty(it.Name, it.RawName), Line: it.Brand, Size: p.Label(),
			Qty: p.Qty, Unit: p.Unit, Kind: p.Kind, UnitPrice: a.revenue / (a.units * p.Qty), Revenue: round2(a.revenue), form: it.Form})
	}
	sort.Slice(comps, func(i, j int) bool {
		if comps[i].Revenue != comps[j].Revenue {
			return comps[i].Revenue > comps[j].Revenue
		}
		return comps[i].Barcode < comps[j].Barcode
	})
	if len(comps) > ladderCompetitors {
		comps = comps[:ladderCompetitors]
	}
	out = append(out, comps...)
	markLadderInversions(out)
	for i := range out {
		out[i].UnitPrice = round2(out[i].UnitPrice)
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].UnitPrice != out[j].UnitPrice {
			return out[i].UnitPrice < out[j].UnitPrice
		}
		return out[i].Barcode < out[j].Barcode
	})
	return out
}

func markLadderInversions(rows []LadderRow) {
	type grp struct {
		line string
		unit Unit
		form Form
	}
	groups := map[grp][]int{}
	for i, r := range rows {
		if r.Kind != KindSingle || r.Line == "" {
			continue
		}
		u := r.Unit
		if u == UnitL && r.form.KgEqualsL() {
			u = UnitKg
		}
		g := grp{r.Line, u, r.form}
		groups[g] = append(groups[g], i)
	}
	for _, idx := range groups {
		sort.Slice(idx, func(a, b int) bool { return rows[idx[a]].Qty < rows[idx[b]].Qty })
		for j := 1; j < len(idx); j++ {
			big := &rows[idx[j]]
			for k := 0; k < j; k++ {
				small := rows[idx[k]]
				if small.Qty < big.Qty && big.UnitPrice > small.UnitPrice*(1+EqualBand/100) {
					big.InversionVs = small.Barcode
					break
				}
			}
		}
	}
}

func (e *evaluator) competitorInfo(bc string) CompetitorInfo {
	it := e.ds.Items[bc]
	if it == nil {
		return CompetitorInfo{Barcode: bc}
	}
	p := e.packOf(it)
	return CompetitorInfo{Barcode: bc, Name: firstNonEmpty(it.Name, it.RawName), Brand: it.Brand, Category: it.Category,
		Size: p.Label(), Qty: p.Qty, Unit: p.Unit, Kind: p.Kind, Confidence: p.Confidence}
}

func (e *evaluator) offers(rows []SKURow) []OfferRow {
	type key struct {
		cat, brand string
		unit       Unit
		per        float64
	}
	singles := map[key][2]float64{}
	for _, r := range rows {
		if r.Kind == KindSingle && r.Confidence == ConfHigh && r.UnitPrice != nil && !e.ds.Items[r.Barcode].IsOffer {
			k := key{r.Category, r.Brand, r.Unit, math.Round(r.Qty * 1000)}
			v := singles[k]
			singles[k] = [2]float64{v[0] + r.Revenue, v[1] + r.Volume}
		}
	}
	out := []OfferRow{}
	for _, r := range rows {
		it := e.ds.Items[r.Barcode]
		if r.Kind == KindSingle && !it.IsOffer {
			continue
		}
		o := OfferRow{Barcode: r.Barcode, Name: r.Name, Category: r.Category, Kind: r.Kind, Size: r.Size,
			Units: r.Units, Revenue: r.Revenue, PackPrice: r.PackPrice, UnitPrice: r.UnitPrice,
			InIndex: r.Status == StatusMatched, Index: r.Index, Status: r.Status}
		p := e.packOf(it)
		if r.UnitPrice != nil && p.Multiplier >= 1 {
			per := p.PerPack
			if len(p.Parts) > 1 {
				per = p.Parts[0].Qty
			}
			if s, ok := singles[key{r.Category, r.Brand, r.Unit, math.Round(per * 1000)}]; ok && s[1] > 0 {
				sup := s[0] / s[1]
				o.SingleUnitPrice = ptr(sup)
				o.DiscountPct = ptr((1 - *r.UnitPrice/sup) * 100)
			}
		}
		out = append(out, o)
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].Revenue != out[j].Revenue {
			return out[i].Revenue > out[j].Revenue
		}
		return out[i].Barcode < out[j].Barcode
	})
	return out
}

func (e *evaluator) quality(rows []SKURow) Quality {
	q := Quality{Outliers: []OutlierItem{}, OwnIssues: []QualityItem{}, CompetitorIssues: []QualityItem{}, CompetitorCounts: map[string]int{},
		OwnCounts: map[string]int{}, Exclusions: e.ds.Exclusions, Branches: []BranchCoverage{}, Overrides: len(e.opts.Overrides)}
	issue := func(it *Item, rev float64) QualityItem {
		p := e.packOf(it)
		qi := QualityItem{Barcode: it.Barcode, Name: firstNonEmpty(it.Name, it.RawName), Category: it.Category, IsOwn: it.IsOwn,
			Confidence: p.Confidence, Rule: p.Rule, Notes: p.Notes, Size: p.Label(), BareNumber: p.BareNumber, Revenue: round2(rev)}
		if o, ok := e.opts.Overrides[it.Barcode]; ok {
			oc := o
			qi.Override = &oc
		}
		return qi
	}
	for _, r := range rows {
		it := e.ds.Items[r.Barcode]
		q.OwnCounts[string(r.Confidence)]++
		if r.Status == StatusSizeReview || r.Status == StatusNoSize || r.Confidence == ConfOverride || len(r.SizeNotes) > 0 && hasNote(r.SizeNotes, "price_mismatch") {
			q.OwnIssues = append(q.OwnIssues, issue(it, r.Revenue))
		}
	}
	cats := map[string]bool{}
	for _, r := range rows {
		cats[r.Category] = true
	}
	for bc, a := range e.competitorScope() {
		it := e.ds.Items[bc]
		if it == nil || it.IsOwn || (len(cats) > 0 && !cats[it.Category]) {
			continue
		}
		p := e.packOf(it)
		q.CompetitorCounts[string(p.Confidence)]++
		if !p.Confidence.Usable() {
			q.CompetitorIssues = append(q.CompetitorIssues, issue(it, a.revenue))
		}
	}
	byRev := func(list []QualityItem) {
		sort.Slice(list, func(i, j int) bool {
			if list[i].Revenue != list[j].Revenue {
				return list[i].Revenue > list[j].Revenue
			}
			return list[i].Barcode < list[j].Barcode
		})
	}
	for _, o := range e.outliers {
		q.Outliers = append(q.Outliers, *o)
	}
	sort.Slice(q.Outliers, func(i, j int) bool {
		if q.Outliers[i].Revenue != q.Outliers[j].Revenue {
			return q.Outliers[i].Revenue > q.Outliers[j].Revenue
		}
		return q.Outliers[i].Barcode < q.Outliers[j].Barcode
	})
	q.OutlierSKUs = len(q.Outliers)
	if len(q.Outliers) > 50 {
		q.Outliers = q.Outliers[:50]
	}
	byRev(q.OwnIssues)
	byRev(q.CompetitorIssues)
	if len(q.CompetitorIssues) > 100 {
		q.CompetitorIssues = q.CompetitorIssues[:100]
	}

	type cov struct {
		own, comp       map[string]bool
		ownRev, compRev float64
	}
	stores := map[string]*cov{}
	for bc, a := range e.sa.chain {
		it := e.ds.Items[bc]
		if it == nil {
			continue
		}
		for s := range a.stores {
			c := stores[s]
			if c == nil {
				c = &cov{own: map[string]bool{}, comp: map[string]bool{}}
				stores[s] = c
			}
			if it.IsOwn {
				c.own[bc] = true
			} else if e.branchLevel && e.packOf(it).Confidence.Usable() {
				c.comp[bc] = true
			}
		}
	}
	for _, c := range e.ds.cells {
		sc := stores[c.store]
		if sc == nil || (e.q.Chain != "" && c.chain != e.q.Chain) || !e.inMonths(c.month) ||
			(e.q.AllowedStores != nil && !e.q.AllowedStores[c.store]) {
			continue
		}
		if it := e.ds.Items[c.barcode]; it != nil && it.IsOwn {
			sc.ownRev += c.revenue
		} else if e.branchLevel {
			sc.compRev += c.revenue
		}
	}
	for id, c := range stores {
		name := id
		if si := e.ds.Stores[id]; si != nil {
			name = si.Name
		}
		q.Branches = append(q.Branches, BranchCoverage{StoreID: id, StoreName: name, OwnSKUs: len(c.own),
			CompetitorSKUs: len(c.comp), OwnRevenue: round2(c.ownRev), CompetitorShare: round2(c.compRev)})
	}
	sort.Slice(q.Branches, func(i, j int) bool {
		if q.Branches[i].OwnRevenue != q.Branches[j].OwnRevenue {
			return q.Branches[i].OwnRevenue > q.Branches[j].OwnRevenue
		}
		return q.Branches[i].StoreID < q.Branches[j].StoreID
	})
	return q
}

func (e *evaluator) inMonths(m string) bool {
	if e.q.Month > 0 {
		return m == monthKey(e.q.Year, e.q.Month)
	}
	return strings.HasPrefix(m, fmt.Sprintf("%04d-", e.q.Year))
}

func hasNote(notes []string, n string) bool {
	for _, x := range notes {
		if x == n {
			return true
		}
	}
	return false
}
