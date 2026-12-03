package domain

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
)

// NetUnitCostExclVAT is the retailer's net cost per piece excl. VAT:
// unit price excl. VAT × (1 − invoice discount) × (1 − extra discount).
//
// Sell-Out net revenue is excl. VAT, so retailer cost and margin must use this figure, not
// NetUnitInvoiceCost (which is incl. VAT). When the excl. price is missing it is derived from the
// incl. price, then from NetUnitInvoiceCost, using the item's VAT rate (default 14%).
func (p ProductMasterItem) NetUnitCostExclVAT() float64 {
	vat := p.VATRate
	if vat > 1 && vat <= 100 {
		vat /= 100
	}
	if vat <= 0 {
		vat = 0.14
	}
	inv := discountFraction(p.InvoiceDiscountPct)
	extra := discountFraction(p.ExtraDiscountPct)
	unitExcl := p.UnitPriceExclVAT
	if unitExcl <= 0 && p.UnitPriceInclVAT > 0 {
		unitExcl = p.UnitPriceInclVAT / (1 + vat)
	}
	if unitExcl > 0 {
		return math.Round(unitExcl*(1-inv)*(1-extra)*1000) / 1000
	}
	if p.NetUnitInvoiceCost > 0 {
		return math.Round(p.NetUnitInvoiceCost/(1+vat)*1000) / 1000
	}
	return 0
}

func discountFraction(v float64) float64 {
	if v > 1 && v <= 100 {
		v /= 100
	}
	if v < 0 || v >= 1 {
		return 0
	}
	return v
}

var (
	pmDateYMD = regexp.MustCompile(`(20\d{2})[-_. ](\d{1,2})[-_. ](\d{1,2})`)
	pmDateDMY = regexp.MustCompile(`(\d{1,2})[-_./](\d{1,2})[-_./](20\d{2})`)
)

// PriceListEffectiveFrom is the date (YYYY-MM-DD) a Product Master price list starts to apply, read
// from its file name ("adeco_product_master_2026_08_01.xlsx") or sheet label ("تحديث 01-08-2026").
// "" when neither carries a date.
func PriceListEffectiveFrom(sourceFilename, sheetLabel string) string {
	for _, s := range []string{sourceFilename, sheetLabel} {
		if m := pmDateYMD.FindStringSubmatch(s); m != nil {
			if d := isoDate(m[1], m[2], m[3]); d != "" {
				return d
			}
		}
		if m := pmDateDMY.FindStringSubmatch(s); m != nil {
			if d := isoDate(m[3], m[2], m[1]); d != "" {
				return d
			}
		}
	}
	return ""
}

func isoDate(y, m, d string) string {
	yy, err1 := strconv.Atoi(y)
	mm, err2 := strconv.Atoi(m)
	dd, err3 := strconv.Atoi(d)
	if err1 != nil || err2 != nil || err3 != nil || mm < 1 || mm > 12 || dd < 1 || dd > 31 {
		return ""
	}
	return fmt.Sprintf("%04d-%02d-%02d", yy, mm, dd)
}

// PriceListAppliesTo reports whether a price list effective from effectiveFrom (YYYY-MM-DD) prices a
// sale dated txDate. Sales are monthly, so the list applies from its month on; earlier months have no
// known price and their cost is unavailable. An unknown effective date applies to every month.
func PriceListAppliesTo(effectiveFrom, txDate string) bool {
	effectiveFrom, txDate = strings.TrimSpace(effectiveFrom), strings.TrimSpace(txDate)
	if len(effectiveFrom) < 7 {
		return true
	}
	if len(txDate) < 7 {
		return false
	}
	return txDate[:7] >= effectiveFrom[:7]
}

// ApplySellOutCost sets the retailer cost and margin of a Sell-Out row from the net unit cost excl.
// VAT. When there is no cost, or the price list does not cover the sale month, the cost fields are
// cleared so the row reads as "cost unavailable" (never a cost from a later price list).
func ApplySellOutCost(f *SellOutFact, unitCostExclVAT float64, effectiveFrom string) {
	if unitCostExclVAT <= 0 || !PriceListAppliesTo(effectiveFrom, f.TransactionDate) {
		f.FactoryUnitCost, f.TotalFactoryCost, f.RetailerGrossProfit, f.RetailerMarginPct = 0, 0, 0, 0
		return
	}
	f.FactoryUnitCost = math.Round(unitCostExclVAT*1000) / 1000
	f.TotalFactoryCost, f.RetailerGrossProfit, f.RetailerMarginPct = 0, 0, 0
	if f.QuantitySold > 0 {
		f.TotalFactoryCost = math.Round(float64(f.QuantitySold)*f.FactoryUnitCost*100) / 100
		f.RetailerGrossProfit = math.Round((f.NetRevenue-f.TotalFactoryCost)*100) / 100
		if f.NetRevenue > 0 {
			f.RetailerMarginPct = math.Round((f.RetailerGrossProfit/f.NetRevenue)*1000) / 10
		}
	}
}

// CostCoverage tracks the first and last month (YYYY-MM) that carry a real cost, so margin totals
// can say which months they cover (e.g. 2026-08 … 2026-10) instead of implying the whole period.
type CostCoverage struct{ From, To string }

// Add records a costed row's date (YYYY-MM-DD or YYYY-MM); shorter values are ignored.
func (c *CostCoverage) Add(date string) {
	date = strings.TrimSpace(date)
	if len(date) < 7 {
		return
	}
	m := date[:7]
	if c.From == "" || m < c.From {
		c.From = m
	}
	if m > c.To {
		c.To = m
	}
}

// Merge widens c to cover o.
func (c *CostCoverage) Merge(o CostCoverage) {
	c.Add(o.From)
	c.Add(o.To)
}
