package domain

import (
	"regexp"
	"strings"
)

// qaNameRe matches names that start with "QA" as a word: "QA", "QA Test …", "qa_test", "QA-…",
// "QA عميل تجريبي". "Qatar" or "Qaha" do not match.
var qaNameRe = regexp.MustCompile(`(?i)^\s*qa(?:[^a-z0-9]|$)`)

// QANameSQLPattern is qaNameRe for BigQuery REGEXP_CONTAINS over LOWER(name).
const QANameSQLPattern = `^\s*qa([^a-z0-9]|$)`

// IsQATestName reports whether a chain or item name is QA test data.
func IsQATestName(name string) bool { return qaNameRe.MatchString(name) }

// HidesQATestData reports whether a tenant's QA test chains/items are hidden from every list and
// total. The rows stay in storage; they are only filtered out when served.
func HidesQATestData(tenantID string) bool {
	t := strings.ToLower(strings.TrimSpace(tenantID))
	return t == "tenant-adeco" || t == "adeco"
}

// IsQATestSellOut reports whether a Sell-Out row belongs to a QA chain or QA item.
func IsQATestSellOut(f SellOutFact) bool {
	return IsQATestName(f.RetailerChain) || IsQATestName(f.SKUName) || IsQATestName(f.RetailerRawSKUName)
}

// IsQATestSellIn reports whether a Sell-In row belongs to a QA chain, QA customer or QA item.
func IsQATestSellIn(r SellInRecord) bool {
	return IsQATestName(r.RetailerChain) || IsQATestName(r.CustomerName) || IsQATestName(r.ItemName)
}

// IsQATestChain reports whether a chain is QA test data by any of its names (code, display name…).
func IsQATestChain(names ...string) bool {
	for _, n := range names {
		if IsQATestName(n) {
			return true
		}
	}
	return false
}

// WithoutQATestSellOut drops QA rows for tenants that hide them; other tenants are returned as is.
func WithoutQATestSellOut(tenantID string, facts []SellOutFact) []SellOutFact {
	if !HidesQATestData(tenantID) {
		return facts
	}
	out := facts[:0:0]
	for _, f := range facts {
		if !IsQATestSellOut(f) {
			out = append(out, f)
		}
	}
	return out
}

// WithoutQATestSellIn drops QA rows for tenants that hide them; other tenants are returned as is.
func WithoutQATestSellIn(tenantID string, recs []SellInRecord) []SellInRecord {
	if !HidesQATestData(tenantID) {
		return recs
	}
	out := recs[:0:0]
	for _, r := range recs {
		if !IsQATestSellIn(r) {
			out = append(out, r)
		}
	}
	return out
}
