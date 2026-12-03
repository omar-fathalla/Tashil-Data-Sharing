package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestOOSMergeSumsListingsNeverAveragesRates(t *testing.T) {
	c := NewClient("p", "d", true)
	ctx := context.Background()
	jan := TenantWorkbookAnalytics{
		MonthlyTrends: []domain.DailyTrendPoint{{MonthKey: "2026-01", Revenue: 1}},
		OOSIncidents:  1, OOSAlertPairs: 1, OOSTrackedPairs: 100, OOSMonths: []string{"2026-01"},
		OOSRatePct: OOSRatePct(1, 100),
	}
	feb := TenantWorkbookAnalytics{
		MonthlyTrends: []domain.DailyTrendPoint{{MonthKey: "2026-02", Revenue: 1}},
		OOSIncidents:  9, OOSAlertPairs: 9, OOSTrackedPairs: 10, OOSMonths: []string{"2026-02"},
		OOSRatePct: OOSRatePct(9, 10),
	}
	if err := c.SetTenantWorkbookAnalytics(ctx, "tenant-oosmerge", jan); err != nil {
		t.Fatal(err)
	}
	if err := c.SetTenantWorkbookAnalytics(ctx, "tenant-oosmerge", feb); err != nil {
		t.Fatal(err)
	}
	got := c.workbookMeta[normalizeBQTenantSlug("tenant-oosmerge")]
	// (1 + 9) / (100 + 10) = 9.1%, not the average of 1% and 90% (45.5%).
	if got.OOSRatePct != 9.1 || got.OOSIncidents != 10 || len(got.OOSMonths) != 2 {
		t.Fatalf("merged OOS = %+v", got)
	}
}

func TestOOSCoversSelectedMonthsOnly(t *testing.T) {
	sel := map[string]float64{"2025-03": 1}
	if oosCoversMonths([]string{"2026-10"}, sel) {
		t.Fatal("an October 2026 OOS source must not cover March 2025")
	}
	if !oosCoversMonths([]string{"2026-10", "2025-03"}, sel) {
		t.Fatal("expected coverage")
	}
	if OOSRatePct(0, 0) != 0 || OOSRatePct(3, 0) != 0 || OOSRatePct(5, 4) != 100 {
		t.Fatal("rate edge cases")
	}
}
