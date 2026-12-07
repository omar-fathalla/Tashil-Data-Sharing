package bigquery

import (
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Reasons an item has no real factory cost.
const (
	missingCostReasonNotInMaster     = "not_in_master"
	missingCostReasonNoPriceInMaster = "no_price_in_master"
	// missingCostReasonBeforePriceList: the sale month predates the price list's effective date, so
	// no list price applies (not an item problem; kept out of the missing-cost item list).
	missingCostReasonBeforePriceList = "before_price_list"
)

// Cost sources considered REAL.
const (
	costSourceSellOutSheet       = "sell_out_sheet"
	costSourceMasterNetInvoice   = "master_net_invoice_cost"
	costSourceMasterListLessDisc = "master_list_price_less_invoice_discount"
)

func missingCostReasonAr(reason string) string {
	switch reason {
	case missingCostReasonNotInMaster:
		return "غير موجود في كارتة الأصناف (لا كود ولا باركود ولا اسم مطابق)"
	case missingCostReasonNoPriceInMaster:
		return "موجود في كارتة الأصناف لكن بدون سعر"
	case missingCostReasonBeforePriceList:
		return "الشهر قبل تاريخ سريان قائمة الأسعار"
	}
	return "بدون تكلفة حقيقية"
}

// chainUnitCost is one item's per-piece cost under a chain's terms, excl. VAT (unrounded).
type chainUnitCost struct {
	netExcl     float64 // retailer net cost after the off-invoice rebate (cost / margin)
	invoiceExcl float64 // invoice price (what Adeco bills; compares with Sell-In values)
	source      string
	missing     string // reason when there is no real cost
}

func (u chainUnitCost) has() bool { return u.netExcl > 0 }

// resolveRealFactoryUnitCost returns the per-piece cost excl. VAT under the chain terms (the extra
// discount is an off-invoice rebate: invoice = K × (1 − invoice%), net = invoice × (1 − extra%)) from
// REAL sources only. Priority (confirmed by Mohamed):
//  1. PRIMARY: K, the master list price per piece excl. VAT (else incl. ÷ (1 + the item's VAT));
//  2. the master "سعر القطعه بعد خصم الفاتورة" (NetUnitInvoiceCost, incl. VAT) ÷ (1 + VAT) as the invoice
//     price when the master row has no list price;
//  3. the cost written in the Sell-Out sheet (incl. VAT), ONLY when the master has no price for it.
//
// There is NO guess from the selling price. When nothing real exists it returns 0 and a reason.
// Callers must not apply it to months before the price list's effective date (see
// domain.PriceListAppliesTo): those months have no cost.
func resolveRealFactoryUnitCost(sheetCost float64, pm domain.ProductMasterItem, pmOk bool, terms domain.ChainCostTerms, hasProf bool) chainUnitCost {
	if pmOk {
		if k := pm.ListUnitPriceExclVAT(); k > 0 {
			src := costSourceMasterListLessDisc
			if hasProf {
				src = costSourceMasterListChainProfile
			}
			return chainUnitCost{netExcl: terms.NetUnitCostExclVAT(k), invoiceExcl: terms.InvoiceUnitPriceExclVAT(k), source: src}
		}
		if pm.NetUnitInvoiceCost > 0 {
			inv := pm.NetUnitInvoiceCost / (1 + terms.VATRate)
			return chainUnitCost{netExcl: terms.NetFromInvoiceExclVAT(inv), invoiceExcl: inv, source: costSourceMasterNetInvoice}
		}
		if sheetCost > 0 {
			return sheetUnitCost(sheetCost, terms)
		}
		return chainUnitCost{missing: missingCostReasonNoPriceInMaster}
	}
	if sheetCost > 0 {
		return sheetUnitCost(sheetCost, terms)
	}
	return chainUnitCost{missing: missingCostReasonNotInMaster}
}

// sheetUnitCost is the Sell-Out sheet's own cost (incl. VAT), taken as is.
func sheetUnitCost(sheetCost float64, terms domain.ChainCostTerms) chainUnitCost {
	excl := sheetCost / (1 + terms.VATRate)
	return chainUnitCost{netExcl: excl, invoiceExcl: excl, source: costSourceSellOutSheet}
}

func missingCostKey(itemCode, barcode, name string) string {
	return strings.ToLower(strings.TrimSpace(itemCode)) + "|" + strings.TrimSpace(barcode) + "|" + strings.TrimSpace(name)
}

func accumulateMissingCostItem(acc map[string]*domain.MissingCostItem, itemCode, barcode, name, chain, reason string, pm domain.ProductMasterItem, pmOk bool, units int, revenue float64) {
	key := missingCostKey(itemCode, barcode, name)
	it, ok := acc[key]
	if !ok {
		it = &domain.MissingCostItem{
			ItemCode: strings.TrimSpace(itemCode),
			Barcode:  strings.TrimSpace(barcode),
			SKUName:  strings.TrimSpace(name),
			Reason:   reason,
			ReasonAr: missingCostReasonAr(reason),
		}
		if pmOk {
			it.MasterItemCode = pm.ItemCode
			it.MasterName = pm.OfficialName
		}
		acc[key] = it
	}
	it.UnitsSold += units
	it.SalesValueEGP += revenue
	if chain != "" {
		found := false
		for _, c := range it.Chains {
			if c == chain {
				found = true
				break
			}
		}
		if !found {
			it.Chains = append(it.Chains, chain)
		}
	}
}

func finalizeMissingCostItems(acc map[string]*domain.MissingCostItem) []domain.MissingCostItem {
	out := make([]domain.MissingCostItem, 0, len(acc))
	for _, it := range acc {
		it.SalesValueEGP = round2(it.SalesValueEGP)
		sort.Strings(it.Chains)
		out = append(out, *it)
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].SalesValueEGP != out[j].SalesValueEGP {
			return out[i].SalesValueEGP > out[j].SalesValueEGP
		}
		return out[i].SKUName < out[j].SKUName
	})
	return out
}
