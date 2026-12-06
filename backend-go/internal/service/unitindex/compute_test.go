package unitindex

import (
	"fmt"
	"math"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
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
		sale("c3kg", "بريل 3 كجم", catDish, storeA, d, false, 20, 36),   // 12.00/kg, vol 60
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 44),  // 11.00/kg, vol 40
		sale("c2l", "فيري 2 لتر", catDish, storeA, d, false, 5, 30),     // 15.00/L, vol 10
		sale("c8kg", "بريل 8 كجم", catDish, storeB, d, false, 2, 72),    // 9.00/kg, vol 16
		sale("c1kg", "اوكسي 1 كجم", catDish, storeA, d, false, 50, 12),  // out of band
		sale("c9kg", "بريل 9 كجم", catDish, storeA, d, false, 1, 90),    // out of band
		sale("cbig", "بريل 4.5 كجم", catDish, storeA, d, false, 1, 600), // 133/kg: beyond 6× the weighted median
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
	// Leader brand = بريل (720+144+90+600 revenue) → ref over c3kg + c8kg.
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

// Competitor sales are stored once per chain (on one branch), so a branch view compares the
// branch's own price with the chain's competitor reference and never reads competitor facts of the
// branch itself.
func TestComputeBranchViewUsesChainLevelCompetitors(t *testing.T) {
	rows := append(baseRows(), sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-10-01", true, 5, 40))
	ds := Prepare(rows)
	chain := findSKU(t, ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{}), "own4")

	for _, branchOnly := range []bool{false, true} {
		q := Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 10, BranchOnly: branchOnly}
		res := ds.Compute(q, Options{})
		sku := findSKU(t, res, "own4")
		if sku.RefSource != RefChain || sku.Fallback || sku.NPeers != chain.NPeers {
			t.Fatalf("branch view (branchOnly=%v) must use the chain's %d competitors: %+v", branchOnly, chain.NPeers, sku)
		}
		near(t, "branch own unit price", sku.UnitPrice, 10)
		near(t, "chain competitor reference", sku.RefWavg, *chain.RefWavg)
		if res.KPIs.ChainFallback != 0 {
			t.Fatalf("chain fallback count = %d, the chain reference is the rule now", res.KPIs.ChainFallback)
		}
		if !res.CompetitorChainOnly || res.CompetitorNoteAR != domain.CompetitorChainOnlyNoteAR {
			t.Fatalf("branch view must carry the chain-only note: %v %q", res.CompetitorChainOnly, res.CompetitorNoteAR)
		}
	}
	if res := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{}); res.CompetitorChainOnly || res.CompetitorNoteAR != "" {
		t.Fatalf("chain view carries no note: %+v", res.CompetitorNoteAR)
	}
}

func TestBranchViewHidesBranchLevelMarketShareAndCoverage(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("ownp", "فيبا مسحوق غسالات اطباق 1 كجم", catPowder, storeA, d, true, 10, 50),
		sale("ownp", "فيبا مسحوق غسالات اطباق 1 كجم", catPowder, storeB, d, true, 10, 50),
		// The competitor's sales sit on branch A only (how the wide-matrix parser stores them).
		sale("cpow", "فينيش مسحوق 1 كجم", catPowder, storeA, d, false, 30, 60),
	}
	ds := Prepare(rows)
	chain := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	if chain.KPIs.VolumeShare == nil {
		t.Fatalf("chain view keeps the volume share")
	}
	for _, store := range []string{storeA, storeB} {
		res := ds.Compute(Query{Chain: chainFat, Store: store, Year: 2026, Month: 10}, Options{})
		if res.KPIs.VolumeShare != nil || res.KPIs.CompetitorVolume != 0 {
			t.Fatalf("branch %s must not show a branch-level share: %+v", store, res.KPIs)
		}
		for _, c := range res.Categories {
			if c.KPIs.VolumeShare != nil || c.KPIs.CompetitorVolume != 0 {
				t.Fatalf("branch %s category share must be hidden: %+v", store, c.KPIs)
			}
		}
		// Branch B sold no competitor units, yet its peers come from the chain.
		if sku := findSKU(t, res, "ownp"); sku.NPeers != 1 || sku.RefSource != RefChain {
			t.Fatalf("branch %s sku = %+v", store, sku)
		}
		if res.Quality.CompetitorCounts == nil || len(res.Quality.Branches) != 2 {
			t.Fatalf("quality = %+v", res.Quality)
		}
		for _, b := range res.Quality.Branches {
			if b.OwnSKUs != 1 {
				t.Fatalf("branch coverage reports own sales only: %+v", b)
			}
		}
	}
}

