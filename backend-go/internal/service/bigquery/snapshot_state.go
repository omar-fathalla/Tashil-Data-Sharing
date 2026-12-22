package bigquery

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// snapshotState is the serialisable copy of every in-memory dataset that the
// startup archive replay rebuilds. It is used by the ingestion startup snapshot
// so a restart can restore the parsed data in seconds instead of re-parsing
// every archived workbook. All maps stay keyed by tenant, so tenant isolation
// is preserved exactly as it is in memory.
type snapshotState struct {
	Records                          []domain.SellOutFact                             `json:"records"`
	PricingItems                     []domain.PricingComplianceItem                   `json:"pricing_items"`
	WorkbookMeta                     map[string]TenantWorkbookAnalytics               `json:"workbook_meta"`
	SellInRecords                    map[string][]domain.SellInRecord                 `json:"sell_in_records"`
	SellInFilename                   map[string]string                                `json:"sell_in_filename"`
	SellInPlanRecords                map[string][]domain.SellInRecord                 `json:"sell_in_plan_records,omitempty"`
	Targets                          map[string][]domain.TargetRecord                 `json:"targets"`
	ProductMaster                    map[string]*domain.ProductMasterSummaryResponse  `json:"product_master"`
	BaselineProductMaster            map[string]*domain.ProductMasterSummaryResponse  `json:"baseline_product_master"`
	ProductMasterByCode              map[string]map[string]domain.ProductMasterItem   `json:"product_master_by_code"`
	ProductMasterByBarcode           map[string]map[string]domain.ProductMasterItem   `json:"product_master_by_barcode"`
	ProductMasterByBarcodeCandidates map[string]map[string][]domain.ProductMasterItem `json:"product_master_by_barcode_candidates"`
	ProductMasterByName              map[string]map[string]domain.ProductMasterItem   `json:"product_master_by_name"`
	CleanedTenants                   map[string]bool                                  `json:"cleaned_tenants"`
}

func (c *Client) liveSnapshotStateLocked() *snapshotState {
	return &snapshotState{
		Records:                          c.records,
		PricingItems:                     c.pricingItems,
		WorkbookMeta:                     c.workbookMeta,
		SellInRecords:                    c.sellInRecords,
		SellInFilename:                   c.sellInFilename,
		SellInPlanRecords:                c.sellInPlanRecords,
		Targets:                          c.targets,
		ProductMaster:                    c.productMaster,
		BaselineProductMaster:            c.baselineProductMaster,
		ProductMasterByCode:              c.productMasterByCode,
		ProductMasterByBarcode:           c.productMasterByBarcode,
		ProductMasterByBarcodeCandidates: c.productMasterByBarcodeCandidates,
		ProductMasterByName:              c.productMasterByName,
		CleanedTenants:                   c.cleanedTenants,
	}
}

// ExportSnapshot serialises the in-memory dataset as JSON bytes.
func (c *Client) ExportSnapshot() ([]byte, error) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	live := c.liveSnapshotStateLocked()
	raw, err := json.Marshal(live)
	if err != nil {
		return nil, fmt.Errorf("bigquery snapshot encode: %w", err)
	}
	return raw, nil
}

// StreamSnapshot encodes the in-memory dataset as JSON straight to w. It avoids the old
// export round-trip copies and the full compressed buffer, but encoding/json still builds the
// encoded value in one internal buffer before writing it, so peak memory includes one encoded copy.
func (c *Client) StreamSnapshot(w io.Writer) error {
	c.mu.RLock()
	defer c.mu.RUnlock()
	live := c.liveSnapshotStateLocked()
	if err := json.NewEncoder(w).Encode(live); err != nil {
		return fmt.Errorf("bigquery snapshot stream: %w", err)
	}
	return nil
}

// ImportSnapshot replaces the in-memory dataset with a snapshot produced by ExportSnapshot.
func (c *Client) ImportSnapshot(raw []byte) error {
	return c.ImportSnapshotFromDecoder(json.NewDecoder(bytes.NewReader(raw)))
}

// ImportSnapshotFromDecoder replaces the in-memory dataset by streaming JSON directly from dec.
func (c *Client) ImportSnapshotFromDecoder(dec *json.Decoder) error {
	var st snapshotState
	if err := dec.Decode(&st); err != nil {
		return fmt.Errorf("bigquery snapshot decode: %w", err)
	}
	c.applySnapshotState(&st)
	return nil
}

