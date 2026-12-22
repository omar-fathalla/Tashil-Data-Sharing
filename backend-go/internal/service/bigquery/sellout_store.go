package bigquery

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// withoutQATestSellOutRows drops QA chain/item rows of tenants that hide QA test data (rows of a
// mixed-tenant batch are checked against their own tenant).
func withoutQATestSellOutRows(facts []domain.SellOutFact) []domain.SellOutFact {
	out := facts[:0:0]
	for _, f := range facts {
		if !(domain.HidesQATestData(normalizeTenantKey(f.TenantID)) && domain.IsQATestSellOut(f)) {
			out = append(out, f)
		}
	}
	return out
}

// ReplaceSellOutFacts swaps a tenant's whole Sell-Out fact set for facts loaded from the durable store
// (BigQuery), keeping other tenants untouched. Facts keep their ingest-time enrichment (item match,
// names, category); only the retailer cost is recomputed from the price list and chain terms, because
// stored cost columns may predate the current formula (the records page reprices the same way).
func (c *Client) ReplaceSellOutFacts(tenantID string, facts []domain.SellOutFact) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.invalidateKPICache()
	c.bumpSourceVersion()
	slug := normalizeBQTenantSlug(tenantID)
	if c.cleanedTenants != nil && slug != "" {
		c.cleanedTenants[slug] = true // never auto-seed demo data over durable data
	}
	otherCount := 0
	for _, r := range c.records {
		if !matchTenant(r.TenantID, tenantID) {
			otherCount++
		}
	}
	loaded := domain.WithoutQATestSellOut(normalizeTenantKey(tenantID), facts)
	internSellOutFacts(loaded)
	if otherCount == 0 {
		c.records = loaded
	} else {
		kept := make([]domain.SellOutFact, 0, otherCount+len(loaded))
		for _, r := range c.records {
			if !matchTenant(r.TenantID, tenantID) {
				kept = append(kept, r)
			}
		}
		c.records = nil
		kept = append(kept, loaded...)
		c.records = kept
	}
	c.repriceSellOutCostLocked(normalizeTenantKey(tenantID), nil)
}

// SellOutFactsSnapshot returns a copy of a tenant's in-memory Sell-Out facts.
func (c *Client) SellOutFactsSnapshot(tenantID string) []domain.SellOutFact {
	c.mu.RLock()
	defer c.mu.RUnlock()
	out := []domain.SellOutFact{}
	for _, r := range c.records {
		if matchTenant(r.TenantID, tenantID) {
			out = append(out, r)
		}
	}
	return out
}

// SellOutMonths returns the distinct calendar months (1..12) that have Sell-Out facts for tenant/year,
// ascending. year<=0 returns months across every year that has data.
func (c *Client) SellOutMonths(tenantID string, year int) []int {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return monthsFromSellOutFacts(c.records, tenantID, year)
}

// monthsFromSellOutFacts is the pure helper behind SellOutMonths (testable without locking).
func monthsFromSellOutFacts(facts []domain.SellOutFact, tenantID string, year int) []int {
	set := map[int]bool{}
	yPrefix := ""
	if year > 0 {
		yPrefix = fmt.Sprintf("%04d-", year)
	}
	for _, r := range facts {
		if !matchTenant(r.TenantID, tenantID) {
			continue
		}
		if len(r.TransactionDate) < 7 {
			continue
		}
		if year > 0 && !strings.HasPrefix(r.TransactionDate, yPrefix) {
			continue
		}
		mo, err := strconv.Atoi(r.TransactionDate[5:7])
		if err != nil || mo < 1 || mo > 12 {
			continue
		}
		set[mo] = true
	}
	out := make([]int, 0, len(set))
	for m := range set {
		out = append(out, m)
	}
	sort.Ints(out)
	return out
}
