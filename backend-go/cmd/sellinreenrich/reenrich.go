package main

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"sort"
	"strings"

	"cloud.google.com/go/bigquery"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

// SourceKindActual is the source_kind stamp for actual Sell-In rows (BUG-6).
const SourceKindActual = "actual"

// ReferenceSheetTotals holds the expected signed Sell-In net revenue totals
// from the source workbooks (TDS-7 acceptance criteria).
var ReferenceSheetTotals = map[string]float64{
	"2025|fathalla": 132189493.02,
	"2026|fathalla": 133191402.85,
}

// ReenrichConfig configures the scoped Sell-In re-enrichment operation.
type ReenrichConfig struct {
	TenantID           string
	TableRef           string
	BackupTableRef     string
	SourceFiles        []string // lowercase basenames, e.g. ["in25.xlsx", "in26.xlsx"]
	ChainExtraDiscount map[string]float64
	Apply              bool
}

// ReenrichStatement pairs a parameterized BigQuery SQL statement with its label.
type ReenrichStatement struct {
	Name   string
	SQL    string
	Params []bigquery.QueryParameter
}

// ReenrichPlan contains the scoped read-only preview, backup, UPDATE statements,
// and rollback SQL for TDS-7.
type ReenrichPlan struct {
	Config      ReenrichConfig
	PreviewSQL  ReenrichStatement
	BackupSQL   ReenrichStatement
	Updates     []ReenrichStatement
	RollbackSQL []ReenrichStatement
}

// GroupSummary holds BEFORE/AFTER counts and totals per (source_file, chain, year).
type GroupSummary struct {
	SourceFile           string  `bigquery:"source_file" json:"source_file"`
	Chain                string  `bigquery:"chain" json:"chain"`
	Year                 int64   `bigquery:"year" json:"year"`
	RowCount             int64   `bigquery:"row_count" json:"row_count"`
	SignedNetValueEGP    float64 `bigquery:"signed_net_value_egp" json:"signed_net_value_egp"`
	RawNetValueEGP       float64 `bigquery:"raw_net_value_egp" json:"raw_net_value_egp"`
	PositiveReturnRows   int64   `bigquery:"positive_return_rows" json:"positive_return_rows"`
	MissingSourceKind    int64   `bigquery:"missing_source_kind" json:"missing_source_kind"`
	ZeroExtraDiscountAug int64   `bigquery:"zero_extra_discount_aug_oct_2026" json:"zero_extra_discount_aug_oct_2026"`
}

// ReenrichRow represents a stored sell_in_records row for in-memory dry-run/apply testing.
type ReenrichRow struct {
	TenantID                 string
	SourceFile               string
	SourceFilename           string
	RetailerChain            string
	ChainKey                 string
	Year                     int
	MonthNum                 int
	TransactionType          string
	NetQtyCases              float64
	NetValueEGP              float64
	OfficialUnitExclVATEGP   float64
	OfficialCartonExclVATEGP float64
	OfficialListValueExclEGP float64
	WeightTons               float64
	ExpectedValueEGP         float64
	InvoiceDiscountPct       float64
	ExtraDiscountPct         float64
	VATRate                  float64
	SourceKind               string
	BatchID                  string
	RecordID                 string
}

// ReenrichResult summarizes an in-memory simulation run.
type ReenrichResult struct {
	Applied            bool
	Before             []GroupSummary
	After              []GroupSummary
	UpdatedExtraRows   int
	UpdatedReturnRows  int
	UpdatedSourceKinds int
}

const sourceBasenameExpr = "LOWER(REGEXP_EXTRACT(COALESCE(NULLIF(TRIM(source_filename), ''), source_file, ''), r'([^/\\\\]*)$'))"