// AdoptSnapshotFrom transfers rebuilt state directly from src without a JSON serialize/decode round-trip.
func (c *Client) AdoptSnapshotFrom(src any) error {
	other, ok := src.(*Client)
	if !ok || other == nil {
		return fmt.Errorf("bigquery snapshot adopt: unexpected source type %T", src)
	}
	if other == c {
		return nil
	}
	other.mu.Lock()
	st := snapshotState{
		Records:                          other.records,
		PricingItems:                     other.pricingItems,
		WorkbookMeta:                     other.workbookMeta,
		SellInRecords:                    other.sellInRecords,
		SellInFilename:                   other.sellInFilename,
		SellInPlanRecords:                other.sellInPlanRecords,
		Targets:                          other.targets,
		ProductMaster:                    other.productMaster,
		BaselineProductMaster:            other.baselineProductMaster,
		ProductMasterByCode:              other.productMasterByCode,
		ProductMasterByBarcode:           other.productMasterByBarcode,
		ProductMasterByBarcodeCandidates: other.productMasterByBarcodeCandidates,
		ProductMasterByName:              other.productMasterByName,
		CleanedTenants:                   other.cleanedTenants,
	}
	// Release source references immediately so GC can collect anything not retained.
	other.records = nil
	other.pricingItems = nil
	other.workbookMeta = nil
	other.sellInRecords = nil
	other.sellInFilename = nil
	other.sellInPlanRecords = nil
	other.targets = nil
	other.productMaster = nil
	other.baselineProductMaster = nil
	other.productMasterByCode = nil
	other.productMasterByBarcode = nil
	other.productMasterByBarcodeCandidates = nil
	other.productMasterByName = nil
	other.cleanedTenants = nil
	other.mu.Unlock()
	other.clearDerivedCaches()

	c.applySnapshotState(&st)
	return nil
}

func (c *Client) applySnapshotState(st *snapshotState) {
	c.mu.Lock()
	c.records = withoutQATestSellOutRows(st.Records)
	st.Records = nil
	internSellOutFacts(c.records)
	c.pricingItems = st.PricingItems
	c.workbookMeta = st.WorkbookMeta
	c.sellInRecords = st.SellInRecords
	c.sellInFilename = st.SellInFilename
	c.sellInPlanRecords = st.SellInPlanRecords
	// A snapshot written before Plan rows were separated may hold them among the Sell-In rows.
	for tenant, recs := range c.sellInRecords {
		if real, plan := splitSellInPlan("", recs); len(plan) > 0 {
			recs = real
			c.putSellInPlanLocked(tenant, plan)
		}
		c.sellInRecords[tenant] = domain.WithoutQATestSellIn(tenant, recs)
	}
	c.targets = st.Targets
	c.productMaster = st.ProductMaster
	c.baselineProductMaster = st.BaselineProductMaster
	c.productMasterByCode = st.ProductMasterByCode
	c.productMasterByBarcode = st.ProductMasterByBarcode
	c.productMasterByBarcodeCandidates = st.ProductMasterByBarcodeCandidates
	c.productMasterByName = st.ProductMasterByName
	c.cleanedTenants = st.CleanedTenants
	c.ensureSnapshotMapsLocked()
	// A snapshot may hold cost columns from an older formula.
	c.repriceSellOutCostLocked("", nil)
	c.noteSellInDataChanged()
	c.invalidateKPICache()
	c.mu.Unlock()

	c.clearDerivedCaches()
}

// clearDerivedCaches drops rebuildable analytics/lookup caches under their own locks (never held with c.mu).
func (c *Client) clearDerivedCaches() {
	c.cpfrSnapMu.Lock()
	c.cpfrSnaps = nil
	c.cpfrSnapMu.Unlock()

	c.unitIdxMu.Lock()
	c.unitIdx = nil
	c.compScope = nil
	c.unitIdxMu.Unlock()

	c.knownChainsMu.Lock()
	c.knownChainsCache = nil
	c.knownChainsMu.Unlock()

	c.pmTok.mu.Lock()
	c.pmTok.byTenant = nil
	c.pmTok.mu.Unlock()

	c.derivedSI.mu.Lock()
	c.derivedSI.cache = nil
	c.derivedSI.slugs = nil
	c.derivedSI.mu.Unlock()

	c.precompute.mu.Lock()
	c.precompute.aggregates = nil
	c.precompute.payloads = nil
	c.precompute.payloadLRU = nil
	c.precompute.mu.Unlock()
}

func (c *Client) ensureSnapshotMapsLocked() {
	if c.workbookMeta == nil {
		c.workbookMeta = make(map[string]TenantWorkbookAnalytics)
	}
	if c.sellInRecords == nil {
		c.sellInRecords = make(map[string][]domain.SellInRecord)
	}
	if c.sellInFilename == nil {
		c.sellInFilename = make(map[string]string)
	}
	if c.sellInPlanRecords == nil {
		c.sellInPlanRecords = make(map[string][]domain.SellInRecord)
	}
	if c.targets == nil {
		c.targets = make(map[string][]domain.TargetRecord)
	}
	if c.productMaster == nil {
		c.productMaster = make(map[string]*domain.ProductMasterSummaryResponse)
	}
	if c.baselineProductMaster == nil {
		c.baselineProductMaster = make(map[string]*domain.ProductMasterSummaryResponse)
	}
	if c.productMasterByCode == nil {
		c.productMasterByCode = make(map[string]map[string]domain.ProductMasterItem)
	}
	if c.productMasterByBarcode == nil {
		c.productMasterByBarcode = make(map[string]map[string]domain.ProductMasterItem)
	}
	if c.productMasterByBarcodeCandidates == nil {
		c.productMasterByBarcodeCandidates = make(map[string]map[string][]domain.ProductMasterItem)
	}
	if c.productMasterByName == nil {
		c.productMasterByName = make(map[string]map[string]domain.ProductMasterItem)
	}
	if c.cleanedTenants == nil {
		c.cleanedTenants = make(map[string]bool)
	}
}
