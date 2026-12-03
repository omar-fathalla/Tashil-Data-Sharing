package domain

import "testing"

func TestSignedSellIn(t *testing.T) {
	cases := []struct {
		name         string
		r            SellInRecord
		value, cases float64
		units        int
	}{
		{"sale", SellInRecord{NetValueEGP: 100, NetQtyCases: 2, TotalUnitsSupplied: 24, TransactionType: "مسحوبات بيع (Sale)"}, 100, 2, 24},
		{"return stored positive (2025)", SellInRecord{NetValueEGP: 100, NetQtyCases: 2, TotalUnitsSupplied: 24, TransactionType: "مرتجع (Return)"}, -100, -2, -24},
		{"return with positive cases, negative value (2026)", SellInRecord{NetValueEGP: -100, NetQtyCases: 2, TotalUnitsSupplied: 24}, -100, -2, -24},
		{"return fully negative", SellInRecord{NetValueEGP: -100, NetQtyCases: -2, TotalUnitsSupplied: -24}, -100, -2, -24},
		{"english return type", SellInRecord{NetValueEGP: 50, NetQtyCases: 1, TransactionType: " Return "}, -50, -1, 0},
	}
	for _, c := range cases {
		if got := SignedSellInValue(c.r); got != c.value {
			t.Errorf("%s: value=%v, want %v", c.name, got, c.value)
		}
		if got := SignedSellInCases(c.r); got != c.cases {
			t.Errorf("%s: cases=%v, want %v", c.name, got, c.cases)
		}
		if got := SignedSellInUnits(c.r); got != c.units {
			t.Errorf("%s: units=%v, want %v", c.name, got, c.units)
		}
	}
}
