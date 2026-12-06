package bqsink

import (
	"strings"
	"testing"
)

func TestRecordsFilterSQL(t *testing.T) {
	where, params := RecordsFilterSQL(RecordsQuery{TenantID: "tenant-adeco", Chain: "Fathalla", Store: "12", StartDate: "2026-01-01", EndDate: "2026-01-31"})
	for _, want := range []string{"is_own_brand", "LOWER(IFNULL(retailer_chain, '')) = LOWER(@chain)", "LOWER(TRIM(IFNULL(store_id, ''))) = LOWER(TRIM(@store))", "transaction_date >= @start_date", "transaction_date <= @end_date"} {
		if !strings.Contains(where, want) {
			t.Errorf("where missing %q: %s", want, where)
		}
	}
	names := map[string]bool{}
	for _, p := range params {
		names[p.Name] = true
	}
	for _, n := range []string{"tenant_id", "chain", "store", "start_date", "end_date"} {
		if !names[n] {
			t.Errorf("missing param %s", n)
		}
	}
	allWhere, _ := RecordsFilterSQL(RecordsQuery{TenantID: "t", Chain: "all", Supplier: "all_market"})
	if allWhere != "TRUE" {
		t.Errorf("all filters should not constrain: %s", allWhere)
	}
	supWhere, _ := RecordsFilterSQL(RecordsQuery{TenantID: "t", Supplier: "Nestle"})
	if !strings.Contains(supWhere, "@supplier") {
		t.Errorf("supplier filter missing: %s", supWhere)
	}

	catWhere, catParams := RecordsFilterSQL(RecordsQuery{TenantID: "t", Category: "كلور ألوان", Supplier: "all_market"})
	if !strings.Contains(catWhere, "IN UNNEST(@categories)") {
		t.Errorf("category filter missing: %s", catWhere)
	}
	var cats []string
	for _, p := range catParams {
		if p.Name == "categories" {
			cats, _ = p.Value.([]string)
		}
	}
	foundAlias := false
	for _, c := range cats {
		if c == "كلور الوان" {
			foundAlias = true
		}
		if c == "كلور ارضيات" || c == "كلور عادى" {
			t.Errorf("different bleach category %q included in %#v", c, cats)
		}
	}
	if !foundAlias {
		t.Errorf("expected hamza spelling كلور الوان in %#v", cats)
	}
}

func TestRecordsSQLTenantScopedAndPaged(t *testing.T) {
	totals, skus, page := RecordsSQL("`p.d.sell_out_facts`", "TRUE", "")
	for name, q := range map[string]string{"totals": totals, "skus": skus, "page": page} {
		if !strings.Contains(q, "tenant_id = @tenant_id") {
			t.Errorf("%s not tenant scoped", name)
		}
		if strings.Contains(q, "ORDER BY ingested_at, record_id") {
			t.Errorf("%s keeps serving-view ORDER BY", name)
		}
	}
	if !strings.Contains(page, "LIMIT @limit OFFSET @offset") || !strings.Contains(page, "ORDER BY transaction_date DESC, net_revenue DESC") {
		t.Errorf("page query not paged/ordered: %s", page)
	}
	if !strings.Contains(skus, "GROUP BY COALESCE(NULLIF(item_code, '')") {
		t.Errorf("sku grouping missing")
	}
	if !strings.Contains(totals, "COUNT(DISTINCT "+ActiveStoreKeySQL+") stores") || !strings.Contains(skus, "COUNT(DISTINCT "+ActiveStoreKeySQL+") stores") {
		t.Errorf("active stores must exclude the unallocated bucket")
	}
	if !strings.Contains(skus, "SUM(IF(TRUE, quantity_sold, 0)), 0) costed_units") {
		t.Errorf("undated price list must cost every month: %s", skus)
	}
	_, dated, _ := RecordsSQL("`p.d.sell_out_facts`", "TRUE", "2026-08-01")
	if !strings.Contains(dated, "SUM(IF(SUBSTR(IFNULL(transaction_date, ''), 1, 7) >= '2026-08', quantity_sold, 0)), 0) costed_units") {
		t.Errorf("costed units must start at the price list month: %s", dated)
	}
	adeco, _ := RecordsFilterSQL(RecordsQuery{TenantID: "tenant-adeco"})
	other, _ := RecordsFilterSQL(RecordsQuery{TenantID: "tenant-unilever"})
	if !strings.Contains(adeco, NotQATestSQL("retailer_chain", "sku_name", "retailer_raw_sku_name")) || strings.Contains(other, "REGEXP_CONTAINS") {
		t.Errorf("QA rows must be hidden for tenant-adeco only: adeco=%s other=%s", adeco, other)
	}
	if _, injected, _ := RecordsSQL("`p.d.sell_out_facts`", "TRUE", "x' OR 1=1 --"); strings.Contains(injected, "1=1") {
		t.Errorf("cost_from must be validated")
	}
}

func TestRecordsFilterSQLStoreIsExactNeverSubstring(t *testing.T) {
	where, params := RecordsFilterSQL(RecordsQuery{TenantID: "t", Store: "Smouha Mini"})
	if strings.Contains(where, "STRPOS(") || strings.Contains(where, " LIKE ") {
		t.Errorf("substring branch match is back: %s", where)
	}
	for _, p := range params {
		if p.Name == "store" && p.Value != "Smouha Mini" {
			t.Errorf("store param = %v", p.Value)
		}
	}
	if sql := StoreFilterSQL("a", "b", "@s"); sql != "(LOWER(TRIM(IFNULL(a, ''))) = LOWER(TRIM(@s)) OR LOWER(TRIM(IFNULL(b, ''))) = LOWER(TRIM(@s)))" {
		t.Errorf("StoreFilterSQL = %s", sql)
	}
}
