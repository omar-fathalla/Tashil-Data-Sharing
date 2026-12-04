package domain

import "strings"

// ChainSalesTeamPlaceholder is stamped on Sell-In rows built from chain files (GP SOP exports and
// Sell-Out workbooks) that carry no rep column. It names a team, not a person.
const ChainSalesTeamPlaceholder = "فريق مبيعات السلاسل"

// IsRealSalesRep reports whether name is an actual rep from an uploaded file: not empty, not the
// chain-files placeholder and not an "unassigned" label.
func IsRealSalesRep(name string) bool {
	switch strings.TrimSpace(name) {
	case "", ChainSalesTeamPlaceholder, "غير محدد":
		return false
	}
	return true
}