func normalizeFiles(files []string) []string {
	seen := make(map[string]bool, len(files))
	out := make([]string, 0, len(files))
	for _, f := range files {
		clean := strings.ToLower(strings.TrimSpace(f))
		if idx := strings.LastIndexAny(clean, `/\`); idx >= 0 {
			clean = clean[idx+1:]
		}
		if clean == "" || seen[clean] {
			continue
		}
		seen[clean] = true
		out = append(out, clean)
	}
	sort.Strings(out)
	return out
}

func baseScopeWhere() string {
	return "tenant_id = @tenant_id AND " + sourceBasenameExpr + " IN UNNEST(@files) AND NOT " + bqsink.SellInPlanRowSQL
}

func baseScopeParams(cfg ReenrichConfig) []bigquery.QueryParameter {
	return []bigquery.QueryParameter{
		{Name: "tenant_id", Value: bqsink.NormalizeTenant(cfg.TenantID)},
		{Name: "files", Value: normalizeFiles(cfg.SourceFiles)},
	}
}

// LoadChainExtraDiscounts reads a chain_discount_profiles JSON file ({"profiles":[...]} or [...])
// and returns saved extra_discount_pct values (> 0) keyed by lowercase chain code.
// Chains without a saved extra discount (such as beet-elgomla) are NOT added.
func LoadChainExtraDiscounts(path string) (map[string]float64, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var wrapper struct {
		Profiles []domain.ChainDiscountProfile `json:"profiles"`
	}
	var profiles []domain.ChainDiscountProfile
	if err := json.Unmarshal(raw, &wrapper); err == nil && wrapper.Profiles != nil {
		profiles = wrapper.Profiles
	} else {
		var list []domain.ChainDiscountProfile
		if err2 := json.Unmarshal(raw, &list); err2 != nil {
			if err != nil {
				return nil, fmt.Errorf("parse %s: %w", path, err)
			}
			return nil, fmt.Errorf("parse %s: %w", path, err2)
		}
		profiles = list
	}
	out := make(map[string]float64)
	for _, p := range profiles {
		ch := strings.ToLower(strings.TrimSpace(p.Chain))
		if ch == "" || p.AdditionalDiscountPct <= 0 {
			continue
		}
		out[ch] = p.AdditionalDiscountPct
	}
	return out, nil
}

// BuildReenrichPlan constructs the scoped preview, backup, UPDATE, and rollback SQL statements.
func BuildReenrichPlan(cfg ReenrichConfig) (ReenrichPlan, error) {
	cfg.TenantID = bqsink.NormalizeTenant(cfg.TenantID)
	cfg.SourceFiles = normalizeFiles(cfg.SourceFiles)
	if cfg.TenantID == "" {
		return ReenrichPlan{}, fmt.Errorf("tenant_id is required")
	}
	if len(cfg.SourceFiles) == 0 {
		return ReenrichPlan{}, fmt.Errorf("at least one source file is required")
	}
	if strings.TrimSpace(cfg.TableRef) == "" {
		return ReenrichPlan{}, fmt.Errorf("table reference is required")
	}
	if strings.TrimSpace(cfg.BackupTableRef) == "" {
		return ReenrichPlan{}, fmt.Errorf("backup table reference is required")
	}

	scopeWhere := baseScopeWhere()
	scopeParams := baseScopeParams(cfg)

	previewSQL := ReenrichStatement{
		Name: "preview_counts_and_totals",
		SQL: "SELECT " + sourceBasenameExpr + " AS source_file," +
			" LOWER(TRIM(IFNULL(NULLIF(chain_key, ''), retailer_chain))) AS chain," +
			" CAST(IFNULL(year, 0) AS INT64) AS year," +
			" COUNT(*) AS row_count," +
			" ROUND(SUM(" + bqsink.SignedSellInSQL("net_value_egp") + "), 2) AS signed_net_value_egp," +
			" ROUND(SUM(IFNULL(net_value_egp, 0)), 2) AS raw_net_value_egp," +
			" COUNTIF(year = 2025 AND " + bqsink.SellInIsReturnSQL + " AND (IFNULL(net_qty_cases, 0) > 0 OR IFNULL(net_value_egp, 0) > 0 OR IFNULL(official_list_value_excl_egp, 0) > 0 OR IFNULL(weight_tons, 0) > 0 OR IFNULL(expected_value_egp, 0) > 0)) AS positive_return_rows," +
			" COUNTIF(TRIM(IFNULL(source_kind, '')) = '') AS missing_source_kind," +
			" COUNTIF(year = 2026 AND month_num BETWEEN 8 AND 10 AND IFNULL(extra_discount_pct, 0) = 0) AS zero_extra_discount_aug_oct_2026" +
			" FROM " + cfg.TableRef +
			" WHERE " + scopeWhere +
			" GROUP BY 1, 2, 3 ORDER BY 1, 3, 2",
		Params: scopeParams,
	}

	backupSQL := ReenrichStatement{
		Name:   "backup_scoped_rows",
		SQL:    "CREATE TABLE " + cfg.BackupTableRef + " AS SELECT * FROM " + cfg.TableRef + " WHERE " + scopeWhere,
		Params: scopeParams,
	}

	var updates []ReenrichStatement

	// 1. extra_discount_pct for Aug-Oct 2026 per saved chain profile (never merges beet-elgomla into fathalla).
	chains := make([]string, 0, len(cfg.ChainExtraDiscount))
	for ch, pct := range cfg.ChainExtraDiscount {
		if pct > 0 {
			chains = append(chains, strings.ToLower(strings.TrimSpace(ch)))
		}
	}
	sort.Strings(chains)
	for _, ch := range chains {
		pct := cfg.ChainExtraDiscount[ch]
		p := append([]bigquery.QueryParameter{}, scopeParams...)
		p = append(p,
			bigquery.QueryParameter{Name: "chain", Value: ch},
			bigquery.QueryParameter{Name: "extra_pct", Value: pct},
		)
		updates = append(updates, ReenrichStatement{
			Name: "update_extra_discount_" + ch + "_aug_oct_2026",
			SQL: "UPDATE " + cfg.TableRef +
				" SET extra_discount_pct = @extra_pct" +
				" WHERE " + scopeWhere +
				" AND LOWER(TRIM(IFNULL(NULLIF(chain_key, ''), retailer_chain))) = @chain" +
				" AND year = 2026 AND month_num BETWEEN 8 AND 10" +
				" AND IFNULL(extra_discount_pct, 0) = 0",
			Params: p,
		})
	}

	// 2. Normalize 2025 positive return rows to signed negative values (matching SignedSellInSQL).
	updates = append(updates, ReenrichStatement{
		Name: "update_2025_return_signs",
		SQL: "UPDATE " + cfg.TableRef +
			" SET net_qty_cases = -ABS(IFNULL(net_qty_cases, 0))," +
			" net_value_egp = -ABS(IFNULL(net_value_egp, 0))," +
			" official_list_value_excl_egp = -ABS(IFNULL(official_list_value_excl_egp, 0))," +
			" weight_tons = -ABS(IFNULL(weight_tons, 0))," +
			" expected_value_egp = -ABS(IFNULL(expected_value_egp, 0))" +
			" WHERE " + scopeWhere +
			" AND year = 2025 AND " + bqsink.SellInIsReturnSQL +
			" AND (IFNULL(net_qty_cases, 0) > 0 OR IFNULL(net_value_egp, 0) > 0 OR IFNULL(official_list_value_excl_egp, 0) > 0 OR IFNULL(weight_tons, 0) > 0 OR IFNULL(expected_value_egp, 0) > 0)",
		Params: scopeParams,
	})

	// 3. Stamp empty source_kind on actual rows (BUG-6).
	updates = append(updates, ReenrichStatement{
		Name: "update_source_kind_actual",
		SQL: "UPDATE " + cfg.TableRef +
			" SET source_kind = '" + SourceKindActual + "'" +
			" WHERE " + scopeWhere +
			" AND TRIM(IFNULL(source_kind, '')) = ''",
		Params: scopeParams,
	})

	rollbackSQL := []ReenrichStatement{
		{
			Name: "rollback_transaction",
			SQL: "BEGIN TRANSACTION;\n" +
				"DELETE FROM " + cfg.TableRef + " WHERE " + scopeWhere + ";\n" +
				"-- Note: backup must be restored before any table schema changes.\n" +
				"INSERT INTO " + cfg.TableRef + " SELECT * FROM " + cfg.BackupTableRef + ";\n" +
				"COMMIT TRANSACTION;",
			Params: scopeParams,
		},
	}

	return ReenrichPlan{
		Config:      cfg,
		PreviewSQL:  previewSQL,
		BackupSQL:   backupSQL,
		Updates:     updates,
		RollbackSQL: rollbackSQL,
	}, nil
}

func basenameLower(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	if idx := strings.LastIndexAny(s, `/\`); idx >= 0 {
		s = s[idx+1:]
	}
	return s
}

func rowSourceBasename(r ReenrichRow) string {
	if b := basenameLower(r.SourceFilename); b != "" {
		return b
	}
	return basenameLower(r.SourceFile)
}

func rowChain(r ReenrichRow) string {
	if c := strings.ToLower(strings.TrimSpace(r.ChainKey)); c != "" {
		return c
	}
	return strings.ToLower(strings.TrimSpace(r.RetailerChain))
}

func isPlanRow(r ReenrichRow) bool {
	if strings.TrimSpace(r.SourceKind) == domain.SellInSourceKindPlan {
		return true
	}
	return domain.IsSellInPlanName(rowSourceBasename(r))
}

func isReturnRow(r ReenrichRow) bool {
	return domain.IsSellInReturn(domain.SellInRecord{
		NetQtyCases:     r.NetQtyCases,
		NetValueEGP:     r.NetValueEGP,
		TransactionType: r.TransactionType,
	})
}

func summarizeScopedRows(rows []ReenrichRow, cfg ReenrichConfig) []GroupSummary {
	tenant := bqsink.NormalizeTenant(cfg.TenantID)
	fileSet := make(map[string]bool, len(cfg.SourceFiles))
	for _, f := range normalizeFiles(cfg.SourceFiles) {
		fileSet[f] = true
	}

	type gk struct {
		file  string
		chain string
		year  int
	}
	agg := make(map[gk]*GroupSummary)
	for _, r := range rows {
		if bqsink.NormalizeTenant(r.TenantID) != tenant || isPlanRow(r) {
			continue
		}
		sf := rowSourceBasename(r)
		if !fileSet[sf] {
			continue
		}
		k := gk{file: sf, chain: rowChain(r), year: r.Year}
		g, ok := agg[k]
		if !ok {
			g = &GroupSummary{SourceFile: sf, Chain: k.chain, Year: int64(r.Year)}
			agg[k] = g
		}
		g.RowCount++
		g.RawNetValueEGP += r.NetValueEGP
		if isReturnRow(r) {
			g.SignedNetValueEGP -= math.Abs(r.NetValueEGP)
			if r.Year == 2025 && (r.NetQtyCases > 0 || r.NetValueEGP > 0 || r.OfficialListValueExclEGP > 0 || r.WeightTons > 0 || r.ExpectedValueEGP > 0) {
				g.PositiveReturnRows++
			}
		} else {
			g.SignedNetValueEGP += r.NetValueEGP
		}
		if strings.TrimSpace(r.SourceKind) == "" {
			g.MissingSourceKind++
		}
		if r.Year == 2026 && r.MonthNum >= 8 && r.MonthNum <= 10 && r.ExtraDiscountPct == 0 {
			g.ZeroExtraDiscountAug++
		}
	}

	keys := make([]gk, 0, len(agg))
	for k := range agg {
		keys = append(keys, k)
	}
	sort.Slice(keys, func(i, j int) bool {
		if keys[i].file != keys[j].file {
			return keys[i].file < keys[j].file
		}
		if keys[i].year != keys[j].year {
			return keys[i].year < keys[j].year
		}
		return keys[i].chain < keys[j].chain
	})
	out := make([]GroupSummary, 0, len(keys))
	for _, k := range keys {
		g := agg[k]
		g.SignedNetValueEGP = math.Round(g.SignedNetValueEGP*100) / 100
		g.RawNetValueEGP = math.Round(g.RawNetValueEGP*100) / 100
		out = append(out, *g)
	}
	return out
}

// ApplyReenrichInMemory executes the exact scoped UPDATE semantics on rows in memory.
// When cfg.Apply is false (dry-run), rows is never mutated.
func ApplyReenrichInMemory(rows []ReenrichRow, cfg ReenrichConfig) ReenrichResult {
	before := summarizeScopedRows(rows, cfg)
	if !cfg.Apply {
		return ReenrichResult{Applied: false, Before: before, After: before}
	}

	tenant := bqsink.NormalizeTenant(cfg.TenantID)
	fileSet := make(map[string]bool, len(cfg.SourceFiles))
	for _, f := range normalizeFiles(cfg.SourceFiles) {
		fileSet[f] = true
	}

	var res ReenrichResult
	res.Applied = true
	res.Before = before

	for i := range rows {
		r := &rows[i]
		if bqsink.NormalizeTenant(r.TenantID) != tenant || isPlanRow(*r) {
			continue
		}
		if !fileSet[rowSourceBasename(*r)] {
			continue
		}
		ch := rowChain(*r)
		if pct := cfg.ChainExtraDiscount[ch]; pct > 0 && r.Year == 2026 && r.MonthNum >= 8 && r.MonthNum <= 10 && r.ExtraDiscountPct == 0 {
			r.ExtraDiscountPct = pct
			res.UpdatedExtraRows++
		}
		if r.Year == 2025 && isReturnRow(*r) && (r.NetQtyCases > 0 || r.NetValueEGP > 0 || r.OfficialListValueExclEGP > 0 || r.WeightTons > 0 || r.ExpectedValueEGP > 0) {
			r.NetQtyCases = -math.Abs(r.NetQtyCases)
			r.NetValueEGP = -math.Abs(r.NetValueEGP)
			r.OfficialListValueExclEGP = -math.Abs(r.OfficialListValueExclEGP)
			r.WeightTons = -math.Abs(r.WeightTons)
			r.ExpectedValueEGP = -math.Abs(r.ExpectedValueEGP)
			res.UpdatedReturnRows++
		}
		if strings.TrimSpace(r.SourceKind) == "" {
			r.SourceKind = SourceKindActual
			res.UpdatedSourceKinds++
		}
	}
	res.After = summarizeScopedRows(rows, cfg)
	return res
}

// VerifyBeforeAfter enforces AFTER invariants and compares aggregated (year, chain)
// signed net totals against refTotals when provided. Returns a non-nil error on any mismatch.
func VerifyBeforeAfter(before, after []GroupSummary, refTotals map[string]float64) error {
	var beforeTotal, afterTotal int64
	type key struct {
		year  int64
		chain string
	}
	beforeSigned := make(map[key]float64)
	afterSigned := make(map[key]float64)

	for _, g := range before {
		beforeTotal += g.RowCount
		beforeSigned[key{g.Year, g.Chain}] += g.SignedNetValueEGP
	}
	for _, g := range after {
		afterTotal += g.RowCount
		afterSigned[key{g.Year, g.Chain}] += g.SignedNetValueEGP
		if g.PositiveReturnRows != 0 {
			return fmt.Errorf("after invariant failed (%s %s %d): positive_return_rows=%d (want 0)",
				g.SourceFile, g.Chain, g.Year, g.PositiveReturnRows)
		}
		if g.MissingSourceKind != 0 {
			return fmt.Errorf("after invariant failed (%s %s %d): missing_source_kind=%d (want 0)",
				g.SourceFile, g.Chain, g.Year, g.MissingSourceKind)
		}
	}
	if beforeTotal != afterTotal {
		return fmt.Errorf("row count changed: before=%d after=%d", beforeTotal, afterTotal)
	}
	for k, bVal := range beforeSigned {
		aVal := afterSigned[k]
		if math.Abs(aVal-bVal) > 0.05 {
			return fmt.Errorf("signed net changed for %d|%s: before=%.2f after=%.2f", k.year, k.chain, bVal, aVal)
		}
	}
	for refKey, want := range refTotals {
		var y int64
		var ch string
		if _, err := fmt.Sscanf(refKey, "%d|%s", &y, &ch); err != nil {
			continue
		}
		if got, ok := afterSigned[key{y, ch}]; ok {
			if diff := math.Abs(got - want); diff > 0.05 {
				return fmt.Errorf("sheet total mismatch for %s: got=%.2f sheet=%.2f diff=%.2f", refKey, got, want, diff)
			}
		}
	}
	return nil
}
