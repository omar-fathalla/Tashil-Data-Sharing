package unitindex

import "sort"

// TrendPoint is one month of an Adeco SKU's index in the selected scope.
type TrendPoint struct {
	Month     string   `json:"month"`
	Units     float64  `json:"units"`
	UnitPrice *float64 `json:"unit_price"`
	RefWavg   *float64 `json:"ref_wavg"`
	Index     *float64 `json:"index"`
	NPeers    int      `json:"n_peers"`
	RefSource string   `json:"ref_source"`
}

// CompetitorMonth is one month a competitor SKU sold in the sheet's scope.
// Months without sales are left out, so a chart shows a gap, never a zero.
type CompetitorMonth struct {
	Month     string  `json:"month"`
	UnitPrice float64 `json:"unit_price"`
	Units     float64 `json:"units"`
}

// BranchPoint is the SKU's index in one branch of the chain.
type BranchPoint struct {
	StoreID   string   `json:"store_id"`
	StoreName string   `json:"store_name"`
	Units     float64  `json:"units"`
	Revenue   float64  `json:"revenue"`
	UnitPrice *float64 `json:"unit_price"`
	RefWavg   *float64 `json:"ref_wavg"`
	Index     *float64 `json:"index"`
	NPeers    int      `json:"n_peers"`
	RefSource string   `json:"ref_source"`
}

// Detail is the SKU side sheet: the scope row with every candidate
// (out-of-band and excluded ones flagged for the pin picker), the monthly
// trend for the year and the per-branch breakdown.
type Detail struct {
	SKU         SKURow                    `json:"sku"`
	Candidates  []Peer                    `json:"candidates"`
	Trend       []TrendPoint              `json:"trend"`
	Branches    []BranchPoint             `json:"branches"`
	Competitors map[string]CompetitorInfo `json:"competitors"`
	// CompetitorTrend is each candidate's monthly price per kg / L for the year,
	// read from the same source (branch or chain) as the candidates.
	CompetitorTrend map[string][]CompetitorMonth `json:"competitor_trend"`
}

// Detail evaluates one own SKU; ok is false when it has no sales in scope.
func (ds *Dataset) Detail(q Query, barcode string, opts Options) (Detail, bool) {
	it := ds.Items[barcode]
	if it == nil || !it.IsOwn {
		return Detail{}, false
	}
	months := ds.ScopeMonths(q)
	e := ds.newEvaluator(q, opts, months)
	a := e.ownScope()[barcode]
	if a == nil || a.units <= 0 {
		return Detail{}, false
	}
	d := Detail{SKU: e.evalSKU(it, a, true), Candidates: []Peer{}, Trend: []TrendPoint{}, Branches: []BranchPoint{},
		Competitors: map[string]CompetitorInfo{}, CompetitorTrend: map[string][]CompetitorMonth{}}
	p := e.packOf(it)
	if d.SKU.UnitPrice != nil {
		src := e.sa.chain
		if e.branchPeers() && d.SKU.RefSource == RefBranch {
			src = e.sa.store
		}
		d.Candidates = e.peers(it, p, src, true)
	}
	for _, list := range [][]Peer{d.SKU.Peers, d.Candidates} {
		for _, pr := range list {
			if _, ok := d.Competitors[pr.Barcode]; !ok {
				d.Competitors[pr.Barcode] = e.competitorInfo(pr.Barcode)
			}
		}
	}

	useStore := e.branchPeers() && d.SKU.RefSource == RefBranch
	yq := q
	yq.Month = 0
	for _, m := range ds.ScopeMonths(yq) {
		me := ds.newEvaluator(q, opts, []string{m})
		msrc := me.sa.chain
		if useStore {
			msrc = me.sa.store
		}
		for _, c := range d.Candidates {
			ca, ci := msrc[c.Barcode], ds.Items[c.Barcode]
			if ca == nil || ci == nil || ca.units <= 0 || ca.revenue <= 0 {
				continue
			}
			if cp := me.packOf(ci); cp.Qty > 0 {
				d.CompetitorTrend[c.Barcode] = append(d.CompetitorTrend[c.Barcode],
					CompetitorMonth{Month: m, UnitPrice: round2(ca.revenue / (ca.units * cp.Qty)), Units: ca.units})
			}
		}
		pt := TrendPoint{Month: m}
		if ma := me.ownScope()[barcode]; ma != nil && ma.units > 0 {
			r := me.evalSKU(it, ma, false)
			pt.Units, pt.UnitPrice, pt.RefWavg, pt.Index, pt.NPeers, pt.RefSource = r.Units, r.UnitPrice, r.RefWavg, r.Index, r.NPeers, r.RefSource
		}
		d.Trend = append(d.Trend, pt)
	}

	stores := map[string]bool{}
	if ca := e.sa.chain[barcode]; ca != nil {
		for s := range ca.stores {
			stores[s] = true
		}
	}
	for s := range stores {
		bq := q
		bq.Store = s
		be := ds.newEvaluator(bq, opts, months)
		ba := be.sa.store[barcode]
		if ba == nil || ba.units <= 0 {
			continue
		}
		r := be.evalSKU(it, ba, false)
		name := s
		if si := ds.Stores[s]; si != nil {
			name = si.Name
		}
		d.Branches = append(d.Branches, BranchPoint{StoreID: s, StoreName: name, Units: r.Units, Revenue: r.Revenue,
			UnitPrice: r.UnitPrice, RefWavg: r.RefWavg, Index: r.Index, NPeers: r.NPeers, RefSource: r.RefSource})
	}
	sort.Slice(d.Branches, func(i, j int) bool {
		if d.Branches[i].Revenue != d.Branches[j].Revenue {
			return d.Branches[i].Revenue > d.Branches[j].Revenue
		}
		return d.Branches[i].StoreID < d.Branches[j].StoreID
	})
	return d, true
}
