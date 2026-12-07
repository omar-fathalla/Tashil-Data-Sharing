package bqsink

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

var (
	backfillItemCodeRe = regexp.MustCompile(`^[A-Z0-9][A-Z0-9._/ -]*$`)
	backfillChainRe    = regexp.MustCompile(`^[a-z0-9][a-z0-9._ -]*$`)
)

const backfillOwnRowsSQL = "(IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')"

// backfillUnitSQL is the per-row net unit cost excl. VAT: the price-list cost from its month on, else 0.
func backfillUnitSQL(effectiveFrom string) string {
	unit := "IFNULL((SELECT c.cost FROM UNNEST(costs) c WHERE c.code = UPPER(TRIM(IFNULL(item_code, '')))), 0)"
	if m := costFromRe.FindString(strings.TrimSpace(effectiveFrom)); m != "" {
		unit = "IF(SUBSTR(IFNULL(transaction_date, ''), 1, 7) >= '" + m + "', " + unit + ", 0)"
	}
	return "ROUND(" + unit + ", 3)"
}

// backfillChainSQL restricts the rows to one retailer chain: costs are chain-specific, so there is no
// "every chain" form. A blank stored chain belongs to the tenant's own chain (fathalla), like the read
// path. An empty chain, "all", or a chain outside [a-z0-9._ -] matches nothing (FALSE).
func backfillChainSQL(chain string) string {
	c := strings.ToLower(strings.TrimSpace(chain))
	if c == "" || c == "all" || !backfillChainRe.MatchString(c) {
		return " AND FALSE"
	}
	col := "LOWER(TRIM(IFNULL(retailer_chain, '')))"
	if c == "fathalla" {
		return " AND " + col + " IN ('', 'fathalla')"
	}
	return " AND " + col + " = '" + c + "'"
}

// SellOutCostBackfillSQL is a BigQuery script that re-materialises factory_unit_cost,
// total_factory_cost, retailer_gross_profit and retailer_margin_pct on the tenant's own-brand
// sell_out_facts rows of one chain (required) with the net unit cost excl. VAT (same rule as
// domain.ApplySellOutCost). Rows before the price list's month, or for items not in it, get 0 ("cost
// unavailable"). costs maps normalised item codes to the chain's unit cost; codes outside
// [A-Z0-9._/ -] are skipped. It is printed for owner approval and never executed by this codebase.
func SellOutCostBackfillSQL(tableRef, tenantID, chain, effectiveFrom string, costs map[string]float64) string {
	unit := backfillUnitSQL(effectiveFrom)
	cost := "IF(IFNULL(quantity_sold, 0) > 0, ROUND(quantity_sold * " + unit + ", 2), 0)"
	return costsDeclareSQL(costs) + "\n" +
		"UPDATE " + tableRef + " SET\n" +
		"  factory_unit_cost = " + unit + ",\n" +
		"  total_factory_cost = " + cost + ",\n" +
		"  retailer_gross_profit = IF(" + cost + " > 0, ROUND(IFNULL(net_revenue, 0) - " + cost + ", 2), 0),\n" +
		"  retailer_margin_pct = IF(" + cost + " > 0 AND IFNULL(net_revenue, 0) > 0, ROUND((net_revenue - " + cost + ") / net_revenue * 100, 1), 0)\n" +
		"WHERE tenant_id = '" + NormalizeTenant(tenantID) + "' AND " + backfillOwnRowsSQL + backfillChainSQL(chain) + ";"
}

// SellOutCostBackfillPreviewSQL is the read-only before/after check for SellOutCostBackfillSQL, by
// month over the serving view.
func SellOutCostBackfillPreviewSQL(tableRef, tenantID, chain, effectiveFrom string, costs map[string]float64) string {
	view := strings.Replace(servingView(tableRef), "tenant_id = @tenant_id", "tenant_id = '"+NormalizeTenant(tenantID)+"'", 1)
	return costsDeclareSQL(costs) + "\n" +
		"SELECT SUBSTR(transaction_date, 1, 7) AS month, COUNT(*) AS own_rows,\n" +
		"  ROUND(SUM(IFNULL(net_revenue, 0)), 2) AS net_revenue,\n" +
		"  ROUND(SUM(IF(IFNULL(total_factory_cost, 0) > 0, total_factory_cost, 0)), 2) AS cost_before,\n" +
		"  ROUND(SUM(IF(IFNULL(quantity_sold, 0) > 0, quantity_sold * " + backfillUnitSQL(effectiveFrom) + ", 0)), 2) AS cost_after\n" +
		"FROM (" + view + ")\n" +
		"WHERE " + backfillOwnRowsSQL + backfillChainSQL(chain) + "\n" +
		"GROUP BY 1 ORDER BY 1;"
}

func costsDeclareSQL(costs map[string]float64) string {
	codes := make([]string, 0, len(costs))
	for code, v := range costs {
		if v > 0 && backfillItemCodeRe.MatchString(code) {
			codes = append(codes, code)
		}
	}
	sort.Strings(codes)
	rows := make([]string, 0, len(codes))
	for _, code := range codes {
		rows = append(rows, fmt.Sprintf("('%s', %s)", code, strconv.FormatFloat(costs[code], 'f', 3, 64)))
	}
	return "DECLARE costs ARRAY<STRUCT<code STRING, cost FLOAT64>> DEFAULT [" + strings.Join(rows, ", ") + "];"
}
