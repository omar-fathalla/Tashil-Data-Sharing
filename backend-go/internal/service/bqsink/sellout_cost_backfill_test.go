package bqsink

import (
	"strings"
	"testing"
)

func TestSellOutCostBackfillSQL(t *testing.T) {
	costs := map[string]float64{"FGCL-0550-0001": 9, "BAD'CODE": 5, "ZERO-1": 0}
	sql := SellOutCostBackfillSQL("`p.d.sell_out_facts`", "tenant-adeco", "2026-08-01", costs)
	for _, want := range []string{
		"DECLARE costs ARRAY<STRUCT<code STRING, cost FLOAT64>> DEFAULT [('FGCL-0550-0001', 9.000)];",
		"UPDATE `p.d.sell_out_facts` SET",
		"IF(SUBSTR(IFNULL(transaction_date, ''), 1, 7) >= '2026-08', IFNULL((SELECT c.cost FROM UNNEST(costs) c",
		"WHERE tenant_id = 'tenant-adeco' AND (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '');",
		"retailer_margin_pct = IF(",
	} {
		if !strings.Contains(sql, want) {
			t.Errorf("missing %q in:\n%s", want, sql)
		}
	}
	if strings.Contains(sql, "BAD'CODE") || strings.Contains(sql, "ZERO-1") {
		t.Errorf("unsafe or zero-cost codes must be skipped:\n%s", sql)
	}
	preview := SellOutCostBackfillPreviewSQL("`p.d.sell_out_facts`", "tenant-adeco", "", costs)
	if strings.Contains(preview, "UPDATE") || strings.Contains(preview, "@tenant_id") || !strings.Contains(preview, "tenant_id = 'tenant-adeco'") {
		t.Errorf("preview must be a self-contained SELECT:\n%s", preview)
	}
	if strings.Contains(preview, "SUBSTR(IFNULL(transaction_date, ''), 1, 7) >=") {
		t.Errorf("undated list must cost every month:\n%s", preview)
	}
}
