package unitindex

import (
	"math"
	"testing"
)

const (
	catDish   = "صابون سائل اطباق"
	catPowder = "مسحوق غسالات اطباق"
	chainFat  = "fathalla"
	storeA    = "fat_rehab_city"
	storeB    = "fat_nasr_city"
)

// sale builds one fact; price is the pack shelf price, revenue = price × units.
func sale(bc, name, cat, store, date string, own bool, units, price float64) Row {
	return Row{Barcode: bc, Name: name, Category: cat, Chain: chainFat, StoreID: store, StoreName: store,
		Date: date, IsOwn: own, Units: units, Revenue: price * units, UnitPrice: price}
}

func near(t *testing.T, label string, got *float64, want float64) {
	t.Helper()
	if got == nil {
		t.Fatalf("%s = nil, want %.2f", label, want)
	}
	if math.Abs(*got-want) > 0.011 {
		t.Fatalf("%s = %.4f, want %.2f", label, *got, want)
	}
}

func findSKU(t *testing.T, res Result, bc string) SKURow {
	t.Helper()
	for _, c := range res.Categories {
		for _, s := range c.SKUs {
			if s.Barcode == bc {
				return s
			}
		}
	}
	t.Fatalf("sku %s not in result", bc)
	return SKURow{}
}

func detailSKU(t *testing.T, ds *Dataset, q Query, bc string, opts Options) SKURow {
	t.Helper()
	d, ok := ds.Detail(q, bc, opts)
	if !ok {
		t.Fatalf("no detail for %s", bc)
	}
	return d.SKU
}

func baseRows() []Row {
	d := "2026-10-01"
	return []Row{
		// Feba 4 kg: 10 packs × 42.82 = 428.2 → 10.705 EGP/kg.
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeA, d, true, 10, 42.82),
		// Competitors 2–8 kg are in band; 1 kg (0.25×) and 9 kg (2.25×) are not.
		sale("c3kg", "بريل 3 كجم", catDish, storeA, d, false, 20, 36),    // 12.00/kg, vol 60
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 44),   // 11.00/kg, vol 40
		sale("c2l", "فيري 2 لتر", catDish, storeA, d, false, 5, 30),      // 15.00/L, vol 10
		sale("c8kg", "بريل 8 كجم", catDish, storeB, d, false, 2, 72),     // 9.00/kg, vol 16
		sale("c1kg", "اوكسي 1 كجم", catDish, storeA, d, false, 50, 12),   // out of band
		sale("c9kg", "بريل 9 كجم", catDish, storeA, d, false, 1, 90),     // out of band
		sale("cbig", "بريل 4.5 كجم", catDish, storeA, d, false, 1, 5000), // outlier price
		sale("own1", "فيبا 730 جم", catDish, storeA, d, true, 100, 9.5),
	}
}

func TestComputeChainIndexBandOutlierAndRefs(t *testing.T) {
	ds := Prepare(baseRows())
	q := Query{Chain: chainFat, Year: 2026, Month: 10}
	res := ds.Compute(q, Options{})
	sku := detailSKU(t, ds, q, "own4", Options{})
	if s := findSKU(t, res, "own4"); s.Index == nil || *s.Index != *sku.Index || s.Cheapest != "c8kg" {
		t.Fatalf("compute row and detail row disagree: %+v", s)
	}
	if sku.Status != StatusMatched {
		t.Fatalf("status = %s", sku.Status)
	}
	// Peers: c3kg, c4kg, c2l, c8kg (cbig is an outlier, c1kg/c9kg out of band).
	if sku.NPeers != 4 {
		t.Fatalf("n_peers = %d, want 4 (%+v)", sku.NPeers, sku.Peers)
	}
	for _, p := range sku.Peers {
		if p.Barcode == "c1kg" || p.Barcode == "c9kg" {
			t.Fatalf("out-of-band peer %s included", p.Barcode)
		}
		if p.Barcode == "cbig" && !p.Outlier {
			t.Fatalf("outlier not flagged")
		}
	}
	// wavg = (720+440+150+144) / (60+40+10+16) = 1454/126 = 11.5397
	near(t, "ref_wavg", sku.RefWavg, 11.54)
	// median of 12, 11, 15, 9 = 11.5
	near(t, "ref_median", sku.RefMedian, 11.5)
	near(t, "unit_price", sku.UnitPrice, 10.71)
	near(t, "index", sku.Index, 10.705/(1454.0/126)*100)
	if sku.Position != PosCheaper {
		t.Fatalf("position = %s", sku.Position)
	}
	if sku.LowCoverage {
		t.Fatalf("4 peers is not low coverage")
	}
	// Leader brand = بريل (720+144+90+5000 revenue) → ref over c3kg + c8kg.
	near(t, "ref_leader", sku.RefLeader, (720.0+144)/(60+16))
	if res.Competitors["c8kg"].Size != "8 كجم" {
		t.Fatalf("competitor dictionary = %+v", res.Competitors)
	}
}

