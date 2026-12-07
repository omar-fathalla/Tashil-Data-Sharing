package bigquery

import (
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/branchnorm"
	"github.com/tashil/data-sharing/backend/internal/service/unitindex"
)

type unitIndexEntry struct {
	version int64
	print   cpfrSourcePrint
	ds      *unitindex.Dataset
}

// UnitIndexRows maps a tenant's Sell-Out facts (own and competitor) to the
// compare engine's input rows.
func UnitIndexRows(facts []domain.SellOutFact) []unitindex.Row {
	rows := make([]unitindex.Row, 0, len(facts))
	for _, r := range facts {
		ingested := ""
		if !r.IngestedAt.IsZero() {
			ingested = r.IngestedAt.UTC().Format(time.RFC3339Nano)
		}
		rows = append(rows, unitindex.Row{
			Barcode:          strings.TrimSpace(r.Barcode),
			Name:             r.SKUName,
			RawName:          r.RetailerRawSKUName,
			Category:         strings.TrimSpace(r.Category),
			Chain:            domain.CanonicalChainKey(r.RetailerChain),
			ChainLabel:       domain.ArabicChainLabel(r.RetailerChain),
			StoreID:          branchnorm.CanonicalStoreID(strings.TrimSpace(r.StoreID)),
			StoreName:        strings.TrimSpace(r.StoreName),
			Date:             r.TransactionDate,
			ItemType:         r.ItemType,
			IngestedAt:       ingested,
			IsOwn:            isOwnRecord(r),
			Unallocated:      domain.IsUnallocatedStore(r.StoreID, r.StoreName),
			CompetitorBranch: !isOwnRecord(r) && domain.CompetitorRowIsBranch(r.CompetitorScope),
			Units:            float64(r.QuantitySold),
			Revenue:          r.NetRevenue,
			UnitPrice:        r.UnitPrice,
		})
	}
	return rows
}

// UnitIndexDataset returns the tenant's prepared compare dataset, rebuilt
// only when the Sell-Out source changes (uploads and syncs bump the version).
func (c *Client) UnitIndexDataset(tenantID string) *unitindex.Dataset {
	c.ensureTenantSeeded(tenantID)
	norm := normalizeTenantKey(tenantID)
	v := c.precompute.sourceVersion.Load()
	fp := c.cpfrSourcePrint(norm)
	c.unitIdxMu.Lock()
	defer c.unitIdxMu.Unlock()
	if e, ok := c.unitIdx[norm]; ok && e.version == v && e.print == fp {
		return e.ds
	}
	ds := unitindex.Prepare(UnitIndexRows(c.SellOutFactsSnapshot(tenantID)))
	if c.precompute.sourceVersion.Load() == v && c.cpfrSourcePrint(norm) == fp {
		if c.unitIdx == nil {
			c.unitIdx = map[string]unitIndexEntry{}
		}
		c.unitIdx[norm] = unitIndexEntry{version: v, print: fp, ds: ds}
	}
	return ds
}
