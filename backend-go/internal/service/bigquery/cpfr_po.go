package bigquery

import (
	"math"
	"sort"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// cpfrKeySupply is the net Sell-In cases per SKU × region key and month, up to end.
func cpfrKeySupply(snap *cpfrSnapshot, base []int, classes []rowClass, end cpfrYM) map[string]map[cpfrYM]float64 {
	out := map[string]map[cpfrYM]float64{}
	for _, i := range base {
		r := &snap.sellIn[i]
		if end.before(r.ym) {
			continue
		}
		key := r.product + "|" + r.region
		if out[key] == nil {
			out[key] = map[cpfrYM]float64{}
		}
		out[key][r.ym] += classSign(classes[i]) * math.Abs(r.rec.NetQtyCases)
	}
	return out
}

// cpfrFamilyRegionSupply sums each family's positive monthly net supply up to end, for every
// region and for the regions matching regionF.
func cpfrFamilyRegionSupply(snap *cpfrSnapshot, base []int, classes []rowClass, end cpfrYM, regionF string) (map[string]float64, map[string]float64) {
	keyFam, keyRegion := map[string]string{}, map[string]string{}
	for _, i := range base {
		r := &snap.sellIn[i]
		key := r.product + "|" + r.region
		keyFam[key] = r.famKey
		keyRegion[key] = r.region
	}
	all, region := map[string]float64{}, map[string]float64{}
	for key, byYM := range cpfrKeySupply(snap, base, classes, end) {
		for _, q := range byYM {
			if q <= 0 {
				continue
			}
			all[keyFam[key]] += q
			if cpfrRegionMatches(keyRegion[key], regionF) {
				region[keyFam[key]] += q
			}
		}
	}
	return all, region
}

type cpfrPOAcc struct {
	key, product, region, fam                  string
	rec                                        domain.SellInRecord
	brand, sector, rep                         string
	upc                                        int
	supply                                     map[cpfrYM]float64 // net cases per month, every chain
	mSupply                                    map[cpfrYM]float64 // net cases per month, chain-months with Cashier
	siCases, siEGP, siUnits, siGrossIncl, tons float64
	retC, retEGP                               float64
	matchedC, matchedEGP, pendingC, pendingEGP float64
	derived                                    bool
	chain                                      string             // chain of the first row (price weight fallback)
	chainCases                                 map[string]float64 // net cases of the year per chain (price weights)
}

// cpfrCartonPrices are carton prices of a PO row: the invoice price excl. / incl. VAT (what the PO and
// the stock are worth in cash) and the retailer's net carton cost incl. VAT after the off-invoice
// rebate (FactoryCartonCost).
type cpfrCartonPrices struct{ excl, incl, netIncl float64 }

// cpfrChainCartonPrices prices one SKU carton under one chain's terms (saved profile, else defaults):
// the official carton price (else K × pieces per carton) less the chain's invoice discount; the
// master invoice price only when there is no list price; the actual case price as the last resort.
func cpfrChainCartonPrices(rec domain.SellInRecord, upc int, prof domain.ChainDiscountProfile, hasProf bool, actualCasePrice float64) cpfrCartonPrices {
	terms := chainCostTermsOf(prof, hasProf, domain.ProductMasterItem{}, false)
	vatFactor := 1.0 + terms.VATRate
	official := rec.OfficialCartonExclVATEGP
	if official <= 0 && rec.OfficialUnitExclVATEGP > 0 && upc > 0 {
		official = rec.OfficialUnitExclVATEGP * float64(upc)
	}
	var p cpfrCartonPrices
	switch {
	case official > 0:
		p.excl = terms.InvoiceUnitPriceExclVAT(official)
	case rec.NetCartonInvoiceCostEGP > 0:
		p.excl = rec.NetCartonInvoiceCostEGP / vatFactor
	default:
		p.excl = actualCasePrice
	}
	p.incl = p.excl * vatFactor
	p.netIncl = terms.NetFromInvoiceExclVAT(p.excl) * vatFactor
	return p
}

// cartonPrices weights each chain's carton prices by its net cases of the year, so an all-chains row
// prices every chain's share with that chain's own terms (one chain: exactly its prices).
func (a *cpfrPOAcc) cartonPrices(profs map[string]domain.ChainDiscountProfile, upc int, actualCasePrice float64) cpfrCartonPrices {
	chains := make([]string, 0, len(a.chainCases))
	for ch, q := range a.chainCases {
		if q > 0 {
			chains = append(chains, ch)
		}
	}
	if len(chains) <= 1 {
		ch := a.chain
		if len(chains) == 1 {
			ch = chains[0]
		}
		p, ok := profs[ch]
		return cpfrChainCartonPrices(a.rec, upc, p, ok, actualCasePrice)
	}
	sort.Strings(chains)
	var out cpfrCartonPrices
	var total float64
	for _, ch := range chains {
		w := a.chainCases[ch]
		p, ok := profs[ch]
		cp := cpfrChainCartonPrices(a.rec, upc, p, ok, actualCasePrice)
		out.excl += w * cp.excl
		out.incl += w * cp.incl
		out.netIncl += w * cp.netIncl
		total += w
	}
	out.excl, out.incl, out.netIncl = out.excl/total, out.incl/total, out.netIncl/total
	return out
}

// buildCPFRPOItems computes the SKU × region stock and suggested PO.
//
// Cashier Sell-Out is recorded per product family, not per SKU or region, so each family's
// Sell-Out (matched months up to the end of the period) is split once across every SKU × region
// row of that family by its share of the family's matched net supply; the split rows add back up
// to the family's actual Sell-Out. Stock = matched net supply − allocated Sell-Out (all years up
// to the end of the period). The daily rate uses the last three matched months of the year.
//
// Matching is per chain and month (soCM marks chain-months with Cashier): supply counts only where
// its own chain has Cashier that month, and soFam holds only Cashier from chain-months with Sell-In.
func buildCPFRPOItems(snap *cpfrSnapshot, base []int, classes []rowClass, soFam map[cpfrFamYM]*cpfrSellOutAcc,
	soCM map[cpfrChainYM]bool, year int, end cpfrYM, regionF string, lead, safety int, hide bool,
	profs map[string]domain.ChainDiscountProfile, notes *cpfrNoteSet) []domain.SKUBranchInventoryItem {

	matchedYM := map[cpfrYM]bool{}
	for _, i := range base {
		r := &snap.sellIn[i]
		if soCM[cpfrChainYM{r.chainKey, r.ym}] {
			matchedYM[r.ym] = true
		}
	}
	matched := func(ym cpfrYM) bool { return matchedYM[ym] }

	accs := map[string]*cpfrPOAcc{}
	var order []string
	for _, i := range base {
		r := &snap.sellIn[i]
		if end.before(r.ym) {
			continue
		}
		key := r.product + "|" + r.region
		a := accs[key]
		if a == nil {
			a = &cpfrPOAcc{key: key, product: r.product, region: r.region, fam: r.famKey, rec: r.rec, brand: r.brand, sector: r.sector,
				upc: r.upc, supply: map[cpfrYM]float64{}, mSupply: map[cpfrYM]float64{}, chain: r.chain, chainCases: map[string]float64{}}
			accs[key] = a
			order = append(order, key)
		}
		if a.rec.ItemCode == "" && r.rec.ItemCode != "" {
			a.rec = r.rec
		}
		if a.upc <= 0 && r.upc > 0 {
			a.upc = r.upc
		}
		if rep := r.rec.SalesRep; rep != "" {
			a.rep = rep
		}
		cls := classes[i]
		s := classSign(cls)
		v, q := math.Abs(r.rec.NetValueEGP), math.Abs(r.rec.NetQtyCases)
		rowMatched := soCM[cpfrChainYM{r.chainKey, r.ym}]
		a.supply[r.ym] += s * q
		if rowMatched {
			a.mSupply[r.ym] += s * q
		}
		a.derived = a.derived || r.derived
		if r.ym.year != year {
			continue
		}
		a.siCases += s * q
		a.chainCases[r.chain] += s * q
		a.siEGP += s * v
		a.siUnits += s * math.Abs(float64(r.rec.TotalUnitsSupplied))
		a.siGrossIncl += s * math.Abs(r.rec.GrossValueInclVATEGP)
		a.tons += r.rec.WeightTons
		if cls == classReturn {
			a.retC += q
			a.retEGP += v
		}
		if rowMatched {
			a.matchedC += s * q
			a.matchedEGP += s * v
		} else {
			a.pendingC += s * q
			a.pendingEGP += s * v
		}
	}
	sort.Strings(order)

	// Matched months: every one up to end (stock), those of the year (display), the last three
	// of the year (daily rate).
	var allMatched, yearMatched []cpfrYM
	seen := map[cpfrYM]bool{}
	for _, a := range accs {
		for ym := range a.supply {
			if !seen[ym] && matched(ym) {
				seen[ym] = true
				allMatched = append(allMatched, ym)
			}
		}
	}
	sort.Slice(allMatched, func(i, j int) bool { return allMatched[i].before(allMatched[j]) })
	for _, ym := range allMatched {
		if ym.year == year {
			yearMatched = append(yearMatched, ym)
		}
	}
	rateMonths := yearMatched
	if len(rateMonths) > 3 {
		rateMonths = rateMonths[len(rateMonths)-3:]
	}
	rateDays := 0.0
	for _, ym := range rateMonths {
		rateDays += float64(daysInMonth(ym.year, ym.month))
	}

	keyMatchedSupply := map[string]float64{}
	famMatchedSupply := map[string]float64{}
	famRows := map[string]int{}
	for _, key := range order {
		a := accs[key]
		for _, ym := range allMatched {
			if q := a.mSupply[ym]; q != 0 {
				keyMatchedSupply[key] += q
			}
		}
		if keyMatchedSupply[key] > 0 {
			famMatchedSupply[a.fam] += keyMatchedSupply[key]
			famRows[a.fam]++
		}
	}
	famSOAll := map[string]*cpfrSellOutAcc{}
	famSOYear := map[string]*cpfrSellOutAcc{}
	famSORate := map[string]*cpfrSellOutAcc{}
	addTo := func(m map[string]*cpfrSellOutAcc, fam string, so *cpfrSellOutAcc) {
		if m[fam] == nil {
			m[fam] = &cpfrSellOutAcc{}
		}
		m[fam].addScaled(so, 1)
	}
	inRate := map[cpfrYM]bool{}
	for _, ym := range rateMonths {
		inRate[ym] = true
	}
	for fk, so := range soFam {
		if !matched(fk.ym) || end.before(fk.ym) {
			continue
		}
		addTo(famSOAll, fk.fam, so)
		if fk.ym.year == year {
			addTo(famSOYear, fk.fam, so)
		}
		if inRate[fk.ym] {
			addTo(famSORate, fk.fam, so)
		}
	}

	overstockDOI := float64(cpfrOverstockDOI(lead, safety))
	cover := float64(lead + safety)

	out := make([]domain.SKUBranchInventoryItem, 0, len(order))
	splitAny := false
	for _, key := range order {
		a := accs[key]
		if !cpfrRegionMatches(a.region, regionF) {
			continue
		}
		if a.siCases <= 0 && keyMatchedSupply[key] <= 0 {
			continue
		}
		share := 0.0
		if fs := famMatchedSupply[a.fam]; fs > 0 && keyMatchedSupply[key] > 0 {
			share = keyMatchedSupply[key] / fs
		}
		if share > 0 && share < 0.9999 && famSOAll[a.fam].has() {
			splitAny = true
		}
		var soAll, soYear, soRate cpfrSellOutAcc
		if f := famSOAll[a.fam]; f != nil && share > 0 {
			soAll.addScaled(f, share)
		}
		if f := famSOYear[a.fam]; f != nil && share > 0 {
			soYear.addScaled(f, share)
		}
		if f := famSORate[a.fam]; f != nil && share > 0 {
			soRate.addScaled(f, share)
		}

		stock := keyMatchedSupply[key] - soAll.cases
		adr := 0.0
		if rateDays > 0 {
			adr = soRate.cases / rateDays
		}

		upc := a.upc
		upcGuessed := false
		if upc <= 0 {
			upc = cpfrGuessedUnitsPerCarton
			upcGuessed = true
		}
		actualCasePrice := 0.0
		if a.siCases > 0 && a.siEGP > 0 {
			actualCasePrice = a.siEGP / a.siCases
		}
		// priceExcl is the invoice price per carton (what the PO and the stock are worth in cash);
		// the off-invoice rebate only lowers the retailer's net cost (FactoryCartonCost).
		prices := a.cartonPrices(profs, a.upc, actualCasePrice)
		priceExcl, priceIncl, netCartonCostIncl := prices.excl, prices.incl, prices.netIncl
		caseTons := 0.0
		if a.siCases > 0 && a.tons > 0 {
			caseTons = a.tons / a.siCases
		}

		it := domain.SKUBranchInventoryItem{
			ProductKey: a.product, ItemCode: a.rec.ItemCode, Barcode: a.rec.Barcode, UnitsPerCarton: upc,
			ItemType: a.rec.PromotionType, DepartmentAr: a.rec.DepartmentAr,
			OfficialCartonExclVATEGP: round2(a.rec.OfficialCartonExclVATEGP), OfficialCartonInclVATEGP: round2(a.rec.OfficialCartonInclVATEGP),
			OfficialUnitInclVATEGP: round2(a.rec.OfficialUnitInclVATEGP),
			SKUName:                a.rec.ItemName, Brand: a.brand, Sector: a.sector, SectorLabel: CPFRSectorLabel(a.sector), SubCategory: a.rec.SubCategory,
			RegionCode: a.region, RegionLabel: CPFRRegionLabel(a.region), Governorate: CPFRRegionLabel(a.region), SalesRep: a.rep,
			SellInCases: round2(a.siCases), SellInUnits: int(math.Round(a.siUnits)), SellInValueEGP: round2(a.siEGP),
			SellInGrossInclVATEGP: round2(a.siGrossIncl),
			MatchedSellInCases:    round2(a.matchedC), MatchedSellInValueEGP: round2(a.matchedEGP),
			PendingSellInCases: round2(a.pendingC), PendingSellInValueEGP: round2(a.pendingEGP),
			SellOutUnits: int(math.Round(soYear.units)), SellOutEstCases: round2(soYear.cases), SellOutValueEGP: round2(soYear.revenue),
			SellOutMissingCostValueEGP: round2(soYear.missingRev), FactoryCostMissing: soYear.has() && soYear.revWithCost <= 0,
			ReturnCases: round2(a.retC), ReturnValueEGP: round2(a.retEGP),
			EstimatedStockCases: round2(math.Max(0, stock)), EstimatedStockUnits: int(math.Round(math.Max(0, stock) * float64(upc))),
			EstimatedStockValueEGP: round2(math.Max(0, stock) * priceExcl),
			MatchedRemainingCases:  round2(stock), MatchedRemainingValueEGP: round2(stock * priceExcl),
			DailyRunRateCases: round2(adr), CasePriceEGP: round2(priceExcl), WeightTons: round2(a.tons),
			Oversold: stock < -0.5,
		}
		if soYear.cases > 0 && a.matchedC > 0 {
			it.SellThroughPct = round2(soYear.cases / a.matchedC * 100)
			it.SellThroughDefined = true
		}
		if soYear.has() && soYear.units > 0 {
			it.AvgRetailPOSPriceEGP = round2(soYear.revenue / soYear.units)
		}
		if !hide {
			it.FactoryCartonCost = round2(netCartonCostIncl)
			it.SellOutFactoryCostEGP = round2(soYear.costIncl)
			if soYear.revWithCost > 0 {
				it.ChainGrossMarginEGP = round2(soYear.revWithCost - soYear.costExcl)
				it.RetailerMarginPct = round2((soYear.revWithCost - soYear.costExcl) / soYear.revWithCost * 100)
			}
		} else {
			it.SalesRep = ""
		}

		switch {
		case adr <= 0:
			it.StockStatus, it.StockStatusAr = "no_sales", "مفيش مبيعات كاشير"
		case stock <= 0:
			it.StockStatus, it.StockStatusAr = "urgent_replenishment", "نفاد"
			it.DaysOfInventory, it.DOIDefined = 0, true
		default:
			doi := stock / adr
			it.DaysOfInventory, it.DOIDefined = round2(doi), true
			switch {
			case doi <= cover:
				it.StockStatus, it.StockStatusAr = "urgent_replenishment", "نفاد قريب"
			case doi > overstockDOI:
				it.StockStatus, it.StockStatusAr = "overstock", "تكدس"
			default:
				it.StockStatus, it.StockStatusAr = "optimal", "رصيد آمن"
			}
		}
		if it.StockStatus == "urgent_replenishment" || it.StockStatus == "optimal" {
			need := cover*adr - math.Max(0, stock)
			if need > 0 {
				it.SuggestedPOCases = int(math.Ceil(need - 1e-9))
			}
		}
		it.SuggestedPOValueEGP = round2(float64(it.SuggestedPOCases) * priceExcl)
		it.SuggestedPOGrossInclVATEGP = round2(float64(it.SuggestedPOCases) * priceIncl)
		it.SuggestedPOTons = round2(float64(it.SuggestedPOCases) * caseTons)

		switch {
		case a.derived:
			it.Estimated, it.EstimateReason = true, "التوريد متقدَّر من مبيعات الكاشير"
		case soAll.seed:
			it.Estimated, it.EstimateReason = true, "مبيعات كاشير تجريبية"
		case soAll.upcGuessed || upcGuessed:
			it.Estimated, it.EstimateReason = true, "عدد القطع في الكرتونة مش معروف (اتحسب 12)"
		case priceExcl <= 0 && it.SuggestedPOCases > 0:
			it.Estimated, it.EstimateReason = true, "مفيش سعر كرتونة لحساب قيمة الأمر"
		}
		out = append(out, it)
	}
	if splitAny {
		notes.add(cpfrNoteAllocated)
	}

	rank := map[string]int{"urgent_replenishment": 0, "optimal": 1, "overstock": 2, "no_sales": 3}
	sort.SliceStable(out, func(i, j int) bool {
		if rank[out[i].StockStatus] != rank[out[j].StockStatus] {
			return rank[out[i].StockStatus] < rank[out[j].StockStatus]
		}
		if out[i].SuggestedPOValueEGP != out[j].SuggestedPOValueEGP {
			return out[i].SuggestedPOValueEGP > out[j].SuggestedPOValueEGP
		}
		if out[i].SKUName != out[j].SKUName {
			return out[i].SKUName < out[j].SKUName
		}
		return out[i].RegionCode < out[j].RegionCode
	})
	return out
}

// cpfrChainBreakdown splits the period across chains under every filter except the chain pick
// (the role scope still applies). Sell-through per chain uses only that chain's matched months.
func cpfrChainBreakdown(snap *cpfrSnapshot, classes []rowClass, scopeOK func(string) bool,
	siRowOK func(*cpfrSellInRow) bool, soRowOK func(*cpfrSellOutRow) bool, inPeriod func(cpfrYM) bool,
	regionF, selectedKey string) []domain.CPFRChainBreakdownItem {

	type acc struct {
		chain          string
		siNet, siCases float64
		so, soCases    float64
		hasSO          bool
		siYM           map[cpfrYM]float64 // net cases
		soYM           map[cpfrYM]float64 // cases
		soYMHas        map[cpfrYM]bool
	}
	byKey := map[string]*acc{}
	get := func(key, chain string) *acc {
		a := byKey[key]
		if a == nil {
			a = &acc{chain: chain, siYM: map[cpfrYM]float64{}, soYM: map[cpfrYM]float64{}, soYMHas: map[cpfrYM]bool{}}
			byKey[key] = a
		}
		return a
	}
	for i := range snap.sellIn {
		r := &snap.sellIn[i]
		if !inPeriod(r.ym) || !scopeOK(r.chainKey) || !cpfrRegionMatches(r.region, regionF) || !siRowOK(r) {
			continue
		}
		a := get(r.chainKey, r.chain)
		s := classSign(classes[i])
		a.siNet += s * math.Abs(r.rec.NetValueEGP)
		a.siYM[r.ym] += s * math.Abs(r.rec.NetQtyCases)
	}
	if regionF == "" {
		for i := range snap.sellOut {
			r := &snap.sellOut[i]
			if !inPeriod(r.ym) || !scopeOK(r.chainKey) || !soRowOK(r) || !(r.units > 0 || r.revenue > 0) {
				continue
			}
			a := get(r.chainKey, r.chain)
			a.hasSO = true
			a.so += r.revenue
			a.soYM[r.ym] += r.cases
			a.soYMHas[r.ym] = true
		}
	}
	var totSI, totSO float64
	for _, a := range byKey {
		totSI += a.siNet
		totSO += a.so
	}
	out := make([]domain.CPFRChainBreakdownItem, 0, len(byKey))
	for key, a := range byKey {
		it := domain.CPFRChainBreakdownItem{
			Chain: a.chain, Label: cpfrChainLabel(a.chain), SellInNetEGP: round2(a.siNet),
			Selected: selectedKey != "" && key == selectedKey,
		}
		if totSI > 0 {
			it.SellInSharePct = pctPtr(a.siNet, totSI)
		}
		if regionF == "" {
			it.SellOutEGP = f64Ptr(a.so)
			if totSO > 0 {
				it.SellOutSharePct = pctPtr(a.so, totSO)
			}
		}
		var mSI, mSO float64
		for ym, q := range a.siYM {
			if a.soYMHas[ym] {
				it.MatchedMonths++
				mSI += q
				mSO += a.soYM[ym]
			}
		}
		if mSI > 0 && mSO > 0 {
			it.SellThroughPct = pctPtr(mSO, mSI)
		}
		out = append(out, it)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].SellInNetEGP != out[j].SellInNetEGP {
			return out[i].SellInNetEGP > out[j].SellInNetEGP
		}
		return out[i].Label < out[j].Label
	})
	return out
}
