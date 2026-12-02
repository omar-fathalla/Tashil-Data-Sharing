package bigquery

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// ErrSellInNotLoaded means the tenant has no Sell-In rows in memory (startup load not
// finished, or nothing uploaded). Callers answer 503; the result is never cached.
var ErrSellInNotLoaded = errors.New("sell-in data not loaded")

// sellInReturnsCacheMax bounds the report cache (one entry per tenant × filter combination).
const sellInReturnsCacheMax = 256

type sellInReturnsCacheEntry struct {
	version int64
	report  SellInReturnsReport
}

func sellInReturnsCacheKey(tenant string, f SellInReturnsFilter, now time.Time) string {
	year := fmt.Sprintf("%d", f.Year)
	if f.LatestYear {
		year = "latest"
	}
	return fmt.Sprintf("%s|y=%s|m=%d|c=%s|sc=%s|r=%s|b=%s|p=%s|g=%s|now=%s",
		normalizeTenantKey(tenant),
		year, f.Month,
		domain.CanonicalChainKey(f.Chain), domain.CanonicalChainKey(f.ScopeChain),
		cleanFilterValue(f.Region), cleanFilterValue(f.Branch), cleanFilterValue(f.Product), cleanFilterValue(f.ProductGroup),
		now.In(cairoLocation).Format("2006-01"),
	)
}

// GetSellInReturnsCached returns the المرتجعات report from an in-memory cache keyed by
// (tenant, filter, current month, analytics source version). It returns ErrSellInNotLoaded,
// uncached, when the tenant has no Sell-In rows in memory.
func (c *Client) GetSellInReturnsCached(ctx context.Context, tenantID string, filter SellInReturnsFilter) (SellInReturnsReport, error) {
	_ = ctx
	if filter.Now.IsZero() {
		filter.Now = time.Now()
	}
	v := c.AnalyticsSourceVersion()
	key := sellInReturnsCacheKey(tenantID, filter, filter.Now)

	c.returnsCacheMu.RLock()
	if ent, ok := c.returnsCache[key]; ok && ent.version == v {
		c.returnsCacheMu.RUnlock()
		return ent.report, nil
	}
	c.returnsCacheMu.RUnlock()

	recs := c.sellInRecordsForReturns(tenantID)
	if len(recs) == 0 {
		return SellInReturnsReport{}, ErrSellInNotLoaded
	}
	rep := AggregateSellInReturns(recs, filter)

	c.returnsCacheMu.Lock()
	defer c.returnsCacheMu.Unlock()
	if c.AnalyticsSourceVersion() != v {
		return rep, nil
	}
	if c.returnsCache == nil {
		c.returnsCache = make(map[string]sellInReturnsCacheEntry)
	}
	if _, exists := c.returnsCache[key]; !exists {
		c.evictReturnsCacheLocked(v)
		c.returnsCacheOrder = append(c.returnsCacheOrder, key)
	}
	c.returnsCache[key] = sellInReturnsCacheEntry{version: v, report: rep}
	return rep, nil
}

// evictReturnsCacheLocked drops entries of older source versions, then the oldest entries,
// until one more fits under sellInReturnsCacheMax. Caller holds returnsCacheMu.
func (c *Client) evictReturnsCacheLocked(version int64) {
	kept := c.returnsCacheOrder[:0]
	for _, k := range c.returnsCacheOrder {
		if ent, ok := c.returnsCache[k]; ok && ent.version == version {
			kept = append(kept, k)
		} else {
			delete(c.returnsCache, k)
		}
	}
	for len(kept) >= sellInReturnsCacheMax {
		delete(c.returnsCache, kept[0])
		kept = kept[1:]
	}
	c.returnsCacheOrder = append([]string(nil), kept...)
}

// sellInRecordsForReturns copies the tenant's Sell-In rows (every year: MoM needs the
// previous December and the year list needs all years) without the GetSellInRecords
// enrich + sort path.
func (c *Client) sellInRecordsForReturns(tenantID string) []domain.SellInRecord {
	c.mu.RLock()
	defer c.mu.RUnlock()

	normTenant := normalizeTenantKey(tenantID)
	raw := c.sellInRecords[normTenant]
	out := make([]domain.SellInRecord, 0, len(raw))
	for _, r := range raw {
		if r.TenantID == "" {
			r.TenantID = normTenant
		}
		out = append(out, r)
	}
	return out
}
