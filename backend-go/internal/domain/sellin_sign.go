package domain

import (
	"math"
	"strings"
)

// IsSellInReturn is what counts as a return: a Sell-In row with a negative quantity or value,
// or whose transaction type is «مرتجع» / "return".
func IsSellInReturn(r SellInRecord) bool {
	if r.NetQtyCases < 0 || r.NetValueEGP < 0 {
		return true
	}
	tx := strings.TrimSpace(r.TransactionType)
	return strings.Contains(tx, "مرتجع") || strings.EqualFold(tx, "return")
}

// SignedSellInAmount is v with the row's sign rule applied: −|v| for a return, v as stored otherwise.
// Some files store returns with a positive value (type «مرتجع»), others with positive cases but a
// negative value, so every Sell-In sum goes through this rule.
func SignedSellInAmount(r SellInRecord, v float64) float64 {
	if IsSellInReturn(r) {
		return -math.Abs(v)
	}
	return v
}

// SignedSellInValue is the row's net value (EGP, excl. VAT) with returns always negative.
func SignedSellInValue(r SellInRecord) float64 { return SignedSellInAmount(r, r.NetValueEGP) }

// SignedSellInCases is the row's net cases with returns always negative.
func SignedSellInCases(r SellInRecord) float64 { return SignedSellInAmount(r, r.NetQtyCases) }

// SignedSellInUnits is the row's supplied pieces with returns always negative.
func SignedSellInUnits(r SellInRecord) int {
	if IsSellInReturn(r) && r.TotalUnitsSupplied > 0 {
		return -r.TotalUnitsSupplied
	}
	return r.TotalUnitsSupplied
}