func TestComputeKgVsLitreOnlyForLiquidsAndGels(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("ownp", "فيبا مسحوق غسالات اطباق 1 كجم", catPowder, storeA, d, true, 10, 50),
		sale("cpow", "فينيش مسحوق 1 كجم", catPowder, storeA, d, false, 10, 60),
		sale("cliq", "فينيش جل غسالات اطباق 1 لتر", catPowder, storeA, d, false, 10, 40),
	}
	q := Query{Chain: chainFat, Year: 2026, Month: 10}
	sku := detailSKU(t, Prepare(rows), q, "ownp", Options{})
	if sku.NPeers != 1 || sku.Peers[0].Barcode != "cpow" {
		t.Fatalf("powder must only compare with kg packs: %+v", sku.Peers)
	}

	liquid := []Row{
		sale("ownl", "فيبا 1 كجم", catDish, storeA, d, true, 10, 20),
		sale("cl1", "فيري 1 لتر", catDish, storeA, d, false, 10, 25),
	}
	if s := findSKU(t, Prepare(liquid).Compute(q, Options{}), "ownl"); s.NPeers != 1 {
		t.Fatalf("liquid kg must compare with L: %+v", s)
	}
}

func TestComputeBranchFallbackAndBranchOnly(t *testing.T) {
	ds := Prepare(baseRows())
	q := Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 10}
	rows := append(baseRows(), sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-10-01", true, 5, 40))
	ds = Prepare(rows)
	res := ds.Compute(q, Options{})
	sku := findSKU(t, res, "own4")
	if sku.RefSource != RefChain || !sku.Fallback || sku.NPeers != 4 {
		t.Fatalf("branch with 1 peer must fall back to chain: %+v", sku)
	}
	near(t, "branch unit price", sku.UnitPrice, 10)
	if res.KPIs.ChainFallback != 1 {
		t.Fatalf("chain fallback count = %d", res.KPIs.ChainFallback)
	}

	q.BranchOnly = true
	res = ds.Compute(q, Options{})
	sku = findSKU(t, res, "own4")
	if sku.RefSource != RefBranch || sku.NPeers != 1 || !sku.LowCoverage {
		t.Fatalf("branch-only must keep the single branch peer: %+v", sku)
	}
	near(t, "branch-only ref", sku.RefWavg, 9)
}

func TestComputePinsAndExclusions(t *testing.T) {
	ds := Prepare(baseRows())
	opts := Options{
		Pins:     map[string]map[string]bool{"own4": {"c1kg": true}},
		Excludes: map[string]map[string]bool{"own4": {"c2l": true}},
	}
	sku := detailSKU(t, ds, Query{Chain: chainFat, Year: 2026, Month: 10}, "own4", opts)
	var pinned, excluded bool
	for _, p := range sku.Peers {
		if p.Barcode == "c1kg" {
			pinned = p.Pinned && p.OutOfBand
		}
		if p.Barcode == "c2l" {
			excluded = true
		}
	}
	if !pinned || excluded || sku.NPeers != 4 {
		t.Fatalf("pin must enter (flagged out of band) and exclusion must leave: %+v", sku.Peers)
	}
}

