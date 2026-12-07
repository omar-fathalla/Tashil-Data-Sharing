package bigquery

import (
	"strings"
	"unicode"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Product Master attribution for Sell-Out and Pricing rows.
//
// A code, barcode or identical-name match is an identity and is applied as before. A scored fuzzy name
// match is a guess: it is applied only when the raw name carries nothing the matched item lacks, and then
// the row stays flagged «suggested». A guess that fails that check, or a guess for a row that carries a
// retail barcode of its own the price list does not know, is never applied (no item code, cost, margin or
// price): it is kept as a suggestion for review, as Sell-In does.

const (
	itemMatchSuggested = "suggested"
)

// ProductMasterAttribution is the Product Master outcome for one raw Sell-Out or Pricing row.
//   - Applied: Item drives item code, official name, pack size, price and cost. Fuzzy marks a name guess.
//   - Suggested: an unconfirmed candidate that is NOT applied (it prices nothing).
type ProductMasterAttribution struct {
	Item      domain.ProductMasterItem
	Applied   bool
	Fuzzy     bool
	Suggested *domain.ProductMasterItem
}

// pmNameNoise are words that never tell two products apart (pack and promo wording).
var pmNameNoise = map[string]bool{
	"منظف": true, "غسيل": true, "عبوه": true, "عبوة": true, "جديد": true, "جديده": true, "الجديد": true,
	"سائل": true, "شركه": true, "ادكو": true, "لتر": true, "جم": true, "كجم": true, "مل": true,
	"عادي": true, "عادى": true, "قطعه": true, "عدد": true, "عرض": true, "هديه": true, "خصم": true,
	"باكدج": true, "مجان": true, "مجانا": true, "شرنك": true, "شنطه": true, "خاص": true, "اصلي": true,
	"الاصلي": true, "من": true, "في": true, "مع": true, "و": true, "+": true, "x": true, "×": true,
}

func pmTokenIsNumeric(t string) bool {
	if t == "" {
		return false
	}
	for _, r := range t {
		if !unicode.IsDigit(r) && r != '.' {
			return false
		}
	}
	return true
}

func pmStripArticle(t string) string {
	if r := []rune(t); len(r) > 4 && strings.HasPrefix(t, "ال") {
		return string(r[2:])
	}
	return t
}

func pmWithinOneEdit(a, b string) bool {
	ra, rb := []rune(a), []rune(b)
	if len(ra) < len(rb) {
		ra, rb = rb, ra
	}
	if len(ra)-len(rb) > 1 {
		return false
	}
	i, j, edits := 0, 0, 0
	for i < len(ra) && j < len(rb) {
		if ra[i] == rb[j] {
			i++
			j++
			continue
		}
		edits++
		if edits > 1 {
			return false
		}
		switch {
		case len(ra) == len(rb):
			i++
			j++
		default:
			i++
		}
	}
	return edits+(len(ra)-i)+(len(rb)-j) <= 1
}

// pmRawTokenInItem reports whether a raw-name word appears in the item's name, tolerating the article,
// a one-letter spelling slip on longer words, and a word that contains the other.
func pmRawTokenInItem(t string, itemTokens []string) bool {
	st := pmStripArticle(t)
	for _, it := range itemTokens {
		if it == t {
			return true
		}
		si := pmStripArticle(it)
		if si == st {
			return true
		}
		ls, li := len([]rune(st)), len([]rune(si))
		if ls >= 4 && li >= 4 && (strings.HasPrefix(si, st) || strings.HasPrefix(st, si)) {
			return true
		}
		if ls >= 5 && li >= 5 && pmWithinOneEdit(st, si) {
			return true
		}
	}
	return false
}

// pmDistinguishingTokensMissing lists the words of the raw name that tell products apart (flavour,
// variant, line) and are absent from the item's official name.
func pmDistinguishingTokensMissing(rawName string, pm domain.ProductMasterItem) []string {
	rawTokens := normalizeArabicFMCGTokens(rawName)
	if len(rawTokens) == 0 {
		return nil
	}
	itemTokens := normalizeArabicFMCGTokens(pm.OfficialName)
	var missing []string
	for _, t := range rawTokens {
		if pmNameNoise[t] || pmTokenIsNumeric(t) {
			continue
		}
		if extractCanonicalBrand("", []string{t}) != "" {
			continue
		}
		if !pmRawTokenInItem(t, itemTokens) {
			missing = append(missing, t)
		}
	}
	return missing
}

// attributeProductMasterLocked resolves a raw Sell-Out or Pricing row. Identity matches are applied as
// before; a fuzzy guess is applied only when it passes pmDistinguishingTokensMissing and the row has no
// foreign barcode.
func (c *Client) attributeProductMasterLocked(tenantID, itemCode, barcode, rawName string, casePrice, unitPrice float64) ProductMasterAttribution {
	pm, kind, ok := c.lookupProductMasterKindLocked(tenantID, itemCode, barcode, rawName, "", casePrice, unitPrice)
	if !ok {
		return ProductMasterAttribution{}
	}
	if kind != pmMatchFuzzy {
		return ProductMasterAttribution{Item: pm, Applied: true}
	}
	normTenant := normalizeTenantKey(tenantID)
	if c.sellOutHasForeignBarcodeLocked(normTenant, barcode) || len(pmDistinguishingTokensMissing(rawName, pm)) > 0 {
		cand := pm
		return ProductMasterAttribution{Suggested: &cand}
	}
	return ProductMasterAttribution{Item: pm, Applied: true, Fuzzy: true}
}

// AttributeProductMaster is the exported form of attributeProductMasterLocked for ingestion.
func (c *Client) AttributeProductMaster(tenantID, itemCode, barcode, rawName string) ProductMasterAttribution {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.attributeProductMasterLocked(tenantID, itemCode, barcode, rawName, 0, 0)
}

// setSellOutMatchFlags records how a Sell-Out row was matched; exact matches carry no flag.
func setSellOutMatchFlags(r *domain.SellOutFact, a ProductMasterAttribution) {
	r.ItemMatchStatus, r.SuggestedItemCode, r.SuggestedItemName = "", "", ""
	switch {
	case a.Applied && a.Fuzzy:
		r.ItemMatchStatus = itemMatchSuggested
	case a.Suggested != nil:
		r.ItemMatchStatus = itemMatchSuggested
		r.SuggestedItemCode, r.SuggestedItemName = a.Suggested.ItemCode, a.Suggested.OfficialName
	}
}

func setPricingMatchFlags(r *domain.PricingComplianceItem, a ProductMasterAttribution) {
	r.ItemMatchStatus, r.SuggestedItemCode, r.SuggestedItemName = "", "", ""
	switch {
	case a.Applied && a.Fuzzy:
		r.ItemMatchStatus = itemMatchSuggested
	case a.Suggested != nil:
		r.ItemMatchStatus = itemMatchSuggested
		r.SuggestedItemCode, r.SuggestedItemName = a.Suggested.ItemCode, a.Suggested.OfficialName
	}
}
