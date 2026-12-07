package arabicqa

import (
	"context"
	"errors"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"cloud.google.com/go/bigquery"

	"github.com/tashil/data-sharing/backend/internal/domain"
	bqsvc "github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

// ColumnKind classifies how the server formats numeric & string cells (Western digits only).
type ColumnKind string

const (
	ColString      ColumnKind = "string"
	ColCurrencyEGP ColumnKind = "EGP"
	ColPercent     ColumnKind = "pct"
	ColUnits       ColumnKind = "units"
	ColCases       ColumnKind = "cases"
	ColTons        ColumnKind = "tons"
	ColStores      ColumnKind = "stores"
	ColSKUs        ColumnKind = "skus"
	ColDays        ColumnKind = "days"
	ColInteger     ColumnKind = "count"
)

// ColumnSpec describes one typed output column of a vetted tool.
type ColumnSpec struct {
	Key     string
	LabelAR string
	Kind    ColumnKind
}

func (c ColumnSpec) TableColumn() ReportTableColumn {
	typ := "number"
	align := "left"
	switch c.Kind {
	case ColString:
		typ = "string"
		align = "right"
	case ColCurrencyEGP:
		typ = "currency"
	case ColPercent:
		typ = "percent"
	case ColUnits, ColStores, ColSKUs, ColDays, ColInteger:
		typ = "integer"
	case ColCases, ColTons:
		typ = "number"
	}
	return ReportTableColumn{
		Key:     c.Key,
		LabelAR: c.LabelAR,
		Type:    typ,
		Align:   align,
	}
}

// BuiltQuery is the validated parameterized BigQuery SQL produced by a vetted tool.
type BuiltQuery struct {
	ToolName       string
	TitleAR        string
	Tables         []string
	SanitizedArgs  map[string]interface{}
	SQL            string
	Params         []bigquery.QueryParameter
	Columns        []ColumnSpec
	EntityKey      string
	// NotesAR are limitations shown with the result (e.g. storedCostNoteAR).
	NotesAR []string
}

// ToolExecutionResult holds the server-verified rows and metadata from executing one vetted tool.
type ToolExecutionResult struct {
	ToolName       string
	TitleAR        string
	Tables         []string
	Params         map[string]interface{}
	Columns        []ColumnSpec
	EntityKey      string
	NotesAR        []string
	Rows           []map[string]interface{}
	BytesProcessed int64
	CacheHit       bool
	DurationMs     int64
	Freshness      DataFreshness
}

// ToolRunner executes allowlisted tools by name with tenant isolation.
type ToolRunner interface {
	ExecuteTool(ctx context.Context, tenantID, toolName string, args map[string]interface{}) (*ToolExecutionResult, error)
}

// ToolSpec defines one allowlisted BigQuery tool, its Gemini function declaration, and its SQL builder.
type ToolSpec struct {
	Name          string
	TitleAR       string
	DescriptionAR string
	DescriptionEN string
	Tables        []string
	Params        []ToolParamDoc
	ExamplesAR    []string
	MaxRows       int
	Columns       []ColumnSpec
	EntityKey     string
	Build         func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error)
}

const (
	ToolDataCoverage           = "data_coverage_and_freshness"
	ToolOOSZeroSalesCandidates = "oos_zero_sales_candidates"
	ToolSellOutOverviewMonthly = "sellout_overview_monthly"
	ToolSellOutByChainBranch   = "sellout_by_chain_and_branch"
	ToolSellOutTopSKUs         = "sellout_top_skus"
	ToolCategoryCompetitor     = "category_and_competitor_share"
	ToolPricingMargin          = "pricing_and_margin_compliance"
	ToolSellInSummary          = "sellin_summary_and_trends"
	ToolSellInReturns          = "sellin_returns_analysis"
	ToolSellThroughInventory   = "sell_through_and_inventory"
	ToolProductMasterCatalog   = "product_master_catalog"
)

var (
	dateParamRE  = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)
	monthParamRE = regexp.MustCompile(`^\d{4}-\d{2}$`)
)

// qaVisibleSQL hides QA test chains/items for tenant-adeco (domain.HidesQATestData) over a view.
func qaVisibleSQL(view string, cols ...string) string {
	return "SELECT * FROM (" + view + ") WHERE (@tenant_id != 'tenant-adeco' OR " + bqsink.NotQATestSQL(cols...) + ")"
}

// costFromArg is set by the runner (never by the model): the tenant's price-list effective month.
const costFromArg = "_cost_from"

// competitorBranchLevelArg is set by the runner (never by the model) after it verified that the
// requested chain x period holds branch-level competitor rows. Without it a branch is refused.
const competitorBranchLevelArg = "_competitor_branch_level"

// competitorBranchArg is the branch the model asked for ("" = chain level).
func competitorBranchArg(args map[string]interface{}) string {
	for _, k := range []string{"store", "branch"} {
		if v := argString(args, k); !domain.IsAllStoreFilter(v) {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

// competitorPeriodSQL is the Sell-Out competitor rows of the requested chain and period; the
// runner uses it to learn whether the period is branch-level before answering for a branch.
const competitorPeriodSQL = " WHERE NOT (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
	" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
	" AND (@start_date = '' OR transaction_date >= @start_date)" +
	" AND (@end_date = '' OR transaction_date <= @end_date)"

// competitorScopeProbeSQL returns one row: the competitor row count of the requested chain and
// period and how many of them are branch-level. A chain x month is branch-level only when all of its
// competitor rows are, so "no legacy row and at least one branch row" is the same test over the
// whole period.
func competitorScopeProbeSQL(soRef string) string {
	return "SELECT COUNT(*) AS n, COUNTIF(IFNULL(competitor_scope, '') = '" + domain.CompetitorScopeBranch + "') AS branch_n" +
		" FROM (" + sellOutServingView(soRef) + ")" + competitorPeriodSQL + " LIMIT @limit"
}

// branchLevelFromProbe applies domain.CompetitorBranchLevel semantics to the probe row: at least one
// competitor row and every competitor row branch-level.
func branchLevelFromProbe(rows []map[string]interface{}) bool {
	if len(rows) == 0 {
		return false
	}
	n, b := toFloat64(rows[0]["n"]), toFloat64(rows[0]["branch_n"])
	return n > 0 && b == n
}

// costedRowSQL is TRUE for Sell-Out rows with a real cost: a stored cost > 0 in a month the price
// list covers (@cost_from, YYYY-MM; '' = every month). Other rows are left out of cost and profit.
const costedRowSQL = "(IFNULL(total_factory_cost, 0) > 0 AND (@cost_from = '' OR SUBSTR(IFNULL(transaction_date, ''), 1, 7) >= @cost_from))"

// storedCostNoteAR goes with every tool that reads the stored Sell-Out cost columns: they were written
// with the invoice price only and miss the chain's extra (off-invoice) discount until the approved
// sell_out_facts cost backfill runs, so profit / margin there read lower than the app pages.
const storedCostNoteAR = "التكلفة المخزنة قد لا تشمل الخصم الإضافي حتى إعادة الحساب؛ الهامش هنا ممكن يطلع أقل من صفحات التطبيق."

// costFromParam reads the runner-set price-list month; anything malformed means "no floor".
func costFromParam(args map[string]interface{}) bigquery.QueryParameter {
	v := argString(args, costFromArg)
	if len(v) >= 7 {
		v = v[:7]
	}
	if !monthParamRE.MatchString(v) {
		v = ""
	}
	return bigquery.QueryParameter{Name: "cost_from", Value: v}
}

func sellOutServingView(ref string) string {
	s := bqsink.SellOutReadSQL(ref)
	if idx := strings.LastIndex(s, " ORDER BY "); idx > 0 {
		s = s[:idx]
	}
	return qaVisibleSQL(s, "retailer_chain", "sku_name", "retailer_raw_sku_name")
}

func sellInServingView(ref string) string {
	s := bqsink.SellInReadSQL(ref)
	if idx := strings.LastIndex(s, " ORDER BY "); idx > 0 {
		s = s[:idx]
	}
	return qaVisibleSQL(s, "retailer_chain", "customer_name", "item_name")
}

func argString(args map[string]interface{}, key string) string {
	if args == nil {
		return ""
	}
	v, ok := args[key]
	if !ok || v == nil {
		return ""
	}
	s := strings.TrimSpace(fmt.Sprint(v))
	if s == "<nil>" {
		return ""
	}
	return SanitizeDataString(s)
}

func argInt(args map[string]interface{}, key string, def int) int {
	if args == nil {
		return def
	}
	v, ok := args[key]
	if !ok || v == nil {
		return def
	}
	switch n := v.(type) {
	case int:
		return n
	case int64:
		return int(n)
	case float64:
		return int(n)
	case string:
		if parsed, err := strconv.Atoi(strings.TrimSpace(n)); err == nil {
			return parsed
		}
	}
	return def
}

func argBool(args map[string]interface{}, key string, def bool) bool {
	if args == nil {
		return def
	}
	v, ok := args[key]
	if !ok || v == nil {
		return def
	}
	switch b := v.(type) {
	case bool:
		return b
	case string:
		if parsed, err := strconv.ParseBool(strings.TrimSpace(b)); err == nil {
			return parsed
		}
	}
	return def
}

func cleanChainArg(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	if s == "" || s == "all" || s == "الكل" {
		return ""
	}
	return s
}

func cleanDateArg(s string) (string, error) {
	s = strings.TrimSpace(s)
	if s == "" {
		return "", nil
	}
	if !dateParamRE.MatchString(s) {
		return "", fmt.Errorf("invalid date %q (expected YYYY-MM-DD)", s)
	}
	return s, nil
}

func cleanMonthArg(s string) (string, error) {
	s = strings.TrimSpace(s)
	if s == "" {
		return "", nil
	}
	if !monthParamRE.MatchString(s) {
		return "", fmt.Errorf("invalid month %q (expected YYYY-MM)", s)
	}
	return s, nil
}

// VettedTools returns the fixed set of 11 parameterized read-only BigQuery query tools.
func VettedTools() []ToolSpec {
	return []ToolSpec{
		toolDataCoverageSpec(),
		toolOOSZeroSalesSpec(),
		toolSellOutOverviewMonthlySpec(),
		toolSellOutByChainBranchSpec(),
		toolSellOutTopSKUsSpec(),
		toolCategoryCompetitorSpec(),
		toolPricingMarginSpec(),
		toolSellInSummarySpec(),
		toolSellInReturnsSpec(),
		toolSellThroughInventorySpec(),
		toolProductMasterCatalogSpec(),
	}
}

// ToolCatalog returns the public metadata for GET /api/v1/analytics/oos-chat/tools.
func ToolCatalog() []ToolCatalogItem {
	specs := VettedTools()
	out := make([]ToolCatalogItem, 0, len(specs))
	for _, s := range specs {
		tables := make([]string, len(s.Tables))
		for i, t := range s.Tables {
			tables[i] = "tashil_analytics." + t
		}
		out = append(out, ToolCatalogItem{
			Name:          s.Name,
			TitleAR:       s.TitleAR,
			DescriptionAR: s.DescriptionAR,
			Tables:        tables,
			Parameters:    s.Params,
			ExamplesAR:    s.ExamplesAR,
			MaxRows:       s.MaxRows,
		})
	}
	return out
}

func findToolSpec(name string) (ToolSpec, bool) {
	name = strings.TrimSpace(name)
	for _, s := range VettedTools() {
		if s.Name == name {
			return s, true
		}
	}
	return ToolSpec{}, false
}

// GeminiFunctionDeclarations converts all 11 vetted BigQuery tools into Gemini functionDeclarations.
func GeminiFunctionDeclarations() []map[string]interface{} {
	specs := VettedTools()
	out := make([]map[string]interface{}, 0, len(specs))
	for _, s := range specs {
		props := make(map[string]interface{}, len(s.Params))
		var required []string
		for _, p := range s.Params {
			schemaType := "STRING"
			switch strings.ToLower(p.Type) {
			case "integer", "int":
				schemaType = "INTEGER"
			case "number", "float":
				schemaType = "NUMBER"
			case "boolean", "bool":
				schemaType = "BOOLEAN"
			}
			prop := map[string]interface{}{
				"type":        schemaType,
				"description": p.Description,
			}
			if len(p.Enum) > 0 {
				prop["enum"] = p.Enum
			}
			props[p.Name] = prop
			if p.Required {
				required = append(required, p.Name)
			}
		}
		paramSchema := map[string]interface{}{
			"type":       "OBJECT",
			"properties": props,
		}
		if len(required) > 0 {
			paramSchema["required"] = required
		}
		desc := s.DescriptionEN
		if strings.TrimSpace(desc) == "" {
			desc = s.DescriptionAR
		}
		out = append(out, map[string]interface{}{
			"name":        s.Name,
			"description": desc,
			"parameters":  paramSchema,
		})
	}
	return out
}

// 1. data_coverage_and_freshness
func toolDataCoverageSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "dataset_source", LabelAR: "المصدر", Kind: ColString},
		{Key: "row_count", LabelAR: "عدد السجلات", Kind: ColInteger},
		{Key: "chains_count", LabelAR: "عدد السلاسل", Kind: ColStores},
		{Key: "min_period", LabelAR: "بداية التغطية", Kind: ColString},
		{Key: "max_period", LabelAR: "نهاية التغطية", Kind: ColString},
		{Key: "last_ingested_at", LabelAR: "آخر تحديث", Kind: ColString},
	}
	return ToolSpec{
		Name:          ToolDataCoverage,
		TitleAR:       "تغطية وحداثة البيانات",
		DescriptionAR: "يفحص الجداول المتاحة وعدد السجلات وتواريخ البداية والنهاية وآخر وقت رفع في مستودع BigQuery.",
		DescriptionEN: "Returns row counts, active chains count, covered date/month spans, and latest ingestion timestamps across sell_out_facts, sell_in_records, product_master_items, and agg_sell_through.",
		Tables:        []string{bqsink.TableSellOut, bqsink.TableSellIn, bqsink.TableProductMaster, bqsink.TableAggSellThrough},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain code (e.g. fathalla, carrefour, gomla, spinneys). Empty = all chains."},
		},
		ExamplesAR: []string{"ما هي أحدث بيانات متوفرة في النظام؟", "ما الأشهر المغطاة في مبيعات الكاشير والتوريد؟"},
		MaxRows:    10,
		Columns:    cols,
		EntityKey:  "dataset_source",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			siRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellIn)
			if err != nil {
				return BuiltQuery{}, err
			}
			pmRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableProductMaster)
			if err != nil {
				return BuiltQuery{}, err
			}
			stRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableAggSellThrough)
			if err != nil {
				return BuiltQuery{}, err
			}
			chain := cleanChainArg(argString(args, "chain"))
			limit := ClampLimit(10, 10, 10)
			normTenant := bqsink.NormalizeTenant(tenantID)
			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: normTenant},
				{Name: "chain", Value: chain},
				{Name: "limit", Value: limit},
			}
			sql := "WITH so AS (SELECT * FROM (" + sellOutServingView(soRef) + ") WHERE (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain))," +
				" si AS (SELECT * FROM (" + sellInServingView(siRef) + ") WHERE IFNULL(source_kind, '') != 'plan' AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain))," +
				" pm AS (SELECT * FROM " + pmRef + " WHERE tenant_id = @tenant_id QUALIFY ROW_NUMBER() OVER (PARTITION BY COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), official_name) ORDER BY ingested_at DESC) = 1)," +
				" st AS (SELECT * FROM " + stRef + " WHERE tenant_id = @tenant_id AND (@chain = '' OR LOWER(IFNULL(chain, '')) = @chain))," +
				" u AS (" +
				" SELECT 'sell_out_facts' AS dataset_source, COUNT(*) AS row_count, COUNT(DISTINCT LOWER(NULLIF(retailer_chain, ''))) AS chains_count, IFNULL(MIN(NULLIF(transaction_date, '')), '') AS min_period, IFNULL(MAX(NULLIF(transaction_date, '')), '') AS max_period, IFNULL(FORMAT_TIMESTAMP('%Y-%m-%dT%H:%M:%SZ', MAX(ingested_at)), '') AS last_ingested_at, MAX(ingested_at) AS ts FROM so" +
				" UNION ALL SELECT 'sell_in_records', COUNT(*), COUNT(DISTINCT LOWER(NULLIF(retailer_chain, ''))), IFNULL(MIN(NULLIF(period_month, '')), ''), IFNULL(MAX(NULLIF(period_month, '')), ''), IFNULL(FORMAT_TIMESTAMP('%Y-%m-%dT%H:%M:%SZ', MAX(ingested_at)), ''), MAX(ingested_at) FROM si" +
				" UNION ALL SELECT 'product_master_items', COUNT(*), 0, '', '', IFNULL(FORMAT_TIMESTAMP('%Y-%m-%dT%H:%M:%SZ', MAX(ingested_at)), ''), MAX(ingested_at) FROM pm" +
				" UNION ALL SELECT 'agg_sell_through', COUNT(*), COUNT(DISTINCT LOWER(NULLIF(chain, ''))), IFNULL(MIN(FORMAT('%04d-%02d', year, month)), ''), IFNULL(MAX(FORMAT('%04d-%02d', year, month)), ''), IFNULL(FORMAT_TIMESTAMP('%Y-%m-%dT%H:%M:%SZ', MAX(ingested_at)), ''), MAX(ingested_at) FROM st" +
				")" +
				" SELECT dataset_source, row_count, chains_count, min_period, max_period, last_ingested_at," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(NULLIF(min_period, '')) OVER () AS _min_period, MAX(NULLIF(max_period, '')) OVER () AS _max_period" +
				" FROM u ORDER BY dataset_source LIMIT @limit"
			cleanArgs := map[string]interface{}{"limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			return BuiltQuery{
				ToolName:      ToolDataCoverage,
				TitleAR:       "تغطية وحداثة البيانات",
				Tables:        []string{bqsink.TableSellOut, bqsink.TableSellIn, bqsink.TableProductMaster, bqsink.TableAggSellThrough},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "dataset_source",
			}, nil
		},
	}
}