func TestPrepareExclusionsAndDedupe(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("own4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 40),
		{Barcode: "own4", Name: "فيبا 4 كجم", Category: catDish, Chain: chainFat, StoreID: "fat_unallocated", Date: d, IsOwn: true, Units: 5, Revenue: 0, Unallocated: true},
		{Barcode: "c3kg", Name: "بريل 3 كجم", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, Units: 10, Revenue: 500, UnitPrice: 36},
		{Barcode: "c4kg", Name: "اوكسي 4 كجم", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, Units: 0, Revenue: 0},
		{Barcode: "c2kg", Name: "بريل 2 كجم", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, Units: 4, Revenue: 100, UnitPrice: 25, IngestedAt: "2026-11-01"},
		{Barcode: "c2kg", Name: "بريل 2 كجم", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, Units: 8, Revenue: 200, UnitPrice: 25, IngestedAt: "2026-11-05"},
	}
	ds := Prepare(rows)
	ex := ds.Exclusions
	if ex.Unallocated != 1 || ex.PriceMismatch != 1 || ex.NonPositive != 1 || ex.Duplicates != 1 || ex.Kept != 2 {
		t.Fatalf("exclusions = %+v", ex)
	}
	sku := detailSKU(t, ds, Query{Chain: chainFat, Year: 2026, Month: 10}, "own4", Options{})
	if sku.Units != 10 {
		t.Fatalf("unallocated units leaked: %v", sku.Units)
	}
	if len(sku.Peers) != 1 || sku.Peers[0].Units != 8 {
		t.Fatalf("duplicate must keep the latest ingestion: %+v", sku.Peers)
	}
}

func TestComputeAllMonthsSumsVolumes(t *testing.T) {
	rows := []Row{
		sale("own4", "فيبا 4 كجم", catDish, storeA, "2026-09-01", true, 10, 40),
		sale("own4", "فيبا 4 كجم", catDish, storeA, "2026-10-01", true, 30, 48),
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, "2026-09-01", false, 10, 44),
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, "2026-10-01", false, 10, 52),
	}
	ds := Prepare(rows)
	sku := findSKU(t, ds.Compute(Query{Chain: chainFat, Year: 2026}, Options{}), "own4")
	// own = (400 + 1440) / (40 + 120) kg = 11.5; ref = (440 + 520) / 80 = 12.
	near(t, "own all months", sku.UnitPrice, 11.5)
	near(t, "ref all months", sku.RefWavg, 12)
	near(t, "index all months", sku.Index, 11.5/12*100)

	oct := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	near(t, "oct index", oct.KPIs.Index, 12.0/13*100)
	near(t, "prev index", oct.KPIs.IndexPrev, 10.0/11*100)
	near(t, "delta", oct.KPIs.IndexDelta, 12.0/13*100-10.0/11*100)
	if oct.KPIs.PrevMonth != "2026-09" {
		t.Fatalf("prev month = %s", oct.KPIs.PrevMonth)
	}
}

func TestRollupRevenueWeightedMatchedOnly(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("a", "فيبا 4 كجم", catDish, storeA, d, true, 10, 40),         // 10/kg vs 12 → 83.33, rev 400
		sale("b", "فيبا 2 كجم", catDish, storeA, d, true, 30, 26.4),       // 13.2/kg vs 12 → 110, rev 792
		sale("x", "فيبا منظف بدون حجم", catDish, storeA, d, true, 99, 10), // no size: not matched
		sale("c", "بريل 3 كجم", catDish, storeA, d, false, 10, 36),
	}
	res := Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	k := res.KPIs
	if k.Matched != 2 || k.Sold != 3 || k.Cheaper != 1 || k.Dearer != 1 {
		t.Fatalf("kpis = %+v", k)
	}
	near(t, "weighted index", k.Index, (400*(10.0/12*100)+792*110)/1192)
	near(t, "coverage revenue pct", k.CoverageRevPct, 1192.0/(1192+990)*100)
	// Volume share: own kg 40 + 60 = 100, competitor 30.
	near(t, "volume share", k.VolumeShare, 100.0/130*100)
}

