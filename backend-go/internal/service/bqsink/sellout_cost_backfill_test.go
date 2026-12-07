package bqsink

import (
	"strings"
	"testing"
)

func TestSellOutCostBackfillSQL(t *testing.T) {
	costs := map[string]float64{"FGCL-0550-0001": 8.1, "BAD'CODE": 5, "ZERO-1": 0}
	sql := SellOutCostBackfillSQL("`p.d.sell_out_facts`", "tenant-adeco", "fathalla", "2026-08-01", costs)
	for _, want := range []string{
		"DECLARE costs ARRAY<STRUCT<code STRING, cost FLOAT64>> DEFAULT [('FGCL-0550-0001', 8.100)];",
		"UPDATE `p.d.sell_out_facts` SET",
		"IF(SUBSTR(IFNULL(transaction_date, ''), 1, 7) >= '2026-08', IFNULL((SELECT c.cost FROM UNNEST(costs) c",
		"WHERE tenant_id = 'tenant-adeco' AND (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '') AND LOWER(TRIM(IFNULL(retailer_chain, ''))) IN ('', 'fathalla');",
		"retailer_margin_pct = IF(",
	} {
		if !strings.Contains(sql, want) {
			t.Errorf("missing %q in:\n%s", want, sql)
		}
	}
	if strings.Contains(sql, "BAD'CODE") || strings.Contains(sql, "ZERO-1") {
		t.Errorf("unsafe or zero-cost codes must be skipped:\n%s", sql)
	}
	preview := SellOutCostBackfillPreviewSQL("`p.d.sell_out_facts`", "tenant-adeco", "kazyon", "", costs)
	if strings.Contains(preview, "UPDATE") || strings.Contains(preview, "@tenant_id") || !strings.Contains(preview, "tenant_id = 'tenant-adeco'") {
		t.Errorf("preview must be a self-contained SELECT:\n%s", preview)
	}
	if !strings.Contains(preview, "LOWER(TRIM(IFNULL(retailer_chain, ''))) = 'kazyon'") {
		t.Errorf("preview must be limited to the chain:\n%s", preview)
	}
	if strings.Contains(preview, "SUBSTR(IFNULL(transaction_date, ''), 1, 7) >=") {
		t.Errorf("undated list must cost every month:\n%s", preview)
	}
}

// Costs are chain-specific: there is no "every chain" backfill.
func TestSellOutCostBackfillNeedsOneChain(t *testing.T) {
	for _, chain := range []string{"", "all", "x'; DROP TABLE t; --"} {
		sql := SellOutCostBackfillSQL("`p.d.t`", "tenant-adeco", chain, "", map[string]float64{"A": 1})
		if !strings.HasSuffix(sql, " AND FALSE;") {
			t.Errorf("chain %q must match no rows:\n%s", chain, sql)
		}
	}
}
