package domain

import (
	"fmt"
	"sort"
	"strings"
)

// TargetOverlapWarning flags full-year targets of the same type, chain and year whose branch/category
// scopes intersect; adding them up counts the same sales more than once.
type TargetOverlapWarning struct {
	TargetType            string   `json:"target_type"`
	RetailerChain         string   `json:"retailer_chain"`
	Year                  int      `json:"year"`
	TargetIDs             []string `json:"target_ids"`
	TotalTargetRevenueEGP float64  `json:"total_target_revenue_egp"`
	Message               string   `json:"message"`
}

func overlapScope(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	switch s {
	case "", "all", "الكل", "كل الفروع", "كل الفئات":
		return ""
	}
	return s
}

// scopesIntersect reports whether two branch (or category) scopes can cover the same sales; an empty
// scope means "all".
func scopesIntersect(a, b string) bool {
	return a == "" || b == "" || a == b
}

// TargetOverlapWarnings returns one warning per type/chain/year with two or more full-year (Month 0)
// targets whose scopes intersect, e.g. an all-branches target next to a market-share target for some
// branches. Derived Sell-In records are skipped: they mirror their Sell-Out source.
func TargetOverlapWarnings(targets []TargetRecord) []TargetOverlapWarning {
	type key struct {
		typ, chain string
		year       int
	}
	groups := map[key][]TargetRecord{}
	var order []key
	for _, t := range targets {
		if t.Month != 0 || t.Year <= 0 || t.Derived {
			continue
		}
		k := key{
			typ:   strings.ToLower(strings.TrimSpace(t.TargetType)),
			chain: strings.ToLower(strings.TrimSpace(t.RetailerChain)),
			year:  t.Year,
		}
		if _, seen := groups[k]; !seen {
			order = append(order, k)
		}
		groups[k] = append(groups[k], t)
	}
	var out []TargetOverlapWarning
	for _, k := range order {
		g := groups[k]
		overlapping := map[int]bool{}
		for i := 0; i < len(g); i++ {
			for j := i + 1; j < len(g); j++ {
				if scopesIntersect(overlapScope(g[i].BranchName), overlapScope(g[j].BranchName)) &&
					scopesIntersect(overlapScope(g[i].Category), overlapScope(g[j].Category)) {
					overlapping[i], overlapping[j] = true, true
				}
			}
		}
		if len(overlapping) == 0 {
			continue
		}
		ids := make([]string, 0, len(overlapping))
		total := 0.0
		for i := range overlapping {
			ids = append(ids, g[i].ID)
			total += g[i].TargetRevenueEGP
		}
		sort.Strings(ids)
		chainName := strings.TrimSpace(g[0].ChainDisplayName)
		if chainName == "" {
			chainName = g[0].RetailerChain
		}
		out = append(out, TargetOverlapWarning{
			TargetType:            k.typ,
			RetailerChain:         g[0].RetailerChain,
			Year:                  k.year,
			TargetIDs:             ids,
			TotalTargetRevenueEGP: total,
			Message: fmt.Sprintf("فيه %d تارجت سنوي متداخلين لـ %s سنة %d — الإجمالي بيحسب نفس المبيعات أكتر من مرة",
				len(ids), chainName, k.year),
		})
	}
	return out
}