// 2. oos_zero_sales_candidates
func toolOOSZeroSalesSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "retailer_chain", LabelAR: "السلسلة", Kind: ColString},
		{Key: "store_name", LabelAR: "الفرع", Kind: ColString},
		{Key: "item_code", LabelAR: "كود الصنف", Kind: ColString},
		{Key: "barcode", LabelAR: "الباركود", Kind: ColString},
		{Key: "sku_name", LabelAR: "الصنف", Kind: ColString},
		{Key: "category", LabelAR: "الفئة", Kind: ColString},
		{Key: "baseline_avg_units", LabelAR: "متوسط الوحدات المرجعي", Kind: ColUnits},
		{Key: "baseline_avg_revenue", LabelAR: "متوسط الإيراد المرجعي", Kind: ColCurrencyEGP},
		{Key: "target_units", LabelAR: "وحدات شهر الفحص", Kind: ColUnits},
		{Key: "target_revenue", LabelAR: "إيراد شهر الفحص", Kind: ColCurrencyEGP},
		{Key: "drop_pct", LabelAR: "نسبة التراجع", Kind: ColPercent},
		{Key: "estimated_lost_revenue", LabelAR: "الفاقد التقديري", Kind: ColCurrencyEGP},
	}
	return ToolSpec{
		Name:          ToolOOSZeroSalesCandidates,
		TitleAR:       "رصد انعدام وتراجع السحب (OOS)",
		DescriptionAR: "يرصد الأصناف والفروع التي كان لها سحب فعلي في الأشهر السابقة وتوقفت تمامًا (صفر مبيعات) أو تراجعت بشدة في الشهر المستهدف.",
		DescriptionEN: "Detects own-brand SKU x store pairs that had active POS sales in prior baseline months but dropped to zero or >=80% drop in the target month (OOS / stockout candidates), ranked by estimated lost revenue.",
		Tables:        []string{bqsink.TableSellOut},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain filter (e.g. fathalla, carrefour)."},
			{Name: "target_month", Type: "string", Description: "Target month YYYY-MM. Empty = latest month present in sell_out_facts."},
			{Name: "lookback_months", Type: "integer", Description: "Number of prior baseline months (1..6, default 3)."},
			{Name: "category", Type: "string", Description: "Optional product category filter."},
			{Name: "store", Type: "string", Description: "Optional branch ID or exact branch name (exact match, never a substring)."},
			{Name: "limit", Type: "integer", Description: "Max rows to return (1..50, default 20)."},
		},
		ExamplesAR: []string{
			"ما أكثر الأصناف والفروع المعرضة لانعدام المخزون (OOS) في آخر شهر؟",
			"أصناف توقف سحبها في فتح الله مقارنة بالأشهر السابقة",
		},
		MaxRows:   MaxToolLimit,
		Columns:   cols,
		EntityKey: "sku_name",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			chain := cleanChainArg(argString(args, "chain"))
			targetMonth, err := cleanMonthArg(argString(args, "target_month"))
			if err != nil {
				return BuiltQuery{}, err
			}
			lookback := argInt(args, "lookback_months", 3)
			if lookback < 1 {
				lookback = 1
			}
			if lookback > 6 {
				lookback = 6
			}
			category := argString(args, "category")
			store := argString(args, "store")
			limit := ClampLimit(argInt(args, "limit", DefaultToolLimit), DefaultToolLimit, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "target_month", Value: targetMonth},
				{Name: "lookback", Value: lookback},
				{Name: "category", Value: category},
				{Name: "store", Value: store},
				{Name: "limit", Value: limit},
			}

			sql := "WITH base AS (" +
				" SELECT *, SUBSTR(transaction_date, 1, 7) AS ym" +
				" FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
				" AND LENGTH(IFNULL(transaction_date, '')) >= 7" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@store = '' OR " + bqsink.StoreFilterSQL("store_id", "store_name", "@store") + ")" +
				")," +
				" bounds AS (" +
				" SELECT IF(@target_month != '', @target_month, MAX(ym)) AS tgt_ym, MAX(ingested_at) AS fresh_ts, MIN(ym) AS min_ym, MAX(ym) AS max_ym FROM base" +
				")," +
				" monthly AS (" +
				" SELECT b.ym," +
				" IFNULL(b.retailer_chain, '') AS retailer_chain," +
				" COALESCE(NULLIF(b.store_name, ''), NULLIF(b.store_id, ''), 'غير محدد') AS store_name," +
				" COALESCE(NULLIF(b.item_code, ''), NULLIF(b.barcode, ''), b.sku_name) AS sku_key," +
				" ANY_VALUE(IFNULL(b.item_code, '')) AS item_code," +
				" ANY_VALUE(IFNULL(b.barcode, '')) AS barcode," +
				" ANY_VALUE(IFNULL(b.sku_name, '')) AS sku_name," +
				" ANY_VALUE(IFNULL(b.category, '')) AS category," +
				" SUM(IFNULL(b.quantity_sold, 0)) AS units," +
				" SUM(IFNULL(b.net_revenue, 0)) AS rev" +
				" FROM base b GROUP BY 1, 2, 3, 4" +
				")," +
				" prior AS (" +
				" SELECT m.retailer_chain, m.store_name, m.sku_key," +
				" ANY_VALUE(m.item_code) AS item_code, ANY_VALUE(m.barcode) AS barcode, ANY_VALUE(m.sku_name) AS sku_name, ANY_VALUE(m.category) AS category," +
				" AVG(CAST(m.units AS FLOAT64)) AS avg_units, AVG(m.rev) AS avg_rev, COUNT(*) AS active_months" +
				" FROM monthly m CROSS JOIN bounds bd" +
				" WHERE bd.tgt_ym IS NOT NULL AND m.ym < bd.tgt_ym" +
				" AND PARSE_DATE('%Y-%m', m.ym) >= DATE_SUB(PARSE_DATE('%Y-%m', bd.tgt_ym), INTERVAL @lookback MONTH)" +
				" AND m.units > 0" +
				" GROUP BY 1, 2, 3" +
				")," +
				" curr AS (" +
				" SELECT m.retailer_chain, m.store_name, m.sku_key, m.units, m.rev" +
				" FROM monthly m CROSS JOIN bounds bd WHERE m.ym = bd.tgt_ym" +
				")" +
				" SELECT p.retailer_chain, p.store_name, p.item_code, p.barcode, p.sku_name, p.category," +
				" ROUND(p.avg_units, 1) AS baseline_avg_units," +
				" ROUND(p.avg_rev, 2) AS baseline_avg_revenue," +
				" IFNULL(c.units, 0) AS target_units," +
				" ROUND(IFNULL(c.rev, 0), 2) AS target_revenue," +
				" ROUND(SAFE_DIVIDE(p.avg_units - IFNULL(c.units, 0), NULLIF(p.avg_units, 0)) * 100, 1) AS drop_pct," +
				" ROUND(GREATEST(p.avg_rev - IFNULL(c.rev, 0), 0), 2) AS estimated_lost_revenue," +
				" bd.fresh_ts AS _fresh_ts, bd.min_ym AS _min_period, bd.tgt_ym AS _max_period" +
				" FROM prior p" +
				" CROSS JOIN bounds bd" +
				" LEFT JOIN curr c ON p.retailer_chain = c.retailer_chain AND p.store_name = c.store_name AND p.sku_key = c.sku_key" +
				" WHERE IFNULL(c.units, 0) <= p.avg_units * 0.2" +
				" ORDER BY estimated_lost_revenue DESC, baseline_avg_units DESC" +
				" LIMIT @limit"

			cleanArgs := map[string]interface{}{"lookback_months": lookback, "limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			if targetMonth != "" {
				cleanArgs["target_month"] = targetMonth
			}
			if category != "" {
				cleanArgs["category"] = category
			}
			if store != "" {
				cleanArgs["store"] = store
			}
			return BuiltQuery{
				ToolName:      ToolOOSZeroSalesCandidates,
				TitleAR:       "رصد انعدام وتراجع السحب (OOS)",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "sku_name",
			}, nil
		},
	}
}

