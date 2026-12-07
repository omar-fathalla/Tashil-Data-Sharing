package bigquery

import (
	"context"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const costSourceMasterListChainProfile = "master_list_chain_profile"

// chainDiscountStore keeps per-tenant chain discount profiles used by CPFR cost.
// It has its own lock so it can be read while c.mu is held.
type chainDiscountStore struct {
	mu       sync.RWMutex
	byTenant map[string]map[string]domain.ChainDiscountProfile
	fp       map[string]string // normTenant -> content fingerprint of the applied list

	// Cross-instance sync (chain_discounts_sync.go).
	// applyMu serializes SetChainDiscountProfiles; dataGen counts in-place Sell-In / Product Master
	// changes so a background re-enrichment can detect that its copy went stale.
	applyMu sync.Mutex
	dataGen atomic.Uint64

	syncMu  sync.Mutex
	src     ChainDiscountSource
	ttl     time.Duration
	checked map[string]time.Time
}

func (c *Client) chainDiscounts() *chainDiscountStore { return &c.chainDisc }

func normChainKey(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// SetChainDiscountProfiles replaces the tenant's profiles used by CPFR cost and the Sell-In
// waterfall, re-prices the tenant's in-memory Sell-In rows whose chain terms changed and invalidates
// any cached / precomputed analytics for that tenant.
//
// The new profiles are published first (own lock), so concurrent enrichment already sees them. Only
// rows of chains whose terms differ from the previous list are re-enriched, on a copy taken under the
// read lock; the result is swapped in under a short write lock, and discarded and recomputed when an
// upload or Product Master change landed in between.
func (c *Client) SetChainDiscountProfiles(tenantID string, profiles []domain.ChainDiscountProfile) {
	m := make(map[string]domain.ChainDiscountProfile, len(profiles))
	for _, p := range profiles {
		if k := normChainKey(p.Chain); k != "" {
			m[k] = p
		}
	}
	norm := normalizeTenantKey(tenantID)
	s := c.chainDiscounts()
	// Serializes appliers so a slower, older apply can never overwrite a newer one.
	s.applyMu.Lock()
	defer s.applyMu.Unlock()
	s.mu.Lock()
	if s.byTenant == nil {
		s.byTenant = map[string]map[string]domain.ChainDiscountProfile{}
	}
	if s.fp == nil {
		s.fp = map[string]string{}
	}
	old := s.byTenant[norm]
	s.byTenant[norm] = m
	s.fp[norm] = chainProfilesFingerprint(profiles)
	s.mu.Unlock()

	changed := changedChainKeys(old, m)
	if len(changed) == 0 {
		return
	}
	// Stored Sell-In rows carry VAT / discount fields derived at enrichment time; refresh them so
	// the new terms apply on the next load without a re-upload.
	c.reenrichSellInChains(norm, changed)
	c.repriceSellOutChains(norm, changed)
	c.invalidateKPICache() // also bumps the precomputed-layer source version
}

// repriceSellOutChains re-applies the chain terms to the tenant's in-memory Sell-Out cost and Pricing
// margin of the given chains.
func (c *Client) repriceSellOutChains(norm string, changed map[string]struct{}) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.repriceSellOutCostLocked(norm, func(chainKey string) bool {
		_, ok := changed[chainKey]
		return ok
	})
}

// repriceSellOutCostLocked recomputes the cost / margin of in-memory Sell-Out and Pricing rows from the
// current price list and chain terms (item matched by its code; rows without one keep their cost).
// norm "" covers every tenant; include filters by enrichmentChainKey (nil = every chain).
// Callers hold c.mu for writing.
func (c *Client) repriceSellOutCostLocked(norm string, include func(chainKey string) bool) {
	keep := func(tenant, chain string) (string, bool) {
		t := normalizeTenantKey(tenant)
		if norm != "" && t != norm {
			return t, false
		}
		return t, include == nil || include(enrichmentChainKey("", chain, false))
	}
	for i := range c.records {
		r := &c.records[i]
		t, ok := keep(r.TenantID, r.RetailerChain)
		if !ok {
			continue
		}
		if pm, found := c.productMasterByCode[t][domain.NormalizeItemCode(r.ItemCode)]; found {
			domain.ApplySellOutCost(r, c.sellOutUnitCost(t, r.RetailerChain, pm), c.productMasterEffectiveFromLocked(t))
		}
	}
	for i := range c.pricingItems {
		it := &c.pricingItems[i]
		tenant := it.TenantID
		if tenant == "" {
			tenant = "tenant-adeco"
		}
		t, ok := keep(tenant, it.RetailerChain)
		if !ok {
			continue
		}
		if pm, found := c.productMasterByCode[t][domain.NormalizeItemCode(it.ItemCode)]; found {
			applyPricingCost(it, c.sellOutUnitCost(t, it.RetailerChain, pm))
		}
	}
}

func sameProfileTerms(a, b domain.ChainDiscountProfile) bool {
	if a.InvoiceDiscountPct != b.InvoiceDiscountPct || a.AdditionalDiscountPct != b.AdditionalDiscountPct {
		return false
	}
	if (a.VATRatePct == nil) != (b.VATRatePct == nil) {
		return false
	}
	return a.VATRatePct == nil || *a.VATRatePct == *b.VATRatePct
}

// changedChainKeys returns the normalized chain keys that were added, removed or whose terms differ.
func changedChainKeys(old, next map[string]domain.ChainDiscountProfile) map[string]struct{} {
	changed := map[string]struct{}{}
	for k, n := range next {
		if o, ok := old[k]; !ok || !sameProfileTerms(o, n) {
			changed[k] = struct{}{}
		}
	}
	for k := range old {
		if _, ok := next[k]; !ok {
			changed[k] = struct{}{}
		}
	}
	return changed
}

// sellInRowChainKey is the key enrichSellInRecordLocked looks the row's profile up by.
func sellInRowChainKey(rules []customerChainRule, r *domain.SellInRecord) string {
	k := normChainKey(resolveSellInChainFromCustomer(rules, r.CustomerName, r.RetailerChain))
	if k == "" {
		return "fathalla"
	}
	return k
}

const reenrichMaxAttempts = 3

// reenrichBeforeSwapHook runs between the lock-free compute and the swap. Tests use it to let an
// upload or a reader land in that window.
var reenrichBeforeSwapHook func()

// noteSellInDataChanged marks that stored Sell-In rows or the Product Master lookups were changed in
// place. Callers hold c.mu for writing.
func (c *Client) noteSellInDataChanged() { c.chainDisc.dataGen.Add(1) }

func sameSellInBacking(a, b []domain.SellInRecord) bool {
	return len(a) == len(b) && (len(a) == 0 || &a[0] == &b[0])
}

// reenrichSellInChains re-prices the tenant's Sell-In rows belonging to the given chains. The work is
// done on copies under the read lock and swapped in under a short write lock when nothing else
// changed the Sell-In rows meanwhile; after repeated conflicts it re-enriches in place.
func (c *Client) reenrichSellInChains(norm string, changed map[string]struct{}) {
	rules := activeCustomerChainRules()
	for attempt := 0; attempt < reenrichMaxAttempts; attempt++ {
		c.mu.RLock()
		gen, ver := c.chainDisc.dataGen.Load(), c.precompute.sourceVersion.Load()
		base := c.sellInRecords[norm]
		var idx []int
		var rows []domain.SellInRecord
		for i := range base {
			if _, ok := changed[sellInRowChainKey(rules, &base[i])]; ok {
				idx = append(idx, i)
				rows = append(rows, base[i])
			}
		}
		for i := range rows {
			c.enrichSellInRecordLocked(&rows[i])
		}
		c.mu.RUnlock()
		if len(idx) == 0 {
			return
		}
		if reenrichBeforeSwapHook != nil {
			reenrichBeforeSwapHook()
		}

		c.mu.Lock()
		cur := c.sellInRecords[norm]
		if c.chainDisc.dataGen.Load() == gen && c.precompute.sourceVersion.Load() == ver && sameSellInBacking(cur, base) {
			for k, i := range idx {
				cur[i] = rows[k]
			}
			c.mu.Unlock()
			return
		}
		c.mu.Unlock()
	}

	c.mu.Lock()
	cur := c.sellInRecords[norm]
	for i := range cur {
		if _, ok := changed[sellInRowChainKey(rules, &cur[i])]; ok {
			c.enrichSellInRecordLocked(&cur[i])
		}
	}
	c.mu.Unlock()
}

// ChainDiscountProfilesSnapshot returns the tenant's applied profiles (after syncing the shared store).
func (c *Client) ChainDiscountProfilesSnapshot(ctx context.Context, tenantID string) []domain.ChainDiscountProfile {
	c.syncChainDiscounts(ctx, tenantID)
	s := c.chainDiscounts()
	s.mu.RLock()
	defer s.mu.RUnlock()
	m := s.byTenant[normalizeTenantKey(tenantID)]
	out := make([]domain.ChainDiscountProfile, 0, len(m))
	for _, p := range m {
		out = append(out, p)
	}
	sort.Slice(out, func(i, j int) bool { return normChainKey(out[i].Chain) < normChainKey(out[j].Chain) })
	return out
}

// chainDiscountProfilesOf is a copy of the tenant's saved profiles keyed by normalized chain.
func (c *Client) chainDiscountProfilesOf(normTenant string) map[string]domain.ChainDiscountProfile {
	s := c.chainDiscounts()
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := make(map[string]domain.ChainDiscountProfile, len(s.byTenant[normTenant]))
	for k, p := range s.byTenant[normTenant] {
		out[k] = p
	}
	return out
}

// chainDiscountProfile returns the profile for a chain, if one is saved.
func (c *Client) chainDiscountProfile(normTenant, chain string) (domain.ChainDiscountProfile, bool) {
	s := c.chainDiscounts()
	s.mu.RLock()
	defer s.mu.RUnlock()
	p, ok := s.byTenant[normTenant][normChainKey(chain)]
	return p, ok
}

// ChainsWithoutDiscountProfile returns, sorted and de-duplicated, the chain keys among chains (raw
// names; "" is the tenant's own chain) that have no saved profile, so their cost and Sell-In terms use
// the defaults. Pages show these as a visible note instead of silently using the defaults.
func (c *Client) ChainsWithoutDiscountProfile(tenantID string, chains []string) []string {
	c.syncChainDiscounts(context.Background(), tenantID)
	return c.chainsWithoutProfile(normalizeTenantKey(tenantID), chains)
}

func (c *Client) chainsWithoutProfile(normTenant string, chains []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, raw := range chains {
		k := enrichmentChainKey("", raw, false)
		if k == "" || seen[k] {
			continue
		}
		seen[k] = true
		if _, ok := c.chainDiscountProfile(normTenant, k); !ok {
			out = append(out, k)
		}
	}
	sort.Strings(out)
	return out
}

// defaultVATRate is the VAT used when neither the chain profile nor the Product Master sets one.
const defaultVATRate = domain.DefaultChainVATRatePct / 100.0

// productMasterVATRate is the Product Master "نسبة الضريبة" column as a fraction (14% when unset).
func productMasterVATRate(pm domain.ProductMasterItem, pmOk bool) float64 {
	if pmOk && pm.VATRate > 0 {
		if pm.VATRate > 1.0 {
			return pm.VATRate / 100.0
		}
		return pm.VATRate
	}
	return defaultVATRate
}

// chainVATRate resolves the VAT fraction. Precedence: the chain's saved rate, else the Product
// Master column, else 14%.
func chainVATRate(prof domain.ChainDiscountProfile, hasProf bool, pm domain.ProductMasterItem, pmOk bool) float64 {
	if hasProf {
		if v, ok := prof.VATRate(); ok {
			return v
		}
	}
	return productMasterVATRate(pm, pmOk)
}

// chainCostTermsOf is domain.ChainCostTermsFor with the cost VAT precedence of chainVATRate (the
// chain's saved rate, else the Product Master column, else 14%).
func chainCostTermsOf(prof domain.ChainDiscountProfile, hasProf bool, pm domain.ProductMasterItem, pmOk bool) domain.ChainCostTerms {
	t := domain.ChainCostTermsFor(prof, hasProf)
	t.VATRate = chainVATRate(prof, hasProf, pm, pmOk)
	return t
}

// chainCostTerms are the cost terms of one item sold by a chain: the chain's saved profile, else the
// defaults. chain is a raw chain name ("" = the tenant's own chain, see enrichmentChainKey).
func (c *Client) chainCostTerms(normTenant, chain string, pm domain.ProductMasterItem, pmOk bool) domain.ChainCostTerms {
	prof, ok := c.chainDiscountProfile(normTenant, enrichmentChainKey("", chain, false))
	return chainCostTermsOf(prof, ok, pm, pmOk)
}

// SellOutCostTerms are a chain's cost terms for one Product Master item, after syncing the shared
// profile store (ingestion.ChainTermsResolver).
func (c *Client) SellOutCostTerms(tenantID, chain string, pm domain.ProductMasterItem) domain.ChainCostTerms {
	c.syncChainDiscounts(context.Background(), tenantID)
	return c.chainCostTerms(normalizeTenantKey(tenantID), chain, pm, true)
}

// sellOutUnitCost is the retailer's net unit cost excl. VAT (3 dp) of a Product Master item sold by a
// chain: K × (1 − invoice%) × (1 − extra%).
func (c *Client) sellOutUnitCost(normTenant, chain string, pm domain.ProductMasterItem) float64 {
	return c.chainCostTerms(normTenant, chain, pm, true).ChainNetUnitCostExclVAT(pm)
}
