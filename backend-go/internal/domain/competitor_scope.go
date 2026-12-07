package domain

import (
	"fmt"
	"strconv"
	"strings"
)

// CompetitorChainOnlyNoteAR is shown wherever a branch filter is active next to competitor or
// market-share numbers of a LEGACY period. Legacy competitor rows hold each product-month as a
// single row on one branch, so competitor / market / full-market figures are only correct summed
// over the whole chain; per-branch values would be wrong. A branch-level period (CompetitorScope
// "branch" on every competitor row) never shows it (see docs/COMPETITOR_CHAIN_LEVEL_DATA.md).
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

// CompetitorScopeBranch marks a competitor row that is one real branch (or the unallocated gap row
// of a branch-level file). An empty scope is a legacy row: the competitor total of a product-month
// stored on the best-selling branch.
const CompetitorScopeBranch = "branch"

// IsCompetitorFact is true for a competitor (not own-brand) Sell-Out row. A blank supplier counts as
// own, the same rule every query uses.
func IsCompetitorFact(f SellOutFact) bool {
	return !f.IsOwnBrand && strings.TrimSpace(f.Supplier) != ""
}

// CompetitorRowIsBranch reports whether one stored competitor row is branch-level.
func CompetitorRowIsBranch(scope string) bool {
	return strings.EqualFold(strings.TrimSpace(scope), CompetitorScopeBranch)
}

// CompetitorBranchLevel is true only when the chain-month has at least one competitor row and every
// competitor row in it has CompetitorScope "branch". A legacy or mixed chain-month is false. Callers
// that need it for many lookups should build a CompetitorScopeIndex once per dataset load.
func CompetitorBranchLevel(facts []SellOutFact, chain, month string) bool {
	return NewCompetitorScopeIndex(facts).BranchLevel(chain, month)
}

// CompetitorScopeIndex answers "is the competitor data of this chain x month branch-level" in O(1).
// It is built once per dataset load from the stored facts.
type CompetitorScopeIndex struct {
	// state per chain|month: 1 = branch only, 2 = at least one legacy row (legacy or mixed).
	state  map[string]uint8
	chains map[string]bool
}

func competitorScopeKey(chain, month string) string {
	return CanonicalChainKey(chain) + "|" + month
}

// NewCompetitorScopeIndex scans the facts once.
func NewCompetitorScopeIndex(facts []SellOutFact) *CompetitorScopeIndex {
	ix := &CompetitorScopeIndex{state: map[string]uint8{}, chains: map[string]bool{}}
	for i := range facts {
		f := &facts[i]
		if !IsCompetitorFact(*f) || len(f.TransactionDate) < 7 {
			continue
		}
		ix.Note(f.RetailerChain, f.TransactionDate[:7], CompetitorRowIsBranch(f.CompetitorScope))
	}
	return ix
}

// Note records one competitor row. It is exported so loaders that already iterate every row can
// build the index without a second pass.
func (ix *CompetitorScopeIndex) Note(chain, month string, branch bool) {
	if ix.state == nil {
		ix.state = map[string]uint8{}
		ix.chains = map[string]bool{}
	}
	k := competitorScopeKey(chain, month)
	if !branch {
		ix.state[k] = 2
	} else if ix.state[k] == 0 {
		ix.state[k] = 1
	}
	ix.chains[CanonicalChainKey(chain)] = true
}

// HasCompetitors is true when the chain-month holds any competitor row.
func (ix *CompetitorScopeIndex) HasCompetitors(chain, month string) bool {
	return ix != nil && ix.state[competitorScopeKey(chain, month)] != 0
}

// BranchLevel is the per chain x month capability: at least one competitor row and all of them
// branch-level.
func (ix *CompetitorScopeIndex) BranchLevel(chain, month string) bool {
	return ix != nil && ix.state[competitorScopeKey(chain, month)] == 1
}

// BranchLevelPeriod is true when the whole requested period is branch-level: at least one month of
// the period holds competitor rows and every month that does is branch-level. Months without any
// competitor row do not count against the period. An empty chain means every chain with data; an
// empty month list means every month on record.
func (ix *CompetitorScopeIndex) BranchLevelPeriod(chain string, months []string) bool {
	if ix == nil || len(ix.state) == 0 {
		return false
	}
	chains := []string{CanonicalChainKey(chain)}
	if chains[0] == "" {
		chains = chains[:0]
		for c := range ix.chains {
			chains = append(chains, c)
		}
	}
	seen := false
	check := func(c, m string) bool {
		switch ix.state[c+"|"+m] {
		case 1:
			seen = true
		case 2:
			return false
		}
		return true
	}
	if len(months) == 0 {
		for k, st := range ix.state {
			for _, c := range chains {
				if len(k) > len(c) && k[:len(c)+1] == c+"|" {
					if st == 2 {
						return false
					}
					seen = true
				}
			}
		}
		return seen
	}
	for _, c := range chains {
		for _, m := range months {
			if !check(c, m) {
				return false
			}
		}
	}
	return seen
}

// MonthsBetween expands a start/end date filter (YYYY-MM-DD or YYYY-MM, either may be empty) into
// YYYY-MM months. An open end defaults to a wide window; months without data never count against a
// period. It returns nil for a malformed bound.
func MonthsBetween(start, end string) []string {
	lo, hi := "2000-01", "2100-12"
	if len(start) >= 7 {
		lo = start[:7]
	}
	if len(end) >= 7 {
		hi = end[:7]
	}
	y, e1 := strconv.Atoi(lo[:4])
	m, e2 := strconv.Atoi(lo[5:7])
	hy, e3 := strconv.Atoi(hi[:4])
	hm, e4 := strconv.Atoi(hi[5:7])
	if e1 != nil || e2 != nil || e3 != nil || e4 != nil || m < 1 || m > 12 || hm < 1 || hm > 12 {
		return nil
	}
	var out []string
	for y < hy || (y == hy && m <= hm) {
		out = append(out, fmt.Sprintf("%04d-%02d", y, m))
		if m++; m > 12 {
			y, m = y+1, 1
		}
	}
	return out
}