// 3. sellout_overview_monthly
func toolSellOutOverviewMonthlySpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "month_key", LabelAR: "الشهر", Kind: ColString},
		{Key: "net_revenue", LabelAR: "صافي المبيعات", Kind: ColCurrencyEGP},
		{Key: "units_sold", LabelAR: "الوحدات المباعة", Kind: ColUnits},
		{Key: "cartons_sold", LabelAR: "الكراتين المباعة", Kind: ColCases},
		{Key: "active_stores", LabelAR: "الفروع النشطة", Kind: ColStores},
		{Key: "active_skus", LabelAR: "الأصناف النشطة", Kind: ColSKUs},
		{Key: "retailer_gross_profit", LabelAR: "مجمل ربح السلسلة", Kind: ColCurrencyEGP},
		{Key: "mom_revenue_pct", LabelAR: "النمو الشهري للإيراد", Kind: ColPercent},
	}
	return ToolSpec{
		Name:          ToolSellOutOverviewMonthly,
		TitleAR:       "ملخص واتجاه مبيعات الكاشير الشهري (Sell-Out)",
		DescriptionAR: "يحسب صافي المبيعات والوحدات والكراتين والفروع النشطة والنمو الشهري من جدول sell_out_facts.",
		DescriptionEN: "Aggregates monthly own-brand POS sell-out KPIs (net revenue EGP, units, cartons, active stores, active SKUs, retailer gross profit, MoM revenue growth %) ordered chronologically.",
		Tables:        []string{bqsink.TableSellOut},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "category", Type: "string", Description: "Optional product category."},
			{Name: "year", Type: "integer", Description: "Optional 4-digit calendar year (e.g. 2026)."},
			{Name: "start_date", Type: "string", Description: "Optional start date YYYY-MM-DD."},
			{Name: "end_date", Type: "string", Description: "Optional end date YYYY-MM-DD."},
			{Name: "limit", Type: "integer", Description: "Max months to return (1..36, default 12)."},
		},
		ExamplesAR: []string{"تطور مبيعات الكاشير الشهرية خلال السنة", "ملخص أداء Sell-Out حسب الشهر"},
		MaxRows:    36,
		Columns:    cols,
		EntityKey:  "month_key",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			chain := cleanChainArg(argString(args, "chain"))
			category := argString(args, "category")
			year := argInt(args, "year", 0)
			startDate, err := cleanDateArg(argString(args, "start_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			endDate, err := cleanDateArg(argString(args, "end_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			limit := ClampLimit(argInt(args, "limit", 12), 12, 36)
			yearPrefix := ""
			if year >= 2000 && year <= 2100 {
				yearPrefix = fmt.Sprintf("%04d-", year)
			} else {
				year = 0
			}

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "category", Value: category},
				{Name: "year_prefix", Value: yearPrefix},
				{Name: "start_date", Value: startDate},
				{Name: "end_date", Value: endDate},
				{Name: "limit", Value: limit},
				costFromParam(args),
			}

			sql := "WITH m AS (" +
				" SELECT * FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
				" AND LENGTH(IFNULL(transaction_date, '')) >= 7" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@year_prefix = '' OR STARTS_WITH(transaction_date, @year_prefix))" +
				" AND (@start_date = '' OR transaction_date >= @start_date)" +
				" AND (@end_date = '' OR transaction_date <= @end_date)" +
				")," +
				" g AS (" +
				" SELECT SUBSTR(transaction_date, 1, 7) AS month_key," +
				" ROUND(IFNULL(SUM(net_revenue), 0), 2) AS net_revenue," +
				" IFNULL(SUM(quantity_sold), 0) AS units_sold," +
				" ROUND(IFNULL(SUM(cartons_sold), 0), 2) AS cartons_sold," +
				" COUNT(DISTINCT " + bqsink.ActiveStoreKeySQL + ") AS active_stores," +
				" COUNT(DISTINCT COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, ''))) AS active_skus," +
				// NULL (shown «—») for months without any costed row, e.g. before the price list.
				" IF(COUNTIF(" + costedRowSQL + ") = 0, NULL, ROUND(SUM(IF(" + costedRowSQL + ", retailer_gross_profit, 0)), 2)) AS retailer_gross_profit," +
				" MAX(ingested_at) AS ts," +
				" MIN(transaction_date) AS min_d, MAX(transaction_date) AS max_d" +
				" FROM m GROUP BY 1" +
				")" +
				" SELECT month_key, net_revenue, units_sold, cartons_sold, active_stores, active_skus, retailer_gross_profit," +
				" ROUND(IFNULL(SAFE_DIVIDE(net_revenue - LAG(net_revenue) OVER (ORDER BY month_key), NULLIF(LAG(net_revenue) OVER (ORDER BY month_key), 0)) * 100, 0), 1) AS mom_revenue_pct," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_d) OVER () AS _min_period, MAX(max_d) OVER () AS _max_period" +
				" FROM g ORDER BY month_key ASC LIMIT @limit"

			cleanArgs := map[string]interface{}{"limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			if category != "" {
				cleanArgs["category"] = category
			}
			if year > 0 {
				cleanArgs["year"] = year
			}
			if startDate != "" {
				cleanArgs["start_date"] = startDate
			}
			if endDate != "" {
				cleanArgs["end_date"] = endDate
			}
			return BuiltQuery{
				ToolName:      ToolSellOutOverviewMonthly,
				TitleAR:       "ملخص واتجاه مبيعات الكاشير الشهري (Sell-Out)",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "month_key",
				NotesAR:       []string{storedCostNoteAR},
			}, nil
		},
	}
}

// 4. sellout_by_chain_and_branch
func toolSellOutByChainBranchSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "retailer_chain", LabelAR: "السلسلة", Kind: ColString},
		{Key: "branch_name", LabelAR: "الفرع", Kind: ColString},
		{Key: "net_revenue", LabelAR: "صافي المبيعات", Kind: ColCurrencyEGP},
		{Key: "units_sold", LabelAR: "الوحدات المباعة", Kind: ColUnits},
		{Key: "cartons_sold", LabelAR: "الكراتين", Kind: ColCases},
		{Key: "active_skus", LabelAR: "عدد الأصناف", Kind: ColSKUs},
		{Key: "revenue_share_pct", LabelAR: "حصة الإيراد", Kind: ColPercent},
	}
	return ToolSpec{
		Name:          ToolSellOutByChainBranch,
		TitleAR:       "أداء السلاسل والفروع (Sell-Out)",
		DescriptionAR: "يحلل مبيعات الكاشير حسب السلسلة أو الفرع مع حصة كل سلسلة/فرع وعدد الأصناف النشطة.",
		DescriptionEN: "Breaks down own-brand POS sell-out by retail chain or store branch, including revenue, units, cartons, SKU breadth, and share of filtered revenue.",
		Tables:        []string{bqsink.TableSellOut},
		Params: []ToolParamDoc{
			{Name: "group_by", Type: "string", Enum: []string{"branch", "chain"}, Description: "Aggregation grain: 'branch' (default) or 'chain'."},
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "category", Type: "string", Description: "Optional product category."},
			{Name: "start_date", Type: "string", Description: "Optional start date YYYY-MM-DD."},
			{Name: "end_date", Type: "string", Description: "Optional end date YYYY-MM-DD."},
			{Name: "sort_order", Type: "string", Enum: []string{"desc", "asc"}, Description: "'desc' for highest revenue, 'asc' for lowest/weakest branches."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..50, default 20)."},
		},
		ExamplesAR: []string{"أعلى 10 فروع في المبيعات", "أضعف الفروع في السحب وعدد الأصناف"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "branch_name",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			groupBy := strings.ToLower(argString(args, "group_by"))
			if groupBy != "chain" {
				groupBy = "branch"
			}
			chain := cleanChainArg(argString(args, "chain"))
			category := argString(args, "category")
			startDate, err := cleanDateArg(argString(args, "start_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			endDate, err := cleanDateArg(argString(args, "end_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			sortOrder := strings.ToLower(argString(args, "sort_order"))
			orderSQL := "DESC"
			if sortOrder == "asc" {
				orderSQL = "ASC"
			} else {
				sortOrder = "desc"
			}
			limit := ClampLimit(argInt(args, "limit", DefaultToolLimit), DefaultToolLimit, MaxToolLimit)

			branchExpr := "COALESCE(NULLIF(store_name, ''), NULLIF(store_id, ''), 'غير محدد')"
			entityKey := "branch_name"
			if groupBy == "chain" {
				branchExpr = "'إجمالي السلسلة'"
				entityKey = "retailer_chain"
			}

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "category", Value: category},
				{Name: "start_date", Value: startDate},
				{Name: "end_date", Value: endDate},
				{Name: "limit", Value: limit},
			}

			sql := "WITH m AS (" +
				" SELECT * FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@start_date = '' OR transaction_date >= @start_date)" +
				" AND (@end_date = '' OR transaction_date <= @end_date)" +
				")," +
				" g AS (" +
				" SELECT IFNULL(NULLIF(retailer_chain, ''), 'غير محدد') AS retailer_chain," +
				" " + branchExpr + " AS branch_name," +
				" ROUND(IFNULL(SUM(net_revenue), 0), 2) AS net_revenue," +
				" IFNULL(SUM(quantity_sold), 0) AS units_sold," +
				" ROUND(IFNULL(SUM(cartons_sold), 0), 2) AS cartons_sold," +
				" COUNT(DISTINCT COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, ''))) AS active_skus," +
				" MAX(ingested_at) AS ts, MIN(transaction_date) AS min_d, MAX(transaction_date) AS max_d" +
				" FROM m GROUP BY 1, 2" +
				")" +
				" SELECT retailer_chain, branch_name, net_revenue, units_sold, cartons_sold, active_skus," +
				" ROUND(IFNULL(SAFE_DIVIDE(net_revenue, NULLIF(SUM(net_revenue) OVER (), 0)) * 100, 0), 1) AS revenue_share_pct," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_d) OVER () AS _min_period, MAX(max_d) OVER () AS _max_period" +
				" FROM g ORDER BY net_revenue " + orderSQL + ", units_sold " + orderSQL + " LIMIT @limit"

			cleanArgs := map[string]interface{}{"group_by": groupBy, "sort_order": sortOrder, "limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			if category != "" {
				cleanArgs["category"] = category
			}
			if startDate != "" {
				cleanArgs["start_date"] = startDate
			}
			if endDate != "" {
				cleanArgs["end_date"] = endDate
			}
			return BuiltQuery{
				ToolName:      ToolSellOutByChainBranch,
				TitleAR:       "أداء السلاسل والفروع (Sell-Out)",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     entityKey,
			}, nil
		},
	}
}

