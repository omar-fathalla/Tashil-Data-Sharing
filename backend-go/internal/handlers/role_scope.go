package handlers

import (
	"net/http"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

// costRoles may see factory cost, invoice discounts, retailer gross profit and margin. Every other
// role gets those fields zeroed (records, product master, pricing, analytics aggregates) or hidden
// (CPFR HideFinancials). Pending owner confirmation of the list (Batch B, X4).
var costRoles = map[domain.UserRole]bool{
	domain.RoleSuperAdmin:           true,
	domain.RoleVendorAdmin:          true,
	domain.RoleNationalSalesManager: true,
	domain.RoleExecutive:            true,
	domain.RoleAdmin:                true, // legacy alias of vendor_admin
}

func canSeeCost(role domain.UserRole) bool {
	return costRoles[role]
}

// requestCanSeeCost uses the effective claims, so a super admin previewing a role sees what that role
// sees. Requests without claims (internal callers, handler unit tests) are not redacted.
func requestCanSeeCost(r *http.Request) bool {
	c, ok := middleware.GetUserClaims(r.Context())
	if !ok || c == nil {
		return true
	}
	return canSeeCost(c.Role)
}

const (
	scopeUnassignedMsg = "حسابك مش متحدد له سلسلة أو منطقة. كلم مدير الشركة يحددها."
	scopedRoleDenyMsg  = "الصفحة دي مش متاحة لحسابات السلاسل أو المناطق."
)

// readScope returns the chain / region the caller is pinned to ("" = unscoped). A chain KAM or field
// supervisor whose account has no chain / region gets 403 rather than every chain's data.
func readScope(w http.ResponseWriter, r *http.Request) (chain, region string, ok bool) {
	chain, region = middleware.ScopeFromClaims(r.Context())
	if chain == middleware.ScopeUnassigned || region == middleware.ScopeUnassigned {
		writeErr(w, http.StatusForbidden, scopeUnassignedMsg)
		return "", "", false
	}
	return chain, region, true
}

// rejectScopedRoles answers 403 for chain KAMs and field supervisors on tenant-wide endpoints whose
// rows cannot be attributed to one chain or region (data-quality issues, customer registry, ...).
func rejectScopedRoles(w http.ResponseWriter, r *http.Request) bool {
	chain, region := middleware.ScopeFromClaims(r.Context())
	if chain != "" || region != "" {
		writeErr(w, http.StatusForbidden, scopedRoleDenyMsg)
		return true
	}
	return false
}

// scopedChain returns the pinned chain when there is one; the requested chain otherwise. A query
// value can narrow an unscoped caller but never widen a scoped one.
func scopedChain(requested, scope string) string {
	if scope != "" {
		return scope
	}
	return requested
}

func sameChain(a, b string) bool {
	ka, kb := domain.CanonicalChainKey(a), domain.CanonicalChainKey(b)
	return ka != "" && ka == kb
}

func keepChainShares(in []domain.ChainShareSummary, chain string) []domain.ChainShareSummary {
	out := make([]domain.ChainShareSummary, 0, 1)
	for _, s := range in {
		if sameChain(s.RetailerChain, chain) {
			out = append(out, s)
		}
	}
	return out
}

// regionMemo caches store → region lookups (branchnorm resolution is not free per row).
type regionMemo map[string]string

func (m regionMemo) sellOut(storeID, storeName string) string {
	k := storeID + "\x00" + storeName
	reg, ok := m[k]
	if !ok {
		reg = bigquery.SellOutStoreRegion(storeID, storeName)
		m[k] = reg
	}
	return reg
}

func filterSellOutByRegion(facts []domain.SellOutFact, region string) []domain.SellOutFact {
	memo := regionMemo{}
	out := make([]domain.SellOutFact, 0, len(facts))
	for _, f := range facts {
		if memo.sellOut(f.StoreID, f.StoreName) == region {
			out = append(out, f)
		}
	}
	return out
}

func filterSellInByRegion(recs []domain.SellInRecord, region string) []domain.SellInRecord {
	out := make([]domain.SellInRecord, 0, len(recs))
	for _, rec := range recs {
		if bigquery.SellInRecordRegion(rec) == region {
			out = append(out, rec)
		}
	}
	return out
}

func filterPricingByRegion(items []domain.PricingComplianceItem, region string) []domain.PricingComplianceItem {
	memo := regionMemo{}
	out := make([]domain.PricingComplianceItem, 0, len(items))
	for _, it := range items {
		if memo.sellOut("", it.StoreName) == region {
			out = append(out, it)
		}
	}
	return out
}

func redactSellOutFactCost(f *domain.SellOutFact) {
	f.FactoryUnitCost = 0
	f.NetCartonInvoiceCost = 0
	f.InvoiceDiscountPct = 0
	f.TotalFactoryCost = 0
	f.RetailerGrossProfit = 0
	f.RetailerMarginPct = 0
}

func redactSKUSummaryCost(s *domain.SellOutSKUSummary) {
	s.FactoryUnitCost = 0
	s.NetCartonInvoiceCost = 0
	s.InvoiceDiscountPct = 0
	s.TotalFactoryCost = 0
	s.RetailerGrossProfit = 0
	s.RetailerMarginPct = 0
	if s.PriceStatus == "below_cost" {
		switch {
		case s.PriceDeltaPct <= -5.0:
			s.PriceStatus = "promo_discount"
		case s.PriceDeltaPct >= 5.0:
			s.PriceStatus = "above_rsp"
		default:
			s.PriceStatus = "compliant"
		}
	}
}

func redactRecordsCost(resp *PaginatedRecordsResponse) {
	resp.TotalFactoryCost = 0
	resp.TotalRetailerGrossProfit = 0
	resp.AvgRetailerMarginPct = 0
	resp.ChainsWithoutDiscountProfile = nil
	// The page can alias the repository's rows, so it is copied before editing.
	if page, ok := resp.Records.([]domain.SellOutFact); ok {
		cp := make([]domain.SellOutFact, len(page))
		copy(cp, page)
		for i := range cp {
			redactSellOutFactCost(&cp[i])
		}
		resp.Records = cp
	}
	for i := range resp.SKUSummaries {
		redactSKUSummaryCost(&resp.SKUSummaries[i])
	}
}

// redactPricingCost returns a copy of items without cost and margin (items can alias cached rows).
func redactPricingCost(items []domain.PricingComplianceItem) []domain.PricingComplianceItem {
	cp := make([]domain.PricingComplianceItem, len(items))
	copy(cp, items)
	for i := range cp {
		cp[i].FactoryUnitCost = 0
		cp[i].RetailerMarginPct = 0
	}
	return cp
}

func redactProductMasterItemCost(it *domain.ProductMasterItem) {
	it.InvoiceDiscountPct = 0
	it.ExtraDiscountPct = 0
	it.NetUnitInvoiceCost = 0
	it.NetCartonInvoiceCost = 0
	it.PrevNetUnitInvoiceCost = 0
	it.PrevNetCartonInvoiceCost = 0
}

// scopeProductMasterItem hides other chains from a chain KAM: the active-chains list keeps only the
// assigned chain, and point-of-sale totals (summed over every chain) are cleared.
func scopeProductMasterItem(it *domain.ProductMasterItem, chain string) {
	kept := make([]string, 0, 1)
	for _, c := range it.ActiveChains {
		if sameChain(c, chain) {
			kept = append(kept, c)
		}
	}
	it.ActiveChains = kept
	it.TotalPOSUnitsSold = 0
	it.TotalPOSCartonsSold = 0
	it.TotalPOSRevenue = 0
	it.AvgRetailSellingPrice = 0
}

// applyProductMasterRoleView returns a copy of summary with cost and other-chain data removed for the
// caller's role. The repository may share item slices, so they are copied before editing.
func applyProductMasterRoleView(summary *domain.ProductMasterSummaryResponse, chain string, showCost bool) *domain.ProductMasterSummaryResponse {
	if summary == nil || (showCost && chain == "") {
		return summary
	}
	out := *summary
	edit := func(items []domain.ProductMasterItem) []domain.ProductMasterItem {
		if items == nil {
			return nil
		}
		cp := make([]domain.ProductMasterItem, len(items))
		copy(cp, items)
		for i := range cp {
			if !showCost {
				redactProductMasterItemCost(&cp[i])
			}
			if chain != "" {
				scopeProductMasterItem(&cp[i], chain)
			}
		}
		return cp
	}
	if !showCost {
		out.DefaultDiscountPct = 0
	}
	out.Items = edit(summary.Items)
	out.SupplementalPOSItems = edit(summary.SupplementalPOSItems)
	return &out
}