func TestComputeFiltersChangeKPIs(t *testing.T) {
	rows := append(baseRows(),
		sale("ownp", "فيبا مسحوق غسالات اطباق 1 كجم", catPowder, storeA, "2026-10-01", true, 10, 50),
		sale("cpow", "فينيش مسحوق 1 كجم", catPowder, storeA, "2026-10-01", false, 10, 60))
	ds := Prepare(rows)
	all := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	cat := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10, Category: catPowder}, Options{})
	search := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10, Search: "فيبا ٤"}, Options{})
	if all.KPIs.Sold != 3 || cat.KPIs.Sold != 1 || search.KPIs.Sold != 1 {
		t.Fatalf("sold all=%d cat=%d search=%d", all.KPIs.Sold, cat.KPIs.Sold, search.KPIs.Sold)
	}
	near(t, "category index", cat.KPIs.Index, 50.0/60*100)
	if len(cat.Categories) != 1 || cat.Categories[0].Category != catPowder {
		t.Fatalf("category filter = %+v", cat.Categories)
	}
}

func TestComputeBundlesGoToOffersMultipacksNormalized(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("single4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 171.28), // 42.82 EGP/kg
		sale("single2", "فيبا 2 كجم", catDish, storeA, d, true, 10, 90),
		{Barcode: "shrink6", Name: "عرض شرنك فيبا 4 كجم & فيبا 2 كجم - 2 مجموعة", ItemType: "عرض", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, IsOwn: true, Units: 10, Revenue: 224.4, UnitPrice: 22.44 * 10 / 10},
		{Barcode: "bundle", Name: "عرض شرنك فيبا 4 كجم & ماكسيل ماجيك 1 لتر ارضيات - 3 مجموعة", ItemType: "عرض", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, IsOwn: true, Units: 5, Revenue: 300, UnitPrice: 60},
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 176),
		sale("c6kg", "اوكسي 6 كجم", catDish, storeA, d, false, 10, 240),
	}
	rows[2].Revenue, rows[2].UnitPrice = 2244, 224.4
	res := Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	shrink := findSKU(t, res, "shrink6")
	if shrink.Status != StatusMatched || shrink.Qty != 6 || shrink.Kind != KindMultipack {
		t.Fatalf("shrink = %+v", shrink)
	}
	near(t, "shrink unit price", shrink.UnitPrice, 37.4)
	bundle := findSKU(t, res, "bundle")
	if bundle.Status != StatusBundle || bundle.Index != nil {
		t.Fatalf("bundle must stay out of the index: %+v", bundle)
	}
	var inOffers, bundleOffer bool
	for _, o := range res.Offers {
		if o.Barcode == "shrink6" {
			inOffers = o.InIndex
		}
		if o.Barcode == "bundle" {
			bundleOffer = !o.InIndex
		}
	}
	if !inOffers || !bundleOffer {
		t.Fatalf("offers = %+v", res.Offers)
	}
}

func TestPriceCheckDowngradesWrongOfferMultiplier(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("s730", "فيبا 730 جم", catDish, storeA, d, true, 100, 10),
		// «3*1» read as three packs, but sells at the single price → one pack.
		{Barcode: "o730", Name: "عرض فيبا 730 جم 3*1 روائح عادية - 4 مجموعة", ItemType: "عرض", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, IsOwn: true, Units: 10, Revenue: 100, UnitPrice: 10},
		{Barcode: "p730", Name: "عرض فيبا 730 جم 2*1 روائح خاصة", ItemType: "عرض", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, IsOwn: true, Units: 10, Revenue: 190, UnitPrice: 19},
	}
	ds := Prepare(rows)
	if c := ds.Items["o730"].Pack.Confidence; c != ConfReview {
		t.Fatalf("mismatched offer multiplier must go to review, got %s", c)
	}
	if p := ds.Items["p730"].Pack; p.Confidence != ConfMed || p.Multiplier != 2 {
		t.Fatalf("offer priced like two packs keeps its multiplier: %+v", p)
	}
}

func TestSiblingUnitInference(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("withunit", "فيبا 700 جم منظف متعدد الاغراض ليمون", catDish, storeA, d, true, 10, 20),
		sale("bare", "فيبا 700 منظف متعدد الاغراض لافندر", catDish, storeA, d, true, 10, 20),
		sale("orphan", "جنرال مطهر ارضيات 730 خصم 4ج", catDish, storeA, d, false, 10, 20),
	}
	ds := Prepare(rows)
	if p := ds.Items["bare"].Pack; p.Confidence != ConfMed || p.Qty != 0.7 || p.Unit != UnitKg {
		t.Fatalf("bare number must borrow the sibling unit: %+v", p)
	}
	if p := ds.Items["orphan"].Pack; p.Confidence != ConfReview {
		t.Fatalf("no sibling → review: %+v", p)
	}
}