// 5. sellout_top_skus
func toolSellOutTopSKUsSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "item_code", LabelAR: "كود الصنف", Kind: ColString},
		{Key: "barcode", LabelAR: "الباركود", Kind: ColString},
		{Key: "sku_name", LabelAR: "الصنف", Kind: ColString},
		{Key: "category", LabelAR: "الفئة", Kind: ColString},
		{Key: "net_revenue", LabelAR: "صافي المبيعات", Kind: ColCurrencyEGP},
		{Key: "units_sold", LabelAR: "الوحدات المباعة", Kind: ColUnits},
		{Key: "avg_unit_price", LabelAR: "متوسط سعر البيع", Kind: ColCurrencyEGP},
		{Key: "active_stores", LabelAR: "الفروع النشطة", Kind: ColStores},
		{Key: "revenue_share_pct", LabelAR: "حصة الإيراد", Kind: ColPercent},
	}
	return ToolSpec{
		Name:          ToolSellOutTopSKUs,
		TitleAR:       "ترتيب الأصناف في مبيعات الكاشير (SKUs)",
		DescriptionAR: "يرتب أصناف الشركة من الأعلى مبيعًا (باريتو) أو الأبطأ حركة حسب الإيراد والوحدات وانتشار الفروع.",
		DescriptionEN: "Ranks own-brand SKUs by POS sell-out net revenue (top sellers or slowest movers), including barcode, item_code, units, average selling price, store count, and revenue share %.",
		Tables:        []string{bqsink.TableSellOut},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "category", Type: "string", Description: "Optional product category."},
			{Name: "store", Type: "string", Description: "Optional branch ID or exact branch name (exact match, never a substring)."},
			{Name: "search", Type: "string", Description: "Optional SKU name, item code, or barcode search term."},
			{Name: "start_date", Type: "string", Description: "Optional start date YYYY-MM-DD."},
			{Name: "end_date", Type: "string", Description: "Optional end date YYYY-MM-DD."},
			{Name: "sort_order", Type: "string", Enum: []string{"desc", "asc"}, Description: "'desc' for top SKUs, 'asc' for slowest SKUs."},
			{Name: "limit", Type: "integer", Description: "Max SKUs (1..50, default 20)."},
		},
		ExamplesAR: []string{"أعلى 15 صنف مبيعًا", "أبطأ الأصناف سحبًا في الكاشير"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "sku_name",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			chain := cleanChainArg(argString(args, "chain"))
			category := argString(args, "category")
			store := argString(args, "store")
			search := argString(args, "search")
			startDate, err := cleanDateArg(argString(args, "start_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			endDate, err := cleanDateArg(argString(args, "end_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			sortOrder := strings.ToLower(argString(args, "sort_order"))
			orderSQL := "DESC"
			if sortOrder == "asc" {
				orderSQL = "ASC"
			} else {
				sortOrder = "desc"
			}
			limit := ClampLimit(argInt(args, "limit", DefaultToolLimit), DefaultToolLimit, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "category", Value: category},
				{Name: "store", Value: store},
				{Name: "search", Value: search},
				{Name: "start_date", Value: startDate},
				{Name: "end_date", Value: endDate},
				{Name: "limit", Value: limit},
			}

			sql := "WITH m AS (" +
				" SELECT * FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@store = '' OR " + bqsink.StoreFilterSQL("store_id", "store_name", "@store") + ")" +
				" AND (@search = '' OR STRPOS(LOWER(IFNULL(sku_name, '')), LOWER(@search)) > 0 OR STRPOS(LOWER(IFNULL(item_code, '')), LOWER(@search)) > 0 OR STRPOS(LOWER(IFNULL(barcode, '')), LOWER(@search)) > 0)" +
				" AND (@start_date = '' OR transaction_date >= @start_date)" +
				" AND (@end_date = '' OR transaction_date <= @end_date)" +
				")," +
				" g AS (" +
				" SELECT COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, '')) AS grp," +
				" ANY_VALUE(IFNULL(item_code, '')) AS item_code," +
				" ANY_VALUE(IFNULL(barcode, '')) AS barcode," +
				" ANY_VALUE(IFNULL(sku_name, '')) AS sku_name," +
				" ANY_VALUE(IFNULL(category, '')) AS category," +
				" ROUND(IFNULL(SUM(net_revenue), 0), 2) AS net_revenue," +
				" IFNULL(SUM(quantity_sold), 0) AS units_sold," +
				" ROUND(IFNULL(SAFE_DIVIDE(SUM(net_revenue), NULLIF(SUM(quantity_sold), 0)), 0), 2) AS avg_unit_price," +
				" COUNT(DISTINCT " + bqsink.ActiveStoreKeySQL + ") AS active_stores," +
				" MAX(ingested_at) AS ts, MIN(transaction_date) AS min_d, MAX(transaction_date) AS max_d" +
				" FROM m WHERE COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, '')) IS NOT NULL GROUP BY 1" +
				")" +
				" SELECT item_code, barcode, sku_name, category, net_revenue, units_sold, avg_unit_price, active_stores," +
				" ROUND(IFNULL(SAFE_DIVIDE(net_revenue, NULLIF(SUM(net_revenue) OVER (), 0)) * 100, 0), 1) AS revenue_share_pct," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_d) OVER () AS _min_period, MAX(max_d) OVER () AS _max_period" +
				" FROM g ORDER BY net_revenue " + orderSQL + ", units_sold " + orderSQL + " LIMIT @limit"

			cleanArgs := map[string]interface{}{"sort_order": sortOrder, "limit": limit}
			for k, v := range map[string]string{"chain": chain, "category": category, "store": store, "search": search, "start_date": startDate, "end_date": endDate} {
				if v != "" {
					cleanArgs[k] = v
				}
			}
			return BuiltQuery{
				ToolName:      ToolSellOutTopSKUs,
				TitleAR:       "ترتيب الأصناف في مبيعات الكاشير (SKUs)",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "sku_name",
			}, nil
		},
	}
}

// 6. category_and_competitor_share
func toolCategoryCompetitorSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "category", LabelAR: "الفئة", Kind: ColString},
		{Key: "own_revenue", LabelAR: "مبيعات الشركة", Kind: ColCurrencyEGP},
		{Key: "market_revenue", LabelAR: "إجمالي مبيعات الفئة", Kind: ColCurrencyEGP},
		{Key: "own_share_pct", LabelAR: "حصة الشركة", Kind: ColPercent},
		{Key: "own_units", LabelAR: "وحدات الشركة", Kind: ColUnits},
		{Key: "competitor_suppliers", LabelAR: "عدد الموردين المنافسين", Kind: ColInteger},
		{Key: "top_competitor", LabelAR: "أكبر منافس", Kind: ColString},
	}
	return ToolSpec{
		Name:          ToolCategoryCompetitor,
		TitleAR:       "حصص الفئات والمنافسين",
		DescriptionAR: "يقارن مبيعات الشركة بإجمالي السوق والمنافسين داخل كل فئة من بيانات الكاشير، على مستوى السلسلة، وعلى مستوى فرع بعينه فقط عندما تكون بيانات المنافسين للفترة مخزّنة لكل فرع.",
		DescriptionEN: "Computes own-brand vs total category market revenue, market share %, units, competitor count, and leading competitor supplier per category. Chain-level by default; a branch is answered only when the requested period holds branch-level competitor data, otherwise the call returns branch_competitor_data_unavailable.",
		Tables:        []string{bqsink.TableSellOut},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "category", Type: "string", Description: "Optional category filter."},
			{Name: "store", Type: "string", Description: "Optional branch ID or exact branch name. Competitor and market-share numbers for one branch exist only for periods whose competitor data is stored per branch; for other periods passing a branch returns branch_competitor_data_unavailable (retry at chain level)."},
			{Name: "start_date", Type: "string", Description: "Optional start date YYYY-MM-DD."},
			{Name: "end_date", Type: "string", Description: "Optional end date YYYY-MM-DD."},
			{Name: "limit", Type: "integer", Description: "Max categories (1..30, default 15)."},
		},
		ExamplesAR: []string{"ما حصة الشركة السوقية في كل فئة مقارنة بالمنافسين؟", "من أكبر المنافسين في فئة المنظفات؟"},
		MaxRows:    30,
		Columns:    cols,
		EntityKey:  "category",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			store := competitorBranchArg(args)
			if store != "" && !argBool(args, competitorBranchLevelArg, false) {
				return BuiltQuery{}, ErrBranchCompetitorUnavailable
			}
			chain := cleanChainArg(argString(args, "chain"))
			category := argString(args, "category")
			startDate, err := cleanDateArg(argString(args, "start_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			endDate, err := cleanDateArg(argString(args, "end_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			limit := ClampLimit(argInt(args, "limit", 15), 15, 30)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "category", Value: category},
				{Name: "start_date", Value: startDate},
				{Name: "end_date", Value: endDate},
				{Name: "limit", Value: limit},
				{Name: "store", Value: store},
			}

			sql := "WITH m AS (" +
				" SELECT *, (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '') AS is_own" +
				" FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@start_date = '' OR transaction_date >= @start_date)" +
				" AND (@end_date = '' OR transaction_date <= @end_date)" +
				" AND (@store = '' OR " + bqsink.StoreFilterSQL("store_id", "store_name", "@store") + ")" +
				")," +
				" comp AS (" +
				" SELECT IFNULL(NULLIF(category, ''), 'غير مصنف') AS category, TRIM(IFNULL(supplier, '')) AS sup, SUM(IFNULL(net_revenue, 0)) AS rev" +
				" FROM m WHERE NOT is_own AND TRIM(IFNULL(supplier, '')) != '' GROUP BY 1, 2" +
				")," +
				" top_comp AS (" +
				" SELECT category, ARRAY_AGG(sup ORDER BY rev DESC LIMIT 1)[SAFE_OFFSET(0)] AS top_competitor, COUNT(DISTINCT sup) AS comp_cnt FROM comp GROUP BY 1" +
				")," +
				" cat AS (" +
				" SELECT IFNULL(NULLIF(category, ''), 'غير مصنف') AS category," +
				" ROUND(IFNULL(SUM(IF(is_own, net_revenue, 0)), 0), 2) AS own_revenue," +
				" ROUND(IFNULL(SUM(net_revenue), 0), 2) AS market_revenue," +
				" IFNULL(SUM(IF(is_own, quantity_sold, 0)), 0) AS own_units," +
				" MAX(ingested_at) AS ts, MIN(transaction_date) AS min_d, MAX(transaction_date) AS max_d" +
				" FROM m GROUP BY 1" +
				")" +
				" SELECT c.category, c.own_revenue, c.market_revenue," +
				" ROUND(IFNULL(SAFE_DIVIDE(c.own_revenue, NULLIF(c.market_revenue, 0)) * 100, 0), 1) AS own_share_pct," +
				" c.own_units," +
				" IFNULL(tc.comp_cnt, 0) AS competitor_suppliers," +
				" IFNULL(tc.top_competitor, 'لا يوجد') AS top_competitor," +
				" MAX(c.ts) OVER () AS _fresh_ts, MIN(c.min_d) OVER () AS _min_period, MAX(c.max_d) OVER () AS _max_period" +
				" FROM cat c LEFT JOIN top_comp tc ON c.category = tc.category" +
				" ORDER BY c.own_revenue DESC, c.market_revenue DESC LIMIT @limit"

			cleanArgs := map[string]interface{}{"limit": limit}
			for k, v := range map[string]string{"chain": chain, "category": category, "store": store, "start_date": startDate, "end_date": endDate} {
				if v != "" {
					cleanArgs[k] = v
				}
			}
			return BuiltQuery{
				ToolName:      ToolCategoryCompetitor,
				TitleAR:       "حصص الفئات والمنافسين",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "category",
			}, nil
		},
	}
}