func TestDetailBranchViewReadsChainCompetitors(t *testing.T) {
	rows := append(baseRows(), sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-10-01", true, 5, 40))
	ds := Prepare(rows)
	chainD, _ := ds.Detail(Query{Chain: chainFat, Year: 2026, Month: 10}, "own4", Options{})
	d, ok := ds.Detail(Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 10}, "own4", Options{})
	if !ok {
		t.Fatal("no detail")
	}
	if len(d.Candidates) != len(chainD.Candidates) || len(d.CompetitorTrend) != len(chainD.CompetitorTrend) {
		t.Fatalf("branch detail must list the chain's competitors: %d/%d vs %d/%d",
			len(d.Candidates), len(d.CompetitorTrend), len(chainD.Candidates), len(chainD.CompetitorTrend))
	}
	for _, b := range d.Branches {
		if b.RefSource != RefChain {
			t.Fatalf("branch point %s ref = %s", b.StoreID, b.RefSource)
		}
	}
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

func TestDetailCompetitorTrendLeavesGapsForMonthsWithoutSales(t *testing.T) {
	rows := append(baseRows(),
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeA, "2026-09-01", true, 5, 40),
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, "2026-09-01", false, 5, 48),
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeA, "2026-08-01", true, 5, 40))
	d, ok := Prepare(rows).Detail(Query{Chain: chainFat, Year: 2026, Month: 10}, "own4", Options{})
	if !ok {
		t.Fatal("detail not found")
	}
	series := d.CompetitorTrend["c4kg"]
	if len(series) != 2 || series[0].Month != "2026-09" || series[1].Month != "2026-10" {
		t.Fatalf("c4kg sold in September and October only (August is a gap), series = %+v", series)
	}
	if series[0].UnitPrice != 12 || series[0].Units != 5 || series[1].UnitPrice != 11 || series[1].Units != 10 {
		t.Fatalf("c4kg points = %+v, want 12 EGP/kg on 5 units then 11 on 10", series)
	}
	for bc, pts := range d.CompetitorTrend {
		for _, p := range pts {
			if p.UnitPrice <= 0 || p.Units <= 0 {
				t.Fatalf("%s has a zero point %+v: gaps must be missing months", bc, p)
			}
		}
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

func rawSale(bc, name, raw, cat, store, date string, own bool, units, price float64) Row {
	r := sale(bc, name, cat, store, date, own, units, price)
	r.RawName = raw
	return r
}

// Barcode 6223000239438 in the October 2026 serving view: sku_name is the
// 6 kg shrink offer, the retailer raw name describes one 3 kg unit.
func TestBestParsePrefersSkuNameOverRawName(t *testing.T) {
	d := "2026-10-01"
	const shrink = "عرض شرنك فيبا بلس 3كجم & فيبا 3كجم"
	const raw = "فيبا 3 كجم 1 روائح عاديه + 1 روائح خاصه"
	rows := []Row{
		rawSale("6223000239438", shrink, raw, catDish, storeA, d, true, 10, 295.08), // 49.18 EGP/kg at 6 kg
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 200),
		sale("c6kg", "اوكسي 6 كجم", catDish, storeA, d, false, 10, 300),
	}
	ds := Prepare(rows)
	p := ds.Items["6223000239438"].Pack
	if p.Qty != 6 || p.Unit != UnitKg || p.Kind != KindMultipack {
		t.Fatalf("shrink must read as 6 kg from sku_name: %+v", p)
	}
	res := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	sku := findSKU(t, res, "6223000239438")
	near(t, "unit price", sku.UnitPrice, 49.18)
	if sku.Index == nil || *sku.Index > 110 {
		t.Fatalf("index must not be inflated by the raw 3 kg reading: %v", sku.Index)
	}
}

