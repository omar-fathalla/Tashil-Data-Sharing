package domain

import "math"

// ChainCostTerms are the effective commercial terms of one chain (percent as whole numbers, VAT as fraction).
//
// K is the Product Master list price per piece before discounts, excl. VAT («سعر العبوه غير شامل الضريبة»).
//
//	invoice price (what Adeco bills)  = K × (1 − invoice%)
//	retailer net cost (after rebate)  = K × (1 − invoice%) × (1 − extra%)
//	off-invoice rebate                = invoice price − net cost
//
// The extra discount is a contract rebate the chain receives outside the invoice, so invoices carry the
// invoice price only. These are the only cost formulas; every page derives its numbers from them.
type ChainCostTerms struct{ InvoicePct, ExtraPct, VATRate float64 }

// ChainCostTermsFor returns the chain's saved terms, else the defaults (DefaultChain* constants).
func ChainCostTermsFor(p ChainDiscountProfile, hasProf bool) ChainCostTerms {
	t := ChainCostTerms{
		InvoicePct: DefaultChainInvoiceDiscountPct,
		ExtraPct:   DefaultChainAdditionalDiscountPct,
		VATRate:    DefaultChainVATRatePct / 100,
	}
	if !hasProf {
		return t
	}
	t.InvoicePct, t.ExtraPct = p.InvoiceDiscountPct, p.AdditionalDiscountPct
	if v, ok := p.VATRate(); ok {
		t.VATRate = v
	}
	return t
}

func (t ChainCostTerms) invoiceFactor() float64 { return 1 - pctFraction(t.InvoicePct) }
func (t ChainCostTerms) extraFraction() float64 { return pctFraction(t.ExtraPct) }

// pctFraction converts a whole-number percent (10 = 10%); negative or ≥ 100 is ignored (0).
func pctFraction(pct float64) float64 {
	if pct < 0 || pct >= 100 {
		return 0
	}
	return pct / 100
}

// InvoiceUnitPriceExclVAT is K × (1 − invoice%), unrounded.
func (t ChainCostTerms) InvoiceUnitPriceExclVAT(listExcl float64) float64 {
	if listExcl <= 0 {
		return 0
	}
	return listExcl * t.invoiceFactor()
}

// NetUnitCostExclVAT is K × (1 − invoice%) × (1 − extra%), unrounded.
func (t ChainCostTerms) NetUnitCostExclVAT(listExcl float64) float64 {
	return t.NetFromInvoiceExclVAT(t.InvoiceUnitPriceExclVAT(listExcl))
}

// NetFromInvoiceExclVAT applies the off-invoice rebate to an invoice price: invoice × (1 − extra%).
func (t ChainCostTerms) NetFromInvoiceExclVAT(invoiceExcl float64) float64 {
	if invoiceExcl <= 0 {
		return 0
	}
	return invoiceExcl * (1 - t.extraFraction())
}

// OffInvoiceRebateUnit is K × (1 − invoice%) × extra% (= invoice price − net cost), unrounded.
func (t ChainCostTerms) OffInvoiceRebateUnit(listExcl float64) float64 {
	return t.InvoiceUnitPriceExclVAT(listExcl) * t.extraFraction()
}

// WithVAT adds the chain's VAT to an excl.-VAT amount (display only).
func (t ChainCostTerms) WithVAT(excl float64) float64 { return excl * (1 + t.VATRate) }

// ListUnitPriceExclVAT is K: the excl.-VAT list price, else the incl. price ÷ (1 + the item's VAT), else 0.
func (p ProductMasterItem) ListUnitPriceExclVAT() float64 {
	if p.UnitPriceExclVAT > 0 {
		return p.UnitPriceExclVAT
	}
	if p.UnitPriceInclVAT > 0 {
		return p.UnitPriceInclVAT / (1 + p.itemVATRate())
	}
	return 0
}

// itemVATRate is the item's «نسبة الضريبة» as a fraction (14 and 0.14 both mean 14%; unset = 14%).
func (p ProductMasterItem) itemVATRate() float64 {
	vat := p.VATRate
	if vat > 1 && vat <= 100 {
		vat /= 100
	}
	if vat <= 0 {
		vat = DefaultChainVATRatePct / 100
	}
	return vat
}

// ChainInvoiceUnitPriceExclVAT is the item's invoice price per piece excl. VAT under t, rounded to 3 dp.
// Without K it falls back to the sheet's «سعر القطعه بعد خصم الفاتورة» (incl. VAT, already after the
// sheet's invoice discount) converted with the item's VAT. 0 when the item has no price.
func (t ChainCostTerms) ChainInvoiceUnitPriceExclVAT(p ProductMasterItem) float64 {
	return round3(t.itemInvoiceExcl(p))
}

// ChainNetUnitCostExclVAT is the retailer's net cost per piece excl. VAT under t, rounded to 3 dp
// (same fallback as ChainInvoiceUnitPriceExclVAT).
func (t ChainCostTerms) ChainNetUnitCostExclVAT(p ProductMasterItem) float64 {
	return round3(t.NetFromInvoiceExclVAT(t.itemInvoiceExcl(p)))
}

func (t ChainCostTerms) itemInvoiceExcl(p ProductMasterItem) float64 {
	if k := p.ListUnitPriceExclVAT(); k > 0 {
		return t.InvoiceUnitPriceExclVAT(k)
	}
	if p.NetUnitInvoiceCost > 0 {
		return p.NetUnitInvoiceCost / (1 + p.itemVATRate())
	}
	return 0
}

func round3(v float64) float64 { return math.Round(v*1000) / 1000 }