// 7. pricing_and_margin_compliance
func toolPricingMarginSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "retailer_chain", LabelAR: "السلسلة", Kind: ColString},
		{Key: "item_code", LabelAR: "كود الصنف", Kind: ColString},
		{Key: "sku_name", LabelAR: "الصنف", Kind: ColString},
		{Key: "avg_selling_price", LabelAR: "متوسط سعر الرف", Kind: ColCurrencyEGP},
		{Key: "recommended_price", LabelAR: "السعر الرسمي للمستهلك", Kind: ColCurrencyEGP},
		{Key: "price_delta_pct", LabelAR: "انحراف السعر", Kind: ColPercent},
		{Key: "net_revenue", LabelAR: "صافي المبيعات", Kind: ColCurrencyEGP},
		{Key: "retailer_margin_pct", LabelAR: "هامش السلسلة", Kind: ColPercent},
	}
	return ToolSpec{
		Name:          ToolPricingMargin,
		TitleAR:       "التزام التسعير وهوامش السلاسل",
		DescriptionAR: "يفحص انحراف أسعار البيع الفعلية على الرف عن السعر الرسمي للمستهلك (RSP) وهامش ربح السلاسل.",
		DescriptionEN: "Evaluates shelf selling price vs official recommended consumer price (price_delta_pct) and retailer gross margin % per SKU and chain.",
		Tables:        []string{bqsink.TableSellOut, bqsink.TableAggSkuCostMargin},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "category", Type: "string", Description: "Optional product category."},
			{Name: "violations_only", Type: "boolean", Description: "When true, keeps only SKUs whose shelf price deviates by >=5% from official RSP."},
			{Name: "start_date", Type: "string", Description: "Optional start date YYYY-MM-DD."},
			{Name: "end_date", Type: "string", Description: "Optional end date YYYY-MM-DD."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..50, default 20)."},
		},
		ExamplesAR: []string{"ما الأصناف التي بها انحراف سعري عن السعر الرسمي؟", "تحليل هامش ربح السلاسل والتزام الأسعار"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "sku_name",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			soRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellOut)
			if err != nil {
				return BuiltQuery{}, err
			}
			chain := cleanChainArg(argString(args, "chain"))
			category := argString(args, "category")
			violationsOnly := argBool(args, "violations_only", false)
			startDate, err := cleanDateArg(argString(args, "start_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			endDate, err := cleanDateArg(argString(args, "end_date"))
			if err != nil {
				return BuiltQuery{}, err
			}
			limit := ClampLimit(argInt(args, "limit", DefaultToolLimit), DefaultToolLimit, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "category", Value: category},
				{Name: "violations_only", Value: violationsOnly},
				{Name: "start_date", Value: startDate},
				{Name: "end_date", Value: endDate},
				{Name: "limit", Value: limit},
				costFromParam(args),
			}

			sql := "WITH m AS (" +
				" SELECT * FROM (" + sellOutServingView(soRef) + ")" +
				" WHERE (IFNULL(is_own_brand, FALSE) OR TRIM(IFNULL(supplier, '')) = '')" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@category = '' OR LOWER(IFNULL(category, '')) = LOWER(@category) OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@start_date = '' OR transaction_date >= @start_date)" +
				" AND (@end_date = '' OR transaction_date <= @end_date)" +
				")," +
				" g AS (" +
				" SELECT IFNULL(NULLIF(retailer_chain, ''), 'غير محدد') AS retailer_chain," +
				" COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, '')) AS grp," +
				" ANY_VALUE(IFNULL(item_code, '')) AS item_code," +
				" ANY_VALUE(IFNULL(sku_name, '')) AS sku_name," +
				" ROUND(IFNULL(SAFE_DIVIDE(SUM(net_revenue), NULLIF(SUM(quantity_sold), 0)), 0), 2) AS avg_selling_price," +
				" ROUND(IFNULL(MAX(IF(recommended_price > 0, recommended_price, NULL)), 0), 2) AS recommended_price," +
				" ROUND(IFNULL(SUM(net_revenue), 0), 2) AS net_revenue," +
				" ROUND(SAFE_DIVIDE(SUM(IF(" + costedRowSQL + ", retailer_gross_profit, 0)), NULLIF(SUM(IF(" + costedRowSQL + ", net_revenue, 0)), 0)) * 100, 1) AS retailer_margin_pct," +
				" MAX(ingested_at) AS ts, MIN(transaction_date) AS min_d, MAX(transaction_date) AS max_d" +
				" FROM m WHERE COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(sku_name, '')) IS NOT NULL GROUP BY 1, 2" +
				")," +
				" calc AS (" +
				" SELECT *, ROUND(IF(recommended_price > 0, SAFE_DIVIDE(avg_selling_price - recommended_price, recommended_price) * 100, 0), 1) AS price_delta_pct FROM g" +
				")" +
				" SELECT retailer_chain, item_code, sku_name, avg_selling_price, recommended_price, price_delta_pct, net_revenue, retailer_margin_pct," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_d) OVER () AS _min_period, MAX(max_d) OVER () AS _max_period" +
				" FROM calc WHERE (NOT @violations_only OR (recommended_price > 0 AND ABS(price_delta_pct) >= 5.0))" +
				" ORDER BY ABS(price_delta_pct) DESC, net_revenue DESC LIMIT @limit"

			cleanArgs := map[string]interface{}{"violations_only": violationsOnly, "limit": limit}
			for k, v := range map[string]string{"chain": chain, "category": category, "start_date": startDate, "end_date": endDate} {
				if v != "" {
					cleanArgs[k] = v
				}
			}
			return BuiltQuery{
				ToolName:      ToolPricingMargin,
				TitleAR:       "التزام التسعير وهوامش السلاسل",
				Tables:        []string{bqsink.TableSellOut},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "sku_name",
				NotesAR:       []string{storedCostNoteAR},
			}, nil
		},
	}
}

// 8. sellin_summary_and_trends
func toolSellInSummarySpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "dimension", LabelAR: "البُعد", Kind: ColString},
		{Key: "net_value_egp", LabelAR: "صافي التوريد", Kind: ColCurrencyEGP},
		{Key: "net_qty_cases", LabelAR: "صافي الكراتين", Kind: ColCases},
		{Key: "total_units", LabelAR: "إجمالي الوحدات", Kind: ColUnits},
		{Key: "weight_tons", LabelAR: "الوزن بالطن", Kind: ColTons},
		{Key: "expected_value_egp", LabelAR: "المتوقع لنهاية الشهر", Kind: ColCurrencyEGP},
		{Key: "active_skus", LabelAR: "الأصناف الموردة", Kind: ColSKUs},
	}
	return ToolSpec{
		Name:          ToolSellInSummary,
		TitleAR:       "ملخص واتجاهات التوريد (Sell-In)",
		DescriptionAR: "يجمع بيانات التوريد الفعلية من sell_in_records حسب الشهر أو العلامة التجارية أو السلسلة أو الإقليم أو المندوب.",
		DescriptionEN: "Aggregates actual supplier Sell-In records (excluding Plan sheets) by month, brand, chain, region, or sales_rep: net value EGP, cases, units, tons, expected value, and distinct SKUs.",
		Tables:        []string{bqsink.TableSellIn},
		Params: []ToolParamDoc{
			{Name: "group_by", Type: "string", Enum: []string{"month", "brand", "chain", "region", "sales_rep"}, Description: "Grouping dimension (default 'month')."},
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "year", Type: "integer", Description: "Optional 4-digit year (e.g. 2026)."},
			{Name: "month", Type: "integer", Description: "Optional month 1..12."},
			{Name: "brand", Type: "string", Description: "Optional brand filter."},
			{Name: "region_code", Type: "string", Description: "Optional region code (e.g. ALX, CIR, TNT)."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..50, default 24)."},
		},
		ExamplesAR: []string{"ملخص التوريد الشهري خلال 2026", "توريد العلامات التجارية والأقاليم"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "dimension",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			siRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellIn)
			if err != nil {
				return BuiltQuery{}, err
			}
			groupBy := strings.ToLower(argString(args, "group_by"))
			dimExpr := "FORMAT('%04d-%02d', year, month_num)"
			orderSQL := "dimension ASC"
			switch groupBy {
			case "brand":
				dimExpr = "IFNULL(NULLIF(brand, ''), 'غير محدد')"
				orderSQL = "net_value_egp DESC"
			case "chain":
				dimExpr = "IFNULL(NULLIF(retailer_chain, ''), 'fathalla')"
				orderSQL = "net_value_egp DESC"
			case "region":
				dimExpr = "COALESCE(NULLIF(governorate, ''), NULLIF(region_code, ''), 'غير محدد')"
				orderSQL = "net_value_egp DESC"
			case "sales_rep":
				dimExpr = "IFNULL(NULLIF(sales_rep, ''), 'غير محدد')"
				orderSQL = "net_value_egp DESC"
			default:
				groupBy = "month"
			}

			chain := cleanChainArg(argString(args, "chain"))
			year := argInt(args, "year", 0)
			if year < 2000 || year > 2100 {
				year = 0
			}
			month := argInt(args, "month", 0)
			if month < 1 || month > 12 {
				month = 0
			}
			brand := argString(args, "brand")
			region := strings.ToUpper(argString(args, "region_code"))
			limit := ClampLimit(argInt(args, "limit", 24), 24, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "year", Value: year},
				{Name: "month", Value: month},
				{Name: "brand", Value: brand},
				{Name: "region", Value: region},
				{Name: "limit", Value: limit},
			}

			sql := "WITH s AS (" +
				" SELECT * FROM (" + sellInServingView(siRef) + ")" +
				" WHERE IFNULL(source_kind, '') != 'plan'" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@year = 0 OR year = @year)" +
				" AND (@month = 0 OR month_num = @month)" +
				" AND (@brand = '' OR STRPOS(LOWER(IFNULL(brand, '')), LOWER(@brand)) > 0)" +
				" AND (@region = '' OR UPPER(IFNULL(region_code, '')) = @region)" +
				")," +
				" g AS (" +
				" SELECT " + dimExpr + " AS dimension," +
				" ROUND(IFNULL(SUM(" + bqsink.SignedSellInSQL("net_value_egp") + "), 0), 2) AS net_value_egp," +
				" ROUND(IFNULL(SUM(" + bqsink.SignedSellInSQL("net_qty_cases") + "), 0), 2) AS net_qty_cases," +
				" IFNULL(SUM(CAST(" + bqsink.SignedSellInSQL("IF(IFNULL(total_units_supplied, 0) != 0, total_units_supplied, CAST(ROUND(net_qty_cases * IF(IFNULL(units_per_carton, 0) > 0, units_per_carton, 12)) AS INT64))") + " AS INT64)), 0) AS total_units," +
				" ROUND(IFNULL(SUM(" + bqsink.SignedSellInSQL("weight_tons") + "), 0), 2) AS weight_tons," +
				" ROUND(IFNULL(SUM(" + bqsink.SignedSellInSQL("expected_value_egp") + "), 0), 2) AS expected_value_egp," +
				" COUNT(DISTINCT COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), NULLIF(item_name, ''))) AS active_skus," +
				" MAX(ingested_at) AS ts, MIN(period_month) AS min_p, MAX(period_month) AS max_p" +
				" FROM s GROUP BY 1" +
				")" +
				" SELECT dimension, net_value_egp, net_qty_cases, total_units, weight_tons, expected_value_egp, active_skus," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_p) OVER () AS _min_period, MAX(max_p) OVER () AS _max_period" +
				" FROM g ORDER BY " + orderSQL + " LIMIT @limit"

			cleanArgs := map[string]interface{}{"group_by": groupBy, "limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			if year > 0 {
				cleanArgs["year"] = year
			}
			if month > 0 {
				cleanArgs["month"] = month
			}
			if brand != "" {
				cleanArgs["brand"] = brand
			}
			if region != "" {
				cleanArgs["region_code"] = region
			}
			return BuiltQuery{
				ToolName:      ToolSellInSummary,
				TitleAR:       "ملخص واتجاهات التوريد (Sell-In)",
				Tables:        []string{bqsink.TableSellIn},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "dimension",
			}, nil
		},
	}
}