func TestBestParseMarkerNameWinsEvenWhenUnreliable(t *testing.T) {
	it := &Item{Name: "عرض فيبا 4 كجم & فيبا 2 كجم", RawName: "فيبا 4 كجم", IsOwn: true, IsOffer: true}
	if p := bestParse(it); p.Qty != 6 {
		t.Fatalf("marked name total must win: %+v", p)
	}
	it = &Item{Name: "ثنائي ديتول 950 مل", RawName: "ديتول 950 مل", IsOwn: true}
	if p := bestParse(it); p.Qty != 1.9 {
		t.Fatalf("ثنائي name must win over the single-unit raw name: %+v", p)
	}
}

func TestBestParseFallsBackToRawOnlyWithoutSize(t *testing.T) {
	cases := []struct {
		name, nm, raw string
		want          float64
	}{
		{"name without size", "ديفا هند سوب (1 مضخة +1 غيار)", "ديفا هند سوب 500 مل", 0.5},
		{"name with plain size ignores raw", "فيبا 4 كجم", "فيبا 3 كجم", 4},
		{"size only in pump name", "ديفا هند سوب 400 مل (1 مضخة +1 غيار)", "ديفا هند سوب", 0.4},
	}
	for _, c := range cases {
		it := &Item{Name: c.nm, RawName: c.raw, IsOwn: true}
		if p := bestParse(it); p.Qty != c.want {
			t.Errorf("%s: qty = %v, want %v (%+v)", c.name, p.Qty, c.want, p)
		}
	}
	// No size anywhere → stays in the unread list, nothing is invented.
	ds := Prepare([]Row{
		rawSale("pump", "ديفا هند سوب (1 مضخة +1 غيار)", "ديفا هند سوب", catDish, storeA, "2026-10-01", true, 5, 30),
	})
	res := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	if s := findSKU(t, res, "pump"); s.Status != StatusNoSize {
		t.Fatalf("status = %s", s.Status)
	}
	if len(res.Quality.OwnIssues) != 1 || res.Quality.OwnIssues[0].Barcode != "pump" {
		t.Fatalf("unread sizes = %+v", res.Quality.OwnIssues)
	}
}

func TestDettolDuoPackIsOnePointNineLitres(t *testing.T) {
	d := "2026-10-01"
	ds := Prepare([]Row{
		sale("own", "ديتول مطهر عام 1.9 لتر", "مطهر عام", storeA, d, true, 10, 190),
		sale("duo", "ديتول مطهر عام 950 مل ثنائى", "مطهر عام", storeA, d, false, 10, 190),
	})
	p := ds.Items["duo"].Pack
	if p.Qty != 1.9 || p.Unit != UnitL || p.Multiplier != 2 {
		t.Fatalf("duo = %+v", p)
	}
	sku := findSKU(t, ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{}), "own")
	if sku.NPeers != 1 {
		t.Fatalf("the duo pack is a same-size peer: %+v", sku)
	}
	near(t, "index", sku.Index, 100)
}

