package bigquery

import "github.com/tashil/data-sharing/backend/internal/domain"

// SellOutStoreRegion is the Store Matrix region of a Sell-Out store ("شرق الإسكندرية", ...).
// The unallocated bucket belongs to no region and returns "".
func SellOutStoreRegion(storeID, storeName string) string {
	if domain.IsUnallocatedStore(storeID, storeName) {
		return ""
	}
	return storeMatrixRegion(storeID, storeName)
}

// SellInRecordRegion is the region of a Sell-In row's customer branch, using the same rule as the
// returns report (sellin_returns.go). Rows without a branch return "".
func SellInRecordRegion(r domain.SellInRecord) string {
	if isUnallocatedSellIn(r) {
		return ""
	}
	return sellInRegionOf(r)
}