func TestOverrideWins(t *testing.T) {
	ds := Prepare(baseRows())
	opts := Options{Overrides: map[string]Override{"own4": {Barcode: "own4", Qty: 2, Unit: UnitKg, Multiplier: 2}}}
	sku := findSKU(t, ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, opts), "own4")
	if sku.Confidence != ConfOverride || sku.Qty != 4 || sku.Size != "2 × 2 كجم" {
		t.Fatalf("override = %+v", sku)
	}
}

func TestLatestCompleteMonth(t *testing.T) {
	var rows []Row
	for i := 0; i < 10; i++ {
		bc := string(rune('a' + i))
		rows = append(rows, sale(bc, "فيبا 4 كجم", catDish, storeA, "2026-09-01", true, 1, 40))
		rows = append(rows, sale(bc, "فيبا 4 كجم", catDish, storeA, "2026-10-01", true, 1, 40))
	}
	rows = append(rows, sale("a", "فيبا 4 كجم", catDish, storeA, "2026-11-01", true, 1, 40))
	ds := Prepare(rows)
	if got := ds.LatestCompleteMonth(chainFat, "2026-12"); got != "2026-10" {
		t.Fatalf("partial November must be skipped, got %s", got)
	}
	if got := ds.LatestCompleteMonth(chainFat, "2026-11"); got != "2026-10" {
		t.Fatalf("current month is never complete, got %s", got)
	}
}

func TestDetailTrendAndBranches(t *testing.T) {
	rows := append(baseRows(),
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-10-01", true, 5, 40),
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeA, "2026-09-01", true, 5, 40),
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, "2026-09-01", false, 5, 44))
	ds := Prepare(rows)
	d, ok := ds.Detail(Query{Chain: chainFat, Year: 2026, Month: 10}, "own4", Options{})
	if !ok {
		t.Fatal("detail not found")
	}
	if len(d.Trend) != 2 || d.Trend[0].Month != "2026-09" || d.Trend[0].Index == nil {
		t.Fatalf("trend = %+v", d.Trend)
	}
	near(t, "sep index", d.Trend[0].Index, 10.0/11*100)
	if len(d.Branches) != 2 {
		t.Fatalf("branches = %+v", d.Branches)
	}
	var outOfBand bool
	for _, c := range d.Candidates {
		if c.Barcode == "c1kg" && c.OutOfBand {
			outOfBand = true
		}
	}
	if !outOfBand {
		t.Fatalf("candidates must list out-of-band SKUs for pinning: %+v", d.Candidates)
	}
	if _, ok := ds.Detail(Query{Chain: chainFat, Year: 2026, Month: 10}, "c3kg", Options{}); ok {
		t.Fatal("competitor barcode has no detail")
	}
}

func TestInversionFlag(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("s2", "فيبا 2 كجم", catDish, storeA, d, true, 10, 20), // 10/kg
		sale("s4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 48), // 12/kg — bigger and dearer
		sale("c3", "بريل 3 كجم", catDish, storeA, d, false, 10, 36),
	}
	sku := findSKU(t, Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{}), "s4")
	if sku.InversionVs != "s2" {
		t.Fatalf("inversion = %q", sku.InversionVs)
	}
}

func TestAllowedStoresRestrictsEveryScope(t *testing.T) {
	ds := Prepare(baseRows())
	q := Query{Chain: chainFat, Year: 2026, Month: 10, AllowedStores: map[string]bool{storeA: true}}
	sku := detailSKU(t, ds, q, "own4", Options{})
	for _, p := range sku.Peers {
		if p.Barcode == "c8kg" {
			t.Fatalf("peer from a store outside the allowed set: %+v", p)
		}
	}
	res := ds.Compute(q, Options{})
	for _, b := range res.Quality.Branches {
		if b.StoreID != storeA {
			t.Fatalf("branch outside the allowed set: %+v", b)
		}
	}
}
