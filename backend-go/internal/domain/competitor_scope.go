package domain

// CompetitorChainOnlyNoteAR is shown wherever a branch filter is active next to competitor or
// market-share numbers. The wide-matrix parser stores each competitor product-month as a single
// row on one branch, so competitor / market / full-market figures are only correct summed over the
// whole chain; per-branch values would be wrong (see docs/COMPETITOR_CHAIN_LEVEL_DATA.md).
const CompetitorChainOnlyNoteAR = "بيانات المنافسين متاحة على مستوى السلسلة فقط"

// CompetitorBranchUnavailableAR is the Ask-data answer when a question asks for competitor or
// market data of one branch.
const CompetitorBranchUnavailableAR = CompetitorChainOnlyNoteAR + ". لا تتوفر أرقام المنافسين أو الحصة السوقية لفرع بعينه، ويمكن عرضها على مستوى السلسلة بدون تحديد فرع."

// IsOwnSupplierFilter is true for the Sell-Out supplier filter values that mean own-brand rows only.
func IsOwnSupplierFilter(s string) bool {
	switch normalizedFilter(s) {
	case "", "own", "أصناف الشركة فقط":
		return true
	}
	return false
}

// IsAllMarketSupplierFilter is true for the supplier filter values that mean every supplier
// (own and competitors).
func IsAllMarketSupplierFilter(s string) bool {
	switch normalizedFilter(s) {
	case "all", "all_market", "الكل", "السوق الكامل (شامل المنافسين)":
		return true
	}
	return false
}
