package bigquery

import (
	"github.com/tashil/data-sharing/backend/internal/domain"
)

type compScopeEntry struct {
	version int64
	print   cpfrSourcePrint
	ix      *domain.CompetitorScopeIndex
}

// CompetitorScopeIndex returns, per chain x month, whether the tenant's competitor Sell-Out rows
// are branch-level (domain.CompetitorBranchLevel). It is computed once per dataset load and cached
// until the Sell-Out source changes (uploads, syncs and the competitor replay bump the version), so
// request handlers never rescan the rows.
func (c *Client) CompetitorScopeIndex(tenantID string) *domain.CompetitorScopeIndex {
	c.ensureTenantSeeded(tenantID)
	norm := normalizeTenantKey(tenantID)
	v := c.precompute.sourceVersion.Load()
	fp := c.cpfrSourcePrint(norm)
	c.unitIdxMu.Lock()
	defer c.unitIdxMu.Unlock()
	if e, ok := c.compScope[norm]; ok && e.version == v && e.print == fp {
		return e.ix
	}
	ix := &domain.CompetitorScopeIndex{}
	c.mu.RLock()
	for i := range c.records {
		r := &c.records[i]
		if !matchTenant(r.TenantID, tenantID) || !domain.IsCompetitorFact(*r) || len(r.TransactionDate) < 7 {
			continue
		}
		ix.Note(r.RetailerChain, r.TransactionDate[:7], domain.CompetitorRowIsBranch(r.CompetitorScope))
	}
	c.mu.RUnlock()
	if c.precompute.sourceVersion.Load() == v && c.cpfrSourcePrint(norm) == fp {
		if c.compScope == nil {
			c.compScope = map[string]compScopeEntry{}
		}
		c.compScope[norm] = compScopeEntry{version: v, print: fp, ix: ix}
	}
	return ix
}

// CompetitorBranchLevelPeriod is true when every month of [startDate, endDate] (either may be empty)
// that holds competitor rows of the chain ("" = all chains) is branch-level.
func (c *Client) CompetitorBranchLevelPeriod(tenantID, chain, startDate, endDate string) bool {
	months := domain.MonthsBetween(startDate, endDate)
	if months == nil {
		return false
	}
	return c.CompetitorScopeIndex(tenantID).BranchLevelPeriod(chain, months)
}

// internSellOutFacts makes the repeated string fields of a freshly loaded fact slice share one
// backing string each (store ids and names, suppliers, categories, chains, tenant, batch and file
// names). A snapshot decode or a BigQuery read allocates a new string per row; with branch-level
// competitor rows the dataset has ~4x more rows, and these fields repeat on every one of them.
func internSellOutFacts(facts []domain.SellOutFact) {
	pool := make(map[string]string, 4096)
	in := func(s *string) {
		if *s == "" {
			return
		}
		if v, ok := pool[*s]; ok {
			*s = v
			return
		}
		pool[*s] = *s
	}
	for i := range facts {
		f := &facts[i]
		in(&f.TenantID)
		in(&f.RetailerChain)
		in(&f.StoreID)
		in(&f.StoreName)
		in(&f.Supplier)
		in(&f.Category)
		in(&f.ItemType)
		in(&f.CompetitorScope)
		in(&f.TransactionDate)
		in(&f.IngestionBatchID)
		in(&f.SourceFilename)
		in(&f.SKUName)
		in(&f.ItemCode)
		in(&f.Barcode)
	}
}