func TestOutlierRuleKeepsBimodalTiersAndDropsExtremes(t *testing.T) {
	d := "2026-10-01"
	const cat = "مطهر عام"
	rows := []Row{
		sale("own1", "ديتول مطهر 1 لتر", cat, storeA, d, true, 10, 90),
		// Cheap cleaners: ~10 EGP/L, large unweighted count.
		sale("cheap1", "فلاش مطهر 1 لتر", cat, storeA, d, false, 100, 10),
		sale("cheap2", "جنرال مطهر 1 لتر", cat, storeA, d, false, 100, 11),
		sale("cheap3", "اوكسي مطهر 1 لتر", cat, storeA, d, false, 100, 12),
		sale("cheap4", "برسيل مطهر 1 لتر", cat, storeA, d, false, 100, 9),
		// Premium tier: ~8x the cheap tier with several members, so a plain
		// unweighted median/4 or /6 rule would drop the whole value tier.
		sale("dett1", "ديتول مطهر عام 1 لتر", cat, storeA, d, false, 80, 85),
		sale("dett2", "ديتول مطهر عام 1 لتر اخضر", cat, storeA, d, false, 80, 90),
		sale("dett3", "ديتول مطهر عام 1 لتر ازرق", cat, storeA, d, false, 80, 95),
		// A genuine data error: 100x the market, isolated.
		sale("bad", "منظف خطا 1 لتر", cat, storeA, d, false, 1, 1000),
	}
	ds := Prepare(rows)
	q := Query{Chain: chainFat, Year: 2026, Month: 10}
	sku := detailSKU(t, ds, q, "own1", Options{})
	flagged := map[string]bool{}
	for _, p := range sku.Peers {
		flagged[p.Barcode] = p.Outlier
	}
	for _, bc := range []string{"cheap1", "cheap2", "cheap3", "cheap4", "dett1", "dett2", "dett3"} {
		if flagged[bc] {
			t.Errorf("%s belongs to a price tier and must not be dropped", bc)
		}
	}
	if !flagged["bad"] {
		t.Errorf("isolated 100x price must be dropped: %+v", sku.Peers)
	}
	if sku.NPeers != 7 {
		t.Fatalf("n_peers = %d, want 7", sku.NPeers)
	}
	// wavg over both tiers: (1000+1100+1200+900 + 80*(85+90+95)) / (400+240)
	near(t, "ref_wavg", sku.RefWavg, (4200.0+21600)/640)

	res := ds.Compute(q, Options{})
	if res.Quality.OutlierSKUs != 1 || len(res.Quality.Outliers) != 1 || res.Quality.Outliers[0].Barcode != "bad" {
		t.Fatalf("data-quality outlier list = %+v", res.Quality)
	}
	if o := res.Quality.Outliers[0]; o.Rows != 1 || o.UnitPrice != 1000 || o.RefMedian <= 0 {
		t.Fatalf("outlier item = %+v", o)
	}
}

func TestOutlierUsesRevenueWeightedMedianAndSixFold(t *testing.T) {
	// Unweighted median is 10 (so 50/L sits at 5x, inside the old /4 ×4 rule's
	// reach once the median is low) but revenue is concentrated in the 40-50 tier.
	ps := []Peer{
		{Barcode: "a", UnitPrice: 8, Revenue: 10},
		{Barcode: "b", UnitPrice: 10, Revenue: 10},
		{Barcode: "c", UnitPrice: 12, Revenue: 10},
		{Barcode: "d", UnitPrice: 45, Revenue: 500},
		{Barcode: "e", UnitPrice: 50, Revenue: 500},
	}
	markOutliers(ps)
	for _, p := range ps {
		if p.Outlier {
			t.Fatalf("%s flagged although the weighted median is 45: %+v", p.Barcode, ps)
		}
	}
	if m := weightedMedian([]float64{8, 10, 12, 45, 50}, []float64{10, 10, 10, 500, 500}); m != 45 {
		t.Fatalf("weighted median = %v", m)
	}
	// 5x the median is kept, 7x isolated is dropped.
	ps = []Peer{
		{Barcode: "m1", UnitPrice: 10, Revenue: 100}, {Barcode: "m2", UnitPrice: 11, Revenue: 100},
		{Barcode: "x5", UnitPrice: 52, Revenue: 5}, {Barcode: "x7", UnitPrice: 400, Revenue: 5},
	}
	markOutliers(ps)
	if ps[2].Outlier || !ps[3].Outlier {
		t.Fatalf("5x must stay, isolated 40x must go: %+v", ps)
	}
}

