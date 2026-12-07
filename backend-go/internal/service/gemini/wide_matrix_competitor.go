package gemini

import (
	"math"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// competitorLine is one competitor product (supplier x barcode) of one monthly sheet. Duplicate
// lines of the same product in the same sheet are folded into one line by summing their per-branch
// observations, so the per-branch record_id (…_<store>_<supplier>_<barcode>_<date>) never collides
// and no revenue is dropped by the ingestion dedupe.
type competitorLine struct {
	supplier string
	barcode  string
	sku      string
	category string
	named    []wideBranchObservation
	namedIdx map[string]int
	nNamed   map[string]int
	unalloc  *wideBranchObservation
	folded   int
}

// competitorLineSet collects the competitor lines of one sheet in first-seen order.
type competitorLineSet struct {
	byKey  map[string]*competitorLine
	order  []*competitorLine
	merged int
}

func newCompetitorLineSet() *competitorLineSet {
	return &competitorLineSet{byKey: map[string]*competitorLine{}}
}

// competitorLineKey is the natural key of a competitor line inside one month: TrimSpace(supplier)
// and the cleaned barcode, the same two parts the ingestion record_id uses.
func competitorLineKey(supplier, barcode string) string {
	bc := domain.CleanBarcode(barcode)
	if bc == "" {
		bc = strings.TrimSpace(barcode)
	}
	return strings.TrimSpace(supplier) + "\x00" + bc
}

func obsBranchKey(o wideBranchObservation) string {
	if o.branch.storeID != "" {
		return o.branch.storeID
	}
	return o.branch.rawBranchName
}

// wideObsUnitPrice mirrors the unit price rule of collectWideRowBranchObservations.
func wideObsUnitPrice(rev float64, qty int) float64 {
	priceQty := qty
	if priceQty == 0 && rev > 0 {
		priceQty = 1
	}
	if priceQty != 0 && rev != 0 {
		return math.Round((rev/float64(priceQty))*100) / 100
	}
	return 0
}

// add folds one sheet row of a competitor product into the set. The first non-empty SKU name and
// category win.
func (s *competitorLineSet) add(supplier, barcode, sku, category string, obs []wideBranchObservation) {
	key := competitorLineKey(supplier, barcode)
	ln := s.byKey[key]
	if ln == nil {
		ln = &competitorLine{
			supplier: supplier, barcode: barcode, sku: sku, category: category,
			namedIdx: map[string]int{}, nNamed: map[string]int{},
		}
		s.byKey[key] = ln
		s.order = append(s.order, ln)
	} else {
		ln.folded++
		s.merged++
		if strings.TrimSpace(ln.sku) == "" || ln.sku == ln.barcode {
			if strings.TrimSpace(sku) != "" && sku != barcode {
				ln.sku = sku
			}
		}
		if ln.category == "" || (ln.category == BlankWideMatrixCategory && category != "") {
			ln.category = category
		}
	}
	for _, o := range obs {
		if isUnallocatedBranchName(o.branch.rawBranchName) {
			if ln.unalloc == nil {
				c := o
				ln.unalloc = &c
			} else {
				ln.unalloc.rev += o.rev
				ln.unalloc.qty += o.qty
			}
			continue
		}
		k := obsBranchKey(o)
		if i, ok := ln.namedIdx[k]; ok {
			ln.named[i].rev += o.rev
			ln.named[i].qty += o.qty
			ln.nNamed[k]++
			continue
		}
		ln.namedIdx[k] = len(ln.named)
		ln.nNamed[k] = 1
		ln.named = append(ln.named, o)
	}
}

// allObs is the named observations followed by the unallocated one, with unit prices recomputed
// for branches that received several lines.
func (ln *competitorLine) allObs() []wideBranchObservation {
	out := make([]wideBranchObservation, 0, len(ln.named)+1)
	for _, o := range ln.named {
		if ln.nNamed[obsBranchKey(o)] > 1 {
			o.unitPrice = wideObsUnitPrice(o.rev, o.qty)
		}
		out = append(out, o)
	}
	if ln.unalloc != nil {
		out = append(out, *ln.unalloc)
	}
	return out
}

func round2(v float64) float64 { return math.Round(v*100) / 100 }

// inferWideRRP is the modal-price inference of the primary sheet (named branches only), with the
// rowTotalRev / rowTotalQty fallback.
func inferWideRRP(obs []wideBranchObservation, rowTotalRev float64, rowTotalQty int) float64 {
	priceFreq := make(map[float64]int)
	maxUnitPrice := 0.0
	for _, o := range obs {
		if isUnallocatedBranchName(o.branch.rawBranchName) || o.unitPrice <= 0 {
			continue
		}
		roundedHalf := math.Round(o.unitPrice*2) / 2
		priceFreq[roundedHalf]++
		if o.unitPrice > maxUnitPrice {
			maxUnitPrice = o.unitPrice
		}
	}
	inferredRRP := maxUnitPrice
	bestFreq := 0
	for pVal, freq := range priceFreq {
		if freq > bestFreq || (freq == bestFreq && pVal > inferredRRP) {
			bestFreq = freq
			inferredRRP = pVal
		}
	}
	if inferredRRP <= 0 && rowTotalQty > 0 {
		inferredRRP = math.Round((rowTotalRev/float64(rowTotalQty))*100) / 100
	}
	return inferredRRP
}

// emitCompetitorBranchRows turns the folded competitor lines of one sheet into branch-level
// NormalizedRecords (CompetitorScope "branch"): one row per named branch observation plus the
// unallocated gap row. It is the only place competitor rows are built, for the primary sheet and for
// every other sheet.
//
// Chain totals are preserved exactly: the cells kept by collectWideRowBranchObservations are the
// cells emitted, and the revenue rounded per branch is reconciled to round2(sum of the line) on the
// best-selling branch, so SUM(net_revenue) of a product equals the legacy chain row to the cent.
// RecommendedPrice is the chain-level reference price of the legacy row (the modal branch price on
// the primary sheet when useInferredRRP, else round2(revenue / units)).
func emitCompetitorBranchRows(s *competitorLineSet, out *[]domain.NormalizedRecord, date string, useInferredRRP bool) int {
	emitted := 0
	for _, ln := range s.order {
		emitted += ln.emit(out, date, useInferredRRP)
	}
	return emitted
}

func (ln *competitorLine) emit(out *[]domain.NormalizedRecord, date string, useInferredRRP bool) int {
	obs := ln.allObs()
	rowTotalRev, rowTotalQty := rowTotalsFromObservations(obs)
	rrp := 0.0
	if useInferredRRP {
		rrp = inferWideRRP(obs, rowTotalRev, rowTotalQty)
	}

	var namedRev float64
	var namedQty int
	top := -1
	bestRev := -1.0
	for i, o := range ln.named {
		namedRev += o.rev
		namedQty += o.qty
		if o.rev > bestRev {
			bestRev = o.rev
			top = i
		}
	}
	emitted := 0
	if len(ln.named) > 0 && (namedRev != 0 || namedQty != 0) {
		refPrice := rrp
		if refPrice <= 0 && namedRev != 0 {
			priceQty := namedQty
			if priceQty == 0 && namedRev > 0 {
				priceQty = 1
			}
			if priceQty != 0 {
				refPrice = round2(namedRev / float64(priceQty))
			}
		}
		revs := make([]float64, len(ln.named))
		sum := 0.0
		for i, o := range ln.named {
			revs[i] = round2(o.rev)
			sum += revs[i]
		}
		if gap := round2(round2(namedRev) - sum); gap != 0 && top >= 0 {
			revs[top] = round2(revs[top] + gap)
		}
		for i, o := range obs[:len(ln.named)] {
			unit := o.unitPrice
			if unit <= 0 {
				if o.qty != 0 {
					unit = round2(revs[i] / float64(o.qty))
				} else {
					unit = 0
				}
			}
			*out = append(*out, domain.NormalizedRecord{
				RawStoreName:     o.branch.displayName,
				ResolvedStoreID:  o.branch.storeID,
				Barcode:          ln.barcode,
				SKUName:          ln.sku,
				Category:         ln.category,
				Supplier:         ln.supplier,
				IsOwnBrand:       false,
				CompetitorScope:  domain.CompetitorScopeBranch,
				QuantitySold:     o.qty,
				NetRevenue:       revs[i],
				UnitPrice:        unit,
				RecommendedPrice: refPrice,
				TransactionDate:  date,
				DateFromFile:     date != "",
			})
			emitted++
		}
	}
	if ln.unalloc != nil {
		*out = append(*out, domain.NormalizedRecord{
			RawStoreName:     ln.unalloc.branch.displayName,
			ResolvedStoreID:  ln.unalloc.branch.storeID,
			Barcode:          ln.barcode,
			SKUName:          ln.sku,
			Category:         ln.category,
			Supplier:         ln.supplier,
			IsOwnBrand:       false,
			CompetitorScope:  domain.CompetitorScopeBranch,
			QuantitySold:     ln.unalloc.qty,
			NetRevenue:       ln.unalloc.rev,
			UnitPrice:        0,
			RecommendedPrice: rrp,
			TransactionDate:  date,
			DateFromFile:     date != "",
		})
		emitted++
	}
	return emitted
}