// 9. sellin_returns_analysis
func toolSellInReturnsSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "entity_label", LabelAR: "الصنف / العميل / الشهر", Kind: ColString},
		{Key: "gross_sales_egp", LabelAR: "إجمالي التوريد الموجب", Kind: ColCurrencyEGP},
		{Key: "returns_value_egp", LabelAR: "قيمة المرتجعات الفعلية", Kind: ColCurrencyEGP},
		{Key: "returns_cases", LabelAR: "كراتين المرتجعات", Kind: ColCases},
		{Key: "return_rate_pct", LabelAR: "نسبة المرتجع", Kind: ColPercent},
		{Key: "reversals_value_egp", LabelAR: "إلغاء فواتير (SHIP DT)", Kind: ColCurrencyEGP},
	}
	return ToolSpec{
		Name:          ToolSellInReturns,
		TitleAR:       "تحليل مرتجعات التوريد",
		DescriptionAR: "يحلل المرتجعات الفعلية مفصولة عن إلغاءات الفواتير (*-SHIP DT) حسب الصنف أو الفرع أو الشهر.",
		DescriptionEN: "Analyzes supplier Sell-In returns separating real goods returns from *-SHIP DT invoice reversals, grouped by sku, branch, or month.",
		Tables:        []string{bqsink.TableSellIn},
		Params: []ToolParamDoc{
			{Name: "group_by", Type: "string", Enum: []string{"sku", "branch", "month"}, Description: "Grouping grain: 'sku' (default), 'branch', or 'month'."},
			{Name: "chain", Type: "string", Description: "Optional retail chain code."},
			{Name: "year", Type: "integer", Description: "Optional 4-digit year."},
			{Name: "month", Type: "integer", Description: "Optional month 1..12."},
			{Name: "brand", Type: "string", Description: "Optional brand filter."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..50, default 15)."},
		},
		ExamplesAR: []string{"ما أعلى الأصناف في المرتجعات؟", "نسبة المرتجعات حسب الشهر أو العميل"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "entity_label",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			siRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableSellIn)
			if err != nil {
				return BuiltQuery{}, err
			}
			groupBy := strings.ToLower(argString(args, "group_by"))
			dimExpr := "COALESCE(NULLIF(item_name, ''), NULLIF(item_code, ''), 'غير محدد')"
			orderSQL := "returns_value_egp DESC, gross_sales_egp DESC"
			switch groupBy {
			case "branch":
				dimExpr = "COALESCE(NULLIF(customer_name, ''), NULLIF(customer_branch_code, ''), 'غير محدد')"
			case "month":
				dimExpr = "FORMAT('%04d-%02d', year, month_num)"
				orderSQL = "entity_label ASC"
			default:
				groupBy = "sku"
			}

			chain := cleanChainArg(argString(args, "chain"))
			year := argInt(args, "year", 0)
			if year < 2000 || year > 2100 {
				year = 0
			}
			month := argInt(args, "month", 0)
			if month < 1 || month > 12 {
				month = 0
			}
			brand := argString(args, "brand")
			limit := ClampLimit(argInt(args, "limit", 15), 15, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: chain},
				{Name: "year", Value: year},
				{Name: "month", Value: month},
				{Name: "brand", Value: brand},
				{Name: "limit", Value: limit},
			}

			isReturnExpr := bqsink.SellInIsReturnSQL
			isReversalExpr := "ENDS_WITH(UPPER(REGEXP_REPLACE(TRIM(IFNULL(location_code, '')), r'\\s+', ' ')), '-SHIP DT')"

			sql := "WITH s AS (" +
				" SELECT *, " + isReturnExpr + " AS is_ret, " + isReversalExpr + " AS is_rev" +
				" FROM (" + sellInServingView(siRef) + ")" +
				" WHERE IFNULL(source_kind, '') != 'plan'" +
				" AND (@chain = '' OR LOWER(IFNULL(retailer_chain, '')) = @chain)" +
				" AND (@year = 0 OR year = @year)" +
				" AND (@month = 0 OR month_num = @month)" +
				" AND (@brand = '' OR STRPOS(LOWER(IFNULL(brand, '')), LOWER(@brand)) > 0)" +
				")," +
				" g AS (" +
				" SELECT " + dimExpr + " AS entity_label," +
				" ROUND(IFNULL(SUM(IF(NOT is_ret AND net_value_egp > 0, net_value_egp, 0)), 0), 2) AS gross_sales_egp," +
				" ROUND(IFNULL(SUM(IF(is_ret AND NOT is_rev, ABS(net_value_egp), 0)), 0), 2) AS returns_value_egp," +
				" ROUND(IFNULL(SUM(IF(is_ret AND NOT is_rev, ABS(net_qty_cases), 0)), 0), 2) AS returns_cases," +
				" ROUND(IFNULL(SUM(IF(is_ret AND is_rev, ABS(net_value_egp), 0)), 0), 2) AS reversals_value_egp," +
				" MAX(ingested_at) AS ts, MIN(period_month) AS min_p, MAX(period_month) AS max_p" +
				" FROM s GROUP BY 1" +
				")" +
				" SELECT entity_label, gross_sales_egp, returns_value_egp, returns_cases," +
				" ROUND(IFNULL(SAFE_DIVIDE(returns_value_egp, NULLIF(gross_sales_egp, 0)) * 100, 0), 2) AS return_rate_pct," +
				" reversals_value_egp," +
				" MAX(ts) OVER () AS _fresh_ts, MIN(min_p) OVER () AS _min_period, MAX(max_p) OVER () AS _max_period" +
				" FROM g WHERE (returns_value_egp > 0 OR reversals_value_egp > 0 OR @group_by_mode = 'month')" +
				" ORDER BY " + orderSQL + " LIMIT @limit"

			params = append(params, bigquery.QueryParameter{Name: "group_by_mode", Value: groupBy})
			cleanArgs := map[string]interface{}{"group_by": groupBy, "limit": limit}
			if chain != "" {
				cleanArgs["chain"] = chain
			}
			if year > 0 {
				cleanArgs["year"] = year
			}
			if month > 0 {
				cleanArgs["month"] = month
			}
			if brand != "" {
				cleanArgs["brand"] = brand
			}
			return BuiltQuery{
				ToolName:      ToolSellInReturns,
				TitleAR:       "تحليل مرتجعات التوريد",
				Tables:        []string{bqsink.TableSellIn},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "entity_label",
			}, nil
		},
	}
}

// 10. sell_through_and_inventory
func toolSellThroughInventorySpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "period_month", LabelAR: "الشهر", Kind: ColString},
		{Key: "chain", LabelAR: "السلسلة", Kind: ColString},
		{Key: "sell_in_cases", LabelAR: "كراتين التوريد", Kind: ColCases},
		{Key: "sell_in_value_egp", LabelAR: "قيمة التوريد", Kind: ColCurrencyEGP},
		{Key: "sell_out_est_cases", LabelAR: "كراتين السحب الفعلي", Kind: ColCases},
		{Key: "sell_through_rate_pct", LabelAR: "نسبة التصريف", Kind: ColPercent},
		{Key: "closing_stock_cases", LabelAR: "الرصيد الختامي (كرتونة)", Kind: ColCases},
		{Key: "closing_stock_value_egp", LabelAR: "قيمة الرصيد الختامي", Kind: ColCurrencyEGP},
	}
	return ToolSpec{
		Name:          ToolSellThroughInventory,
		TitleAR:       "معدل التصريف والرصيد المخزني (Sell-Through)",
		DescriptionAR: "يعرض مطابقة التوريد مقابل السحب ونسبة التصريف والرصيد الدفتري الختامي الشهري من جدول agg_sell_through.",
		DescriptionEN: "Reads precomputed CPFR monthly sell-through rate %, sell-in cases/value, estimated sell-out cases, and closing stock balance (cases & EGP) from agg_sell_through.",
		Tables:        []string{bqsink.TableAggSellThrough},
		Params: []ToolParamDoc{
			{Name: "chain", Type: "string", Description: "Retail chain code or 'all' (default 'all')."},
			{Name: "year", Type: "integer", Description: "Optional 4-digit year."},
			{Name: "month", Type: "integer", Description: "Optional month 1..12."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..36, default 12)."},
		},
		ExamplesAR: []string{"ما معدل تصريف المخزون والرصيد المتبقي شهريًا؟", "فجوة التوريد والسحب في السلاسل"},
		MaxRows:    36,
		Columns:    cols,
		EntityKey:  "period_month",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			stRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableAggSellThrough)
			if err != nil {
				return BuiltQuery{}, err
			}
			rawChain := strings.ToLower(strings.TrimSpace(argString(args, "chain")))
			if rawChain == "" || rawChain == "الكل" {
				rawChain = "all"
			}
			year := argInt(args, "year", 0)
			if year < 2000 || year > 2100 {
				year = 0
			}
			month := argInt(args, "month", 0)
			if month < 1 || month > 12 {
				month = 0
			}
			limit := ClampLimit(argInt(args, "limit", 12), 12, 36)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "chain", Value: rawChain},
				{Name: "year", Value: year},
				{Name: "month", Value: month},
				{Name: "limit", Value: limit},
			}

			sql := "WITH st AS (" +
				" SELECT FORMAT('%04d-%02d', year, month) AS period_month," +
				" IFNULL(chain, 'all') AS chain," +
				" ROUND(IFNULL(sell_in_cases, 0), 2) AS sell_in_cases," +
				" ROUND(IFNULL(sell_in_value_egp, 0), 2) AS sell_in_value_egp," +
				" ROUND(IFNULL(sell_out_est_cases, 0), 2) AS sell_out_est_cases," +
				" ROUND(IFNULL(sell_through_rate_pct, 0), 1) AS sell_through_rate_pct," +
				" ROUND(IFNULL(closing_stock_cases, 0), 2) AS closing_stock_cases," +
				" ROUND(IFNULL(closing_stock_value_egp, 0), 2) AS closing_stock_value_egp," +
				" ingested_at" +
				" FROM " + stRef +
				" WHERE tenant_id = @tenant_id" +
				" AND (@chain = '*' OR LOWER(IFNULL(chain, '')) = @chain)" +
				" AND (@year = 0 OR year = @year)" +
				" AND (@month = 0 OR month = @month)" +
				")" +
				" SELECT period_month, chain, sell_in_cases, sell_in_value_egp, sell_out_est_cases, sell_through_rate_pct, closing_stock_cases, closing_stock_value_egp," +
				" MAX(ingested_at) OVER () AS _fresh_ts, MIN(period_month) OVER () AS _min_period, MAX(period_month) OVER () AS _max_period" +
				" FROM st ORDER BY period_month ASC, chain ASC LIMIT @limit"

			cleanArgs := map[string]interface{}{"chain": rawChain, "limit": limit}
			if year > 0 {
				cleanArgs["year"] = year
			}
			if month > 0 {
				cleanArgs["month"] = month
			}
			return BuiltQuery{
				ToolName:      ToolSellThroughInventory,
				TitleAR:       "معدل التصريف والرصيد المخزني (Sell-Through)",
				Tables:        []string{bqsink.TableAggSellThrough},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "period_month",
			}, nil
		},
	}
}