func TestThirteenMixedBundlesStayOutOfTheIndex(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("single4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 171.28),
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 176),
	}
	for i := 0; i < 13; i++ {
		bc := fmt.Sprintf("mix%02d", i)
		rows = append(rows, Row{Barcode: bc, Name: "عرض شرنك فيبا 4 كجم & ماكسيل ماجيك 1 لتر ارضيات - 3 مجموعة", RawName: "فيبا 4 كجم",
			ItemType: "عرض", Category: catDish, Chain: chainFat, StoreID: storeA, Date: d, IsOwn: true, Units: 5, Revenue: 300, UnitPrice: 60})
	}
	res := Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	bundles := 0
	for _, s := range res.Categories[0].SKUs {
		if s.Status == StatusBundle {
			bundles++
			if s.Index != nil {
				t.Fatalf("bundle %s has an index", s.Barcode)
			}
		}
	}
	if bundles != 13 || res.KPIs.Matched != 1 || res.KPIs.Sold != 14 {
		t.Fatalf("bundles=%d matched=%d sold=%d", bundles, res.KPIs.Matched, res.KPIs.Sold)
	}
	inOffers := 0
	for _, o := range res.Offers {
		if !o.InIndex && o.Kind == KindBundle {
			inOffers++
		}
	}
	if inOffers != 13 {
		t.Fatalf("bundles in the offers list = %d", inOffers)
	}
	near(t, "headline index covers the single only", res.KPIs.Index, 42.82/(176.0/4)*100)
}

func TestDefaultPeriodIsLatestCompleteMonthOctober(t *testing.T) {
	var rows []Row
	for i := 0; i < 20; i++ {
		bc := fmt.Sprintf("s%02d", i)
		for _, m := range []string{"2026-09-01", "2026-10-01"} {
			rows = append(rows, sale(bc, "فيبا 4 كجم", catDish, storeA, m, true, 1, 40))
		}
	}
	rows = append(rows, sale("s00", "فيبا 4 كجم", catDish, storeA, "2026-11-02", true, 1, 40))
	ds := Prepare(rows)
	if got := ds.LatestCompleteMonth(chainFat, "2026-12"); got != "2026-10" {
		t.Fatalf("default period on 2026-12-04 = %s, want 2026-10", got)
	}
}

