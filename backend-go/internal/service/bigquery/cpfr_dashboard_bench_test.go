package bigquery

import (
	"fmt"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// cpfrBenchClient: 4 chains × 10 months × 450 SKUs × 15 stores of Cashier (270k rows) and
// Fathalla-only Sell-In across 8 regions, close to the ADECO volume.
func cpfrBenchClient(b *testing.B) *Client {
	chains := []string{"fathalla", "gomla", "kazyon", "beet-elgomla"}
	regions := []string{"ALX", "BRG", "CIR", "LXR", "TNT", "BHR", "DMN", "MNS"}
	var facts []domain.SellOutFact
	n := 0
	for _, ch := range chains {
		for m := 1; m <= 10; m++ {
			for s := 0; s < 450; s++ {
				for st := 0; st < 15; st++ {
					n++
					facts = append(facts, domain.SellOutFact{RecordID: fmt.Sprintf("f%d", n), TenantID: cpfrTestTenant, RetailerChain: ch,
						StoreID: fmt.Sprintf("st%d", st), StoreName: fmt.Sprintf("فرع %d", st), SKUName: fmt.Sprintf("صنف رقم %d عبوة", s),
						ItemCode: fmt.Sprintf("FG%04d", s), UnitsPerCarton: 12, IsOwnBrand: true, QuantitySold: 10, NetRevenue: 100,
						TransactionDate: fmt.Sprintf("2026-%02d-10", m), IngestionBatchID: "batch_real"})
				}
			}
		}
	}
	var si []domain.SellInRecord
	for m := 1; m <= 10; m++ {
		for s := 0; s < 450; s++ {
			for _, r := range regions {
				n++
				rec := cpfrSellIn(fmt.Sprintf("i%d", n), "fathalla", 2026, m, r, fmt.Sprintf("صنف رقم %d عبوة", s), 5, 500)
				rec.ItemCode = fmt.Sprintf("FG%04d", s)
				si = append(si, rec)
			}
		}
	}
	return newCPFRTestClient(b, facts, si)
}

// BenchmarkCPFRSnapshot is the cold cost after an upload (row enrichment).
func BenchmarkCPFRSnapshot(b *testing.B) {
	c := cpfrBenchClient(b)
	norm := normalizeTenantKey(cpfrTestTenant)
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		c.cpfrSnapshot(norm)
	}
}

// BenchmarkCPFRFilterChange is one chip change: a new filter over the cached snapshot.
func BenchmarkCPFRFilterChange(b *testing.B) {
	c := cpfrBenchClient(b)
	filters := []CPFRFilter{
		{LatestYear: true, Month: CPFRMonthLatest, POLimit: -1},
		{LatestYear: true, POLimit: -1, RetailerChain: "fathalla"},
		{LatestYear: true, POLimit: -1, RetailerChain: "kazyon"},
		{LatestYear: true, POLimit: -1, RegionCode: "ALX"},
	}
	c.cpfrSnapshotCached(normalizeTenantKey(cpfrTestTenant))
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		if _, err := c.GetCPFRDashboard(b.Context(), cpfrTestTenant, filters[i%len(filters)]); err != nil {
			b.Fatal(err)
		}
	}
}