// 11. product_master_catalog
func toolProductMasterCatalogSpec() ToolSpec {
	cols := []ColumnSpec{
		{Key: "item_code", LabelAR: "كود الصنف", Kind: ColString},
		{Key: "barcode", LabelAR: "الباركود", Kind: ColString},
		{Key: "official_name", LabelAR: "اسم الصنف الرسمي", Kind: ColString},
		{Key: "brand", LabelAR: "العلامة التجارية", Kind: ColString},
		{Key: "category", LabelAR: "الفئة", Kind: ColString},
		{Key: "units_per_carton", LabelAR: "شد الكرتونة", Kind: ColInteger},
		{Key: "unit_price_incl_vat", LabelAR: "سعر العبوة شامل الضريبة", Kind: ColCurrencyEGP},
		{Key: "carton_price_incl_vat", LabelAR: "سعر الكرتونة شامل الضريبة", Kind: ColCurrencyEGP},
		{Key: "net_carton_invoice_cost", LabelAR: "صافي تكلفة الكرتونة", Kind: ColCurrencyEGP},
	}
	return ToolSpec{
		Name:          ToolProductMasterCatalog,
		TitleAR:       "كارتة الأصناف والأسعار الرسمية (Product Master)",
		DescriptionAR: "يستعلم من أحدث نسخة لكارتة الأصناف والأسعار المعتمدة عن الأكواد والباركود والشد والأسعار.",
		DescriptionEN: "Queries the latest deduplicated Product Master catalog (product_master_items) by brand, category, item_type, active status, or search text.",
		Tables:        []string{bqsink.TableProductMaster},
		Params: []ToolParamDoc{
			{Name: "brand", Type: "string", Description: "Optional brand filter."},
			{Name: "category", Type: "string", Description: "Optional category filter."},
			{Name: "item_type", Type: "string", Description: "Optional item type ('عادي' or 'عرض')."},
			{Name: "search", Type: "string", Description: "Optional item code, barcode, or product name substring."},
			{Name: "active_only", Type: "boolean", Description: "When true, returns only items marked active in chains."},
			{Name: "limit", Type: "integer", Description: "Max rows (1..50, default 25)."},
		},
		ExamplesAR: []string{"أسعار وشد كرتونة أصناف فيبا في كارتة الأصناف", "الأصناف غير النشطة في السلاسل"},
		MaxRows:    MaxToolLimit,
		Columns:    cols,
		EntityKey:  "official_name",
		Build: func(projectID, dataset, tenantID string, args map[string]interface{}) (BuiltQuery, error) {
			pmRef, err := QualifiedTableRef(projectID, dataset, bqsink.TableProductMaster)
			if err != nil {
				return BuiltQuery{}, err
			}
			brand := argString(args, "brand")
			category := argString(args, "category")
			itemType := argString(args, "item_type")
			search := argString(args, "search")
			activeOnly := argBool(args, "active_only", false)
			limit := ClampLimit(argInt(args, "limit", 25), 25, MaxToolLimit)

			params := []bigquery.QueryParameter{
				{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
				{Name: "brand", Value: brand},
				{Name: "category", Value: category},
				{Name: "item_type", Value: itemType},
				{Name: "search", Value: search},
				{Name: "active_only", Value: activeOnly},
				{Name: "limit", Value: limit},
			}

			sql := "WITH pm AS (" +
				" SELECT * FROM " + pmRef +
				" WHERE tenant_id = @tenant_id" +
				" QUALIFY ROW_NUMBER() OVER (PARTITION BY COALESCE(NULLIF(item_code, ''), NULLIF(barcode, ''), official_name) ORDER BY ingested_at DESC) = 1" +
				")," +
				" f AS (" +
				" SELECT IFNULL(item_code, '') AS item_code, IFNULL(barcode, '') AS barcode," +
				" IFNULL(official_name, '') AS official_name, IFNULL(brand, '') AS brand, IFNULL(category, '') AS category," +
				" IFNULL(units_per_carton, 0) AS units_per_carton," +
				" ROUND(IFNULL(unit_price_incl_vat, 0), 2) AS unit_price_incl_vat," +
				" ROUND(IFNULL(carton_price_incl_vat, 0), 2) AS carton_price_incl_vat," +
				" ROUND(IFNULL(net_carton_invoice_cost, 0), 2) AS net_carton_invoice_cost," +
				" ingested_at, period_month" +
				" FROM pm" +
				" WHERE (@brand = '' OR STRPOS(LOWER(IFNULL(brand, '')), LOWER(@brand)) > 0)" +
				" AND (@category = '' OR STRPOS(LOWER(IFNULL(category, '')), LOWER(@category)) > 0)" +
				" AND (@item_type = '' OR IFNULL(item_type, '') = @item_type)" +
				" AND (@search = '' OR STRPOS(LOWER(IFNULL(official_name, '')), LOWER(@search)) > 0 OR STRPOS(LOWER(IFNULL(item_code, '')), LOWER(@search)) > 0 OR STRPOS(LOWER(IFNULL(barcode, '')), LOWER(@search)) > 0)" +
				" AND (NOT @active_only OR IFNULL(is_active_in_chains, FALSE))" +
				")" +
				" SELECT item_code, barcode, official_name, brand, category, units_per_carton, unit_price_incl_vat, carton_price_incl_vat, net_carton_invoice_cost," +
				" MAX(ingested_at) OVER () AS _fresh_ts, MIN(IFNULL(period_month, '')) OVER () AS _min_period, MAX(IFNULL(period_month, '')) OVER () AS _max_period" +
				" FROM f ORDER BY brand ASC, official_name ASC LIMIT @limit"

			cleanArgs := map[string]interface{}{"active_only": activeOnly, "limit": limit}
			for k, v := range map[string]string{"brand": brand, "category": category, "item_type": itemType, "search": search} {
				if v != "" {
					cleanArgs[k] = v
				}
			}
			return BuiltQuery{
				ToolName:      ToolProductMasterCatalog,
				TitleAR:       "كارتة الأصناف والأسعار الرسمية (Product Master)",
				Tables:        []string{bqsink.TableProductMaster},
				SanitizedArgs: cleanArgs,
				SQL:           sql,
				Params:        params,
				Columns:       cols,
				EntityKey:     "official_name",
			}, nil
		},
	}
}

// BigQueryToolRunner executes vetted parameterized BigQuery tools with dry-run byte cap & per-query timeout.
type BigQueryToolRunner struct {
	client           BQQueryClient
	projectID        string
	dataset          string
	maxBytesPerQuery int64
	queryTimeout     time.Duration
	nowFn            func() time.Time
	costFrom         func(tenantID string) string
}

// WithPriceListEffectiveFrom sets the tenant's price-list effective date (YYYY-MM-DD) lookup; profit
// and margin tools leave out months before it.
func (r *BigQueryToolRunner) WithPriceListEffectiveFrom(fn func(tenantID string) string) *BigQueryToolRunner {
	r.costFrom = fn
	return r
}

// NewBigQueryToolRunner constructs a guarded BigQueryToolRunner.
func NewBigQueryToolRunner(client BQQueryClient, cfg ChatBQConfig) *BigQueryToolRunner {
	maxBytes := cfg.MaxBytesPerQuery
	if maxBytes <= 0 {
		maxBytes = DefaultMaxBytesPerQuery
	}
	timeout := cfg.QueryTimeout
	if timeout <= 0 {
		timeout = DefaultQueryTimeout
	}
	return &BigQueryToolRunner{
		client:           client,
		projectID:        strings.TrimSpace(cfg.ProjectID),
		dataset:          strings.TrimSpace(cfg.Dataset),
		maxBytesPerQuery: maxBytes,
		queryTimeout:     timeout,
		nowFn:            time.Now,
	}
}

// ExecuteTool validates the tool name, builds parameterized SQL, verifies guardrails, dry-runs byte cap, and executes.
func (r *BigQueryToolRunner) ExecuteTool(ctx context.Context, tenantID, toolName string, args map[string]interface{}) (*ToolExecutionResult, error) {
	if r == nil || r.client == nil {
		return nil, fmt.Errorf("chat BigQuery client is not configured")
	}
	tenantID = strings.TrimSpace(tenantID)
	if tenantID == "" || tenantID == "all" || tenantID == "*" || tenantID == "system" || tenantID == "tenant-all" || tenantID == "tenant-system" {
		return nil, fmt.Errorf("valid tenant_id is required")
	}
	tenantID = bqsink.NormalizeTenant(tenantID)
	spec, ok := findToolSpec(toolName)
	if !ok {
		return nil, fmt.Errorf("disallowed tool %q", toolName)
	}

	scoped := make(map[string]interface{}, len(args)+1)
	for k, v := range args {
		scoped[k] = v
	}
	scoped[costFromArg] = ""
	if r.costFrom != nil {
		scoped[costFromArg] = r.costFrom(tenantID)
	}
	delete(scoped, competitorBranchLevelArg)
	if toolName == ToolCategoryCompetitor && competitorBranchArg(scoped) != "" {
		level, err := r.competitorBranchLevel(ctx, tenantID, scoped)
		if err != nil {
			return nil, err
		}
		scoped[competitorBranchLevelArg] = level
	}
	built, err := spec.Build(r.projectID, r.dataset, tenantID, scoped)
	if err != nil {
		return nil, err
	}
	if err := ValidateReadOnlyParameterizedSQL(built.SQL, r.projectID, r.dataset, built.Params); err != nil {
		return nil, err
	}

	qctx, cancel := context.WithTimeout(ctx, r.queryTimeout)
	defer cancel()

	estBytes, err := r.client.DryRun(qctx, built.SQL, built.Params)
	if err != nil {
		if isMissingBQTableErr(err) {
			return emptyToolResult(built, r.dataset, r.nowFn()), nil
		}
		return nil, fmt.Errorf("%w: dry-run %s: %w", ErrBigQueryExecution, toolName, err)
	}
	if estBytes > r.maxBytesPerQuery {
		return nil, fmt.Errorf("%w: tool=%s estimated=%d max=%d", ErrDryRunBytesCapExceeded, toolName, estBytes, r.maxBytesPerQuery)
	}

	rawRows, jobMeta, err := r.client.Query(qctx, built.SQL, built.Params, r.maxBytesPerQuery)
	if err != nil {
		if isMissingBQTableErr(err) {
			return emptyToolResult(built, r.dataset, r.nowFn()), nil
		}
		return nil, fmt.Errorf("%w: query %s: %w", ErrBigQueryExecution, toolName, err)
	}
	if jobMeta.BytesProcessed == 0 {
		jobMeta.BytesProcessed = estBytes
	}

	freshness := DataFreshness{
		QueriedAt: r.nowFn().UTC().Format(time.RFC3339),
	}
	cleanRows := make([]map[string]interface{}, 0, len(rawRows))
	for _, row := range rawRows {
		if ts, ok := row["_fresh_ts"].(string); ok && ts != "" && freshness.LastIngestedAt == "" {
			freshness.LastIngestedAt = ts
		}
		if minP, ok := row["_min_period"].(string); ok && minP != "" && freshness.MinPeriod == "" {
			freshness.MinPeriod = minP
		}
		if maxP, ok := row["_max_period"].(string); ok && maxP != "" && freshness.MaxPeriod == "" {
			freshness.MaxPeriod = maxP
		}
		cleaned := make(map[string]interface{}, len(built.Columns))
		for _, col := range built.Columns {
			val := row[col.Key]
			if col.Kind == ColString {
				if val == nil {
					cleaned[col.Key] = ""
				} else {
					cleaned[col.Key] = SanitizeDataString(fmt.Sprint(val))
				}
			} else {
				cleaned[col.Key] = toFloat64(val)
			}
		}
		cleanRows = append(cleanRows, cleaned)
	}

	qualTables := make([]string, len(built.Tables))
	for i, t := range built.Tables {
		qualTables[i] = r.dataset + "." + t
	}
	return &ToolExecutionResult{
		ToolName:       built.ToolName,
		TitleAR:        built.TitleAR,
		Tables:         qualTables,
		Params:         built.SanitizedArgs,
		Columns:        built.Columns,
		EntityKey:      built.EntityKey,
		NotesAR:        built.NotesAR,
		Rows:           cleanRows,
		BytesProcessed: jobMeta.BytesProcessed,
		CacheHit:       jobMeta.CacheHit,
		DurationMs:     jobMeta.DurationMs,
		Freshness:      freshness,
	}, nil
}

// competitorBranchLevel asks BigQuery whether the requested chain x period holds branch-level
// competitor rows only. A missing table or column means legacy data (the column appears with the
// first branch-level ingest).
func (r *BigQueryToolRunner) competitorBranchLevel(ctx context.Context, tenantID string, args map[string]interface{}) (bool, error) {
	soRef, err := QualifiedTableRef(r.projectID, r.dataset, bqsink.TableSellOut)
	if err != nil {
		return false, err
	}
	startDate, err := cleanDateArg(argString(args, "start_date"))
	if err != nil {
		return false, err
	}
	endDate, err := cleanDateArg(argString(args, "end_date"))
	if err != nil {
		return false, err
	}
	params := []bigquery.QueryParameter{
		{Name: "tenant_id", Value: bqsink.NormalizeTenant(tenantID)},
		{Name: "chain", Value: cleanChainArg(argString(args, "chain"))},
		{Name: "start_date", Value: startDate},
		{Name: "end_date", Value: endDate},
		{Name: "limit", Value: 1},
	}
	sql := competitorScopeProbeSQL(soRef)
	if err := ValidateReadOnlyParameterizedSQL(sql, r.projectID, r.dataset, params); err != nil {
		return false, err
	}
	qctx, cancel := context.WithTimeout(ctx, r.queryTimeout)
	defer cancel()
	rows, _, err := r.client.Query(qctx, sql, params, r.maxBytesPerQuery)
	if err != nil {
		if isMissingBQTableErr(err) || strings.Contains(strings.ToLower(err.Error()), "unrecognized name") {
			return false, nil
		}
		return false, fmt.Errorf("%w: competitor scope probe: %w", ErrBigQueryExecution, err)
	}
	return branchLevelFromProbe(rows), nil
}

func emptyToolResult(built BuiltQuery, dataset string, now time.Time) *ToolExecutionResult {
	qualTables := make([]string, len(built.Tables))
	for i, t := range built.Tables {
		qualTables[i] = dataset + "." + t
	}
	return &ToolExecutionResult{
		ToolName:  built.ToolName,
		TitleAR:   built.TitleAR,
		Tables:    qualTables,
		Params:    built.SanitizedArgs,
		Columns:   built.Columns,
		EntityKey: built.EntityKey,
		NotesAR:   built.NotesAR,
		Rows:      []map[string]interface{}{},
		Freshness: DataFreshness{QueriedAt: now.UTC().Format(time.RFC3339)},
	}
}

func isMissingBQTableErr(err error) bool {
	if err == nil {
		return false
	}
	msg := strings.ToLower(err.Error())
	return strings.Contains(msg, "notfound") || strings.Contains(msg, "not found: table")
}

func toFloat64(v interface{}) float64 {
	switch n := v.(type) {
	case float64:
		if math.IsNaN(n) || math.IsInf(n, 0) {
			return 0
		}
		return n
	case float32:
		return float64(n)
	case int:
		return float64(n)
	case int64:
		return float64(n)
	case string:
		f, err := strconv.ParseFloat(strings.TrimSpace(n), 64)
		if err == nil && !math.IsNaN(f) && !math.IsInf(f, 0) {
			return f
		}
	}
	return 0
}

func withoutCompetitorBranchLevel(args map[string]interface{}) map[string]interface{} {
	out := make(map[string]interface{}, len(args))
	for k, v := range args {
		if k != competitorBranchLevelArg {
			out[k] = v
		}
	}
	return out
}

// ExtendedDataReader optionally enriches local mock mode when bqRepo implements full read methods.
type ExtendedDataReader interface {
	DataReader
	GetSellOutRecords(ctx context.Context, tenantID string, filter bqsvc.RecordFilter) ([]domain.SellOutFact, int, error)
	GetPricingCompliance(ctx context.Context, tenantID string, filter bqsvc.PricingComplianceFilter) ([]domain.PricingComplianceItem, error)
	GetCPFRDashboard(ctx context.Context, tenantID string, filter bqsvc.CPFRFilter) (*domain.CPFRDashboardPayload, error)
	GetProductMasterItems(tenantID string) []domain.ProductMasterItem
}

// MemoryToolRunner adapts DataReader / ExtendedDataReader for local dev when BigQuery sink is disabled.
type MemoryToolRunner struct {
	data    DataReader
	dataset string
}

// NewMemoryToolRunner builds a local read-only fallback runner over DataReader.
func NewMemoryToolRunner(data DataReader, dataset string) *MemoryToolRunner {
	if strings.TrimSpace(dataset) == "" {
		dataset = "tashil_analytics"
	}
	return &MemoryToolRunner{data: data, dataset: dataset}
}

func (m *MemoryToolRunner) ExecuteTool(ctx context.Context, tenantID, toolName string, args map[string]interface{}) (*ToolExecutionResult, error) {
	spec, ok := findToolSpec(toolName)
	if !ok {
		return nil, fmt.Errorf("disallowed tool %q", toolName)
	}
	// The local memory runner only has chain-level competitor aggregates, so it never answers a
	// competitor question for one branch: the capability argument is never set here.
	args = withoutCompetitorBranchLevel(args)
	built, err := spec.Build("local-project", m.dataset, tenantID, args)
	if err != nil {
		return nil, err
	}
	res := emptyToolResult(built, m.dataset, time.Now())
	if m == nil || m.data == nil {
		return res, nil
	}

	chain := cleanChainArg(argString(args, "chain"))
	limit := ClampLimit(argInt(args, "limit", DefaultToolLimit), DefaultToolLimit, spec.MaxRows)

	switch toolName {
	case ToolDataCoverage:
		kpis, _ := m.data.GetExecutiveKPIs(ctx, tenantID, "ALL")
		siRecs, siTotal, _ := m.data.GetSellInRecords(ctx, tenantID, bqsvc.SellInRecordFilter{RetailerChain: chain})
		_ = siRecs
		soCount := 0
		if kpis != nil {
			soCount = kpis.TotalSKUsCount
		}
		if ext, ok := m.data.(ExtendedDataReader); ok {
			_, total, _ := ext.GetSellOutRecords(ctx, tenantID, bqsvc.RecordFilter{RetailerChain: chain, Limit: 1})
			soCount = total
		}
		res.Rows = []map[string]interface{}{
			{"dataset_source": "sell_out_facts", "row_count": float64(soCount), "chains_count": 0.0, "min_period": "", "max_period": "", "last_ingested_at": ""},
			{"dataset_source": "sell_in_records", "row_count": float64(siTotal), "chains_count": 0.0, "min_period": "", "max_period": "", "last_ingested_at": ""},
		}
	case ToolSellOutOverviewMonthly:
		kpis, err := m.data.GetExecutiveKPIs(ctx, tenantID, "ALL")
		if err != nil || kpis == nil {
			return res, err
		}
		var prev float64
		for i, pt := range kpis.DailyTrends {
			if i >= limit {
				break
			}
			mk := pt.MonthKey
			if mk == "" && len(pt.Date) >= 7 {
				mk = pt.Date[:7]
			}
			mom := 0.0
			if prev > 0 {
				mom = math.Round(((pt.Revenue-prev)/prev)*1000) / 10
			}
			prev = pt.Revenue
			res.Rows = append(res.Rows, map[string]interface{}{
				"month_key":             SanitizeDataString(mk),
				"net_revenue":           math.Round(pt.Revenue*100) / 100,
				"units_sold":            float64(pt.Units),
				"cartons_sold":          0.0,
				"active_stores":         float64(pt.StoreCount),
				"active_skus":           0.0,
				"retailer_gross_profit": nil,
				"mom_revenue_pct":       mom,
			})
			if res.Freshness.MinPeriod == "" {
				res.Freshness.MinPeriod = mk
			}
			res.Freshness.MaxPeriod = mk
		}
	case ToolSellOutByChainBranch:
		shares, err := m.data.GetChainShares(ctx, tenantID, "ALL")
		if err != nil {
			return res, err
		}
		for i, s := range shares {
			if i >= limit {
				break
			}
			if chain != "" && !strings.EqualFold(s.RetailerChain, chain) {
				continue
			}
			name := s.DisplayName
			if name == "" {
				name = s.RetailerChain
			}
			res.Rows = append(res.Rows, map[string]interface{}{
				"retailer_chain":    SanitizeDataString(s.RetailerChain),
				"branch_name":       SanitizeDataString(name),
				"net_revenue":       math.Round(s.TotalRevenue*100) / 100,
				"units_sold":        float64(s.TotalUnits),
				"cartons_sold":      0.0,
				"active_skus":       0.0,
				"revenue_share_pct": math.Round(s.MarketShare*10) / 10,
			})
		}
	case ToolSellOutTopSKUs:
		kpis, err := m.data.GetExecutiveKPIs(ctx, tenantID, "ALL")
		if err != nil || kpis == nil {
			return res, err
		}
		skus := append([]domain.ParetoSKUItem(nil), kpis.ParetoSKUs...)
		if strings.EqualFold(argString(args, "sort_order"), "asc") {
			sort.Slice(skus, func(i, j int) bool { return skus[i].TotalRevenue < skus[j].TotalRevenue })
		}
		for _, sku := range skus {
			if len(res.Rows) >= limit {
				break
			}
			res.Rows = append(res.Rows, map[string]interface{}{
				"item_code":         SanitizeDataString(sku.ItemCode),
				"barcode":           SanitizeDataString(sku.Barcode),
				"sku_name":          SanitizeDataString(sku.SKUName),
				"category":          SanitizeDataString(sku.Category),
				"net_revenue":       math.Round(sku.TotalRevenue*100) / 100,
				"units_sold":        float64(sku.TotalUnits),
				"avg_unit_price":    math.Round(sku.UnitPrice*100) / 100,
				"active_stores":     0.0,
				"revenue_share_pct": math.Round(sku.RevenueSharePct*10) / 10,
			})
		}
	case ToolCategoryCompetitor:
		kpis, err := m.data.GetExecutiveKPIs(ctx, tenantID, "ALL")
		if err != nil || kpis == nil {
			return res, err
		}
		for i, c := range kpis.CategoryContributions {
			if i >= limit {
				break
			}
			topComp := "لا يوجد"
			if len(c.TopCompetitors) > 0 {
				topComp = c.TopCompetitors[0].Name
			}
			res.Rows = append(res.Rows, map[string]interface{}{
				"category":             SanitizeDataString(c.Category),
				"own_revenue":          math.Round(c.TotalRevenue*100) / 100,
				"market_revenue":       math.Round(c.MarketTotalRevenue*100) / 100,
				"own_share_pct":        math.Round(c.TenantCategorySharePct*10) / 10,
				"own_units":            float64(c.TotalUnits),
				"competitor_suppliers": float64(c.SupplierCount),
				"top_competitor":       SanitizeDataString(topComp),
			})
		}
	case ToolSellInSummary:
		recs, _, err := m.data.GetSellInRecords(ctx, tenantID, bqsvc.SellInRecordFilter{
			RetailerChain: chain,
			Year:          argInt(args, "year", 0),
			Month:         argInt(args, "month", 0),
		})
		if err != nil {
			return res, err
		}
		type bucket struct {
			val, cases, tons, exp float64
			units                 int
			skus                  map[string]bool
		}
		byMonth := map[string]*bucket{}
		for _, r := range recs {
			k := fmt.Sprintf("%04d-%02d", r.Year, r.MonthNum)
			b := byMonth[k]
			if b == nil {
				b = &bucket{skus: map[string]bool{}}
				byMonth[k] = b
			}
			b.val += domain.SignedSellInValue(r)
			b.cases += domain.SignedSellInCases(r)
			b.tons += domain.SignedSellInAmount(r, r.WeightTons)
			b.exp += domain.SignedSellInAmount(r, r.ExpectedValueEGP)
			b.units += domain.SignedSellInUnits(r)
			if r.ItemCode != "" {
				b.skus[r.ItemCode] = true
			} else if r.ItemName != "" {
				b.skus[r.ItemName] = true
			}
		}
		keys := make([]string, 0, len(byMonth))
		for k := range byMonth {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for i, k := range keys {
			if i >= limit {
				break
			}
			b := byMonth[k]
			res.Rows = append(res.Rows, map[string]interface{}{
				"dimension":          k,
				"net_value_egp":      math.Round(b.val*100) / 100,
				"net_qty_cases":      math.Round(b.cases*100) / 100,
				"total_units":        float64(b.units),
				"weight_tons":        math.Round(b.tons*100) / 100,
				"expected_value_egp": math.Round(b.exp*100) / 100,
				"active_skus":        float64(len(b.skus)),
			})
		}
	case ToolProductMasterCatalog:
		if ext, ok := m.data.(ExtendedDataReader); ok {
			items := ext.GetProductMasterItems(tenantID)
			for _, it := range items {
				if len(res.Rows) >= limit {
					break
				}
				res.Rows = append(res.Rows, map[string]interface{}{
					"item_code":               SanitizeDataString(it.ItemCode),
					"barcode":                 SanitizeDataString(it.Barcode),
					"official_name":           SanitizeDataString(it.OfficialName),
					"brand":                   SanitizeDataString(it.Brand),
					"category":                SanitizeDataString(it.Category),
					"units_per_carton":        float64(it.UnitsPerCarton),
					"unit_price_incl_vat":     math.Round(it.UnitPriceInclVAT*100) / 100,
					"carton_price_incl_vat":   math.Round(it.CartonPriceInclVAT*100) / 100,
					"net_carton_invoice_cost": math.Round(it.NetCartonInvoiceCost*100) / 100,
				})
			}
		}
	}
	return res, nil
}

// ErrBranchCompetitorUnavailable is returned when a tool is asked for competitor or market-share
// numbers of one branch for a period whose competitor rows are legacy (one chain-total row on the
// best-selling branch). The only honest answer is that branch-level competitor data does not exist
// for that period; branch-level periods are answered normally.
var ErrBranchCompetitorUnavailable = errors.New(domain.CompetitorBranchUnavailableAR)