// Offers tab: the Feba shrink was labelled «عبوة واحدة» (single) at 98.37 EGP/kg
// because the raw name won; it must be a same-item 6 kg multipack in the index.
func TestOffersTabClassifiesFebaShrinkAsMultipack(t *testing.T) {
	d := "2026-10-01"
	const name = "عرض شرنك فيبا بلس + 3 كجم & فيبا 3 كجم - 3 مجموعه"
	const raw = "فيبا 3 كجم 1 روائح عاديه + 1 روائح خاصه"
	rows := []Row{
		sale("single4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 171.28), // 42.82 EGP/kg
		{Barcode: "6223000239438", Name: name, RawName: raw, ItemType: "عرض", Category: catDish, Chain: chainFat,
			StoreID: storeA, Date: d, IsOwn: true, Units: 10, Revenue: 2951, UnitPrice: 295.1},
		sale("c4kg", "اوكسي 4 كجم", catDish, storeA, d, false, 10, 176),
		sale("c6kg", "اوكسي 6 كجم", catDish, storeA, d, false, 10, 270),
	}
	ds := Prepare(rows)
	if p := ds.Items["6223000239438"].Pack; p.Qty != 6 || p.Unit != UnitKg {
		t.Fatalf("pack = %+v, want 6 kg", p)
	}
	res := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	var o *OfferRow
	for i := range res.Offers {
		if res.Offers[i].Barcode == "6223000239438" {
			o = &res.Offers[i]
		}
	}
	if o == nil {
		t.Fatalf("shrink missing from the offers tab: %+v", res.Offers)
	}
	if o.Kind != KindMultipack || o.Size != "3 كجم + 3 كجم" || !o.InIndex {
		t.Fatalf("offer = %+v, want a 6 kg multipack in the index", *o)
	}
	near(t, "unit price", o.UnitPrice, 49.18)
	near(t, "single feba 4 kg", findSKU(t, res, "single4").UnitPrice, 42.82)
}

func TestPriceLadderOrdersByUnitPriceAndFlagsInversions(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{
		sale("s2", "فيبا 2 كجم", catDish, storeA, d, true, 10, 20),  // 10/kg
		sale("s4", "فيبا 4 كجم", catDish, storeA, d, true, 10, 48),  // 12/kg: bigger and dearer
		sale("c3", "بريل 3 كجم", catDish, storeA, d, false, 10, 33), // 11/kg
		sale("c6", "بريل 6 كجم", catDish, storeA, d, false, 10, 54), // 9/kg: cheaper per kg, no inversion
		sale("c1", "بريل 1 كجم", catDish, storeA, d, false, 10, 12), // 12/kg: the smallest and dearest, no inversion
	}
	res := Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	if len(res.Categories) != 1 {
		t.Fatalf("categories = %d", len(res.Categories))
	}
	ladder := res.Categories[0].Ladder
	var order []string
	byBC := map[string]LadderRow{}
	for _, r := range ladder {
		order = append(order, r.Barcode)
		byBC[r.Barcode] = r
	}
	want := []string{"c6", "s2", "c3", "c1", "s4"}
	if fmt.Sprint(order) != fmt.Sprint(want) {
		t.Fatalf("ladder order = %v, want %v (cheapest per kg first)", order, want)
	}
	if !byBC["s2"].IsOwn || byBC["c3"].IsOwn {
		t.Fatalf("own flags wrong: %+v", ladder)
	}
	if byBC["s4"].InversionVs != "s2" {
		t.Fatalf("Adeco 4 kg costs more per kg than 2 kg: %+v", byBC["s4"])
	}
	for _, bc := range []string{"c1", "c6", "c3", "s2"} {
		if byBC[bc].InversionVs != "" {
			t.Fatalf("%s must not be flagged: %+v", bc, byBC[bc])
		}
	}
	c6 := byBC["c6"].UnitPrice
	near(t, "c6 unit price", &c6, 9)
}

func TestPriceLadderFlagsCompetitorInversionAndCapsRows(t *testing.T) {
	d := "2026-10-01"
	rows := []Row{sale("own", "فيبا 4 كجم", catDish, storeA, d, true, 10, 48)}
	rows = append(rows,
		sale("b2", "بريل 2 كجم", catDish, storeA, d, false, 10, 20), // 10/kg
		sale("b5", "بريل 5 كجم", catDish, storeA, d, false, 10, 75), // 15/kg: inversion vs b2
	)
	for i := 0; i < 40; i++ {
		rows = append(rows, sale(fmt.Sprintf("x%02d", i), fmt.Sprintf("منتج %c%c 3 كجم", rune('a'+i/26), rune('a'+i%26)), catDish, storeA, d, false, 1, 30))
	}
	res := Prepare(rows).Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	ladder := res.Categories[0].Ladder
	own, comps := 0, 0
	for _, r := range ladder {
		if r.IsOwn {
			own++
		} else {
			comps++
		}
		if r.Barcode == "b5" && r.InversionVs != "b2" {
			t.Fatalf("competitor inversion not flagged: %+v", r)
		}
	}
	if own != 1 || comps != ladderCompetitors {
		t.Fatalf("own=%d competitors=%d, want 1 and the %d best sellers", own, comps, ladderCompetitors)
	}
}
