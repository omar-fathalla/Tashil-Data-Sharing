package ingestion

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestOOSPairsHaveNoDefault(t *testing.T) {
	facts := []domain.SellOutFact{
		{StoreID: "s1", Barcode: "6221111111111", IsOwnBrand: true, TransactionDate: "2026-10-31"},
		{StoreID: "s1", Barcode: "6222222222222", IsOwnBrand: true, TransactionDate: "2026-09-30"},
		{StoreID: "s2", Barcode: "6221111111111", IsOwnBrand: true, TransactionDate: "2026-10-31"},
		{StoreID: "s2", Barcode: "6229999999999", Supplier: "منافس", TransactionDate: "2026-10-31"},
	}
	if a, tr := oosPairs(facts, nil, "2026-10-31"); a != 0 || tr != 3 {
		t.Fatalf("no alerts: alerted=%d tracked=%d, want 0/3 (no 2.4%% default)", a, tr)
	}
	alerts := []domain.OOSAlert{
		{StoreID: "s2", Barcode: "6222222222222"}, // not sold at s2: still a listing
		{StoreID: "s2", Barcode: "6222222222222"},
	}
	a, tr := oosPairs(facts, alerts, "2026-10-31")
	if a != 1 || tr != 4 {
		t.Fatalf("alerted=%d tracked=%d, want 1/4", a, tr)
	}
	if a, tr := oosPairs(facts, alerts, ""); a != 0 || tr != 0 {
		t.Fatalf("no period means no OOS source: %d/%d", a, tr)
	}
}
