package bqsink

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"cloud.google.com/go/bigquery"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func branchFact(store, supplier, barcode string) domain.SellOutFact {
	return domain.SellOutFact{
		RecordID: "fact_t_fathalla_" + store + "_" + supplier + "_" + barcode + "_2026-01-31", TenantID: "tenant-adeco",
		RetailerChain: "fathalla", StoreID: store, StoreName: store, Barcode: barcode, SKUName: "صنف مثال",
		Supplier: supplier, CompetitorScope: domain.CompetitorScopeBranch, QuantitySold: 3, NetRevenue: 30, UnitPrice: 10,
		TransactionDate: "2026-01-31",
	}
}

func TestSellOutSchemaHasNullableCompetitorScope(t *testing.T) {
	var col *bigquery.FieldSchema
	for _, f := range SchemaFor(domain.SellOutFact{}) {
		if f.Name == "competitor_scope" {
			col = f
		}
	}
	if col == nil || col.Type != bigquery.StringFieldType || col.Required {
		t.Fatalf("competitor_scope column = %+v", col)
	}
	// ensureTable adds exactly the missing nullable columns to a table created before TDS-10.
	old := bigquery.Schema{}
	for _, f := range SchemaFor(domain.SellOutFact{}) {
		if f.Name != "competitor_scope" {
			old = append(old, f)
		}
	}
	missing := MissingColumns(old, SellOutSpec().Schema)
	if len(missing) != 1 || missing[0].Name != "competitor_scope" || missing[0].Required {
		t.Fatalf("missing columns of an old table = %+v", missing)
	}
}

func TestCompetitorScopeRoundTripsAndOldRowsDecodeAsLegacy(t *testing.T) {
	now := time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)
	in := branchFact("fat_smouha", "مثال مورد", "6223000000101")
	in.IngestedAt = now
	plan := PlanSellOut(Meta{TenantID: "adeco", BatchID: "b1", ArchiveID: "a1", SourceFile: "مثال.xlsx"}, []domain.SellOutFact{in}, ModeReplacePeriods, now)
	row := map[string]bigquery.Value{}
	for k, v := range plan.Rows[0] {
		row[k] = v
	}
	if row["competitor_scope"] != domain.CompetitorScopeBranch {
		t.Fatalf("stored row competitor_scope = %v", row["competitor_scope"])
	}
	out, err := DecodeSellOutRow(row)
	if err != nil {
		t.Fatal(err)
	}
	if out.CompetitorScope != domain.CompetitorScopeBranch {
		t.Fatalf("decoded scope = %q", out.CompetitorScope)
	}

	delete(row, "competitor_scope")
	legacy, err := DecodeSellOutRow(row)
	if err != nil || legacy.CompetitorScope != "" {
		t.Fatalf("a row without the column must decode as legacy: %q %v", legacy.CompetitorScope, err)
	}
	row["competitor_scope"] = nil
	legacy, err = DecodeSellOutRow(row)
	if err != nil || legacy.CompetitorScope != "" {
		t.Fatalf("a NULL scope must decode as legacy: %q %v", legacy.CompetitorScope, err)
	}
}

func TestStreamSellOutCarriesScopeDistinctStoresAndUniqueRowIDs(t *testing.T) {
	now := time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)
	facts := []domain.SellOutFact{
		branchFact("fat_smouha", "مثال مورد أ", "6223000000101"),
		branchFact("fat_stanley", "مثال مورد أ", "6223000000101"),
		branchFact("fat_gardenia", "مثال مورد أ", "6223000000101"),
		branchFact("fat_smouha", "مثال مورد ب", "6223000000102"),
	}
	plan := StreamSellOut(Meta{TenantID: "adeco", BatchID: "b1", ArchiveID: "a1", SourceFile: "مثال.xlsx"}, facts, ModeReplacePeriods, now)
	ids, stores := map[string]bool{}, map[string]bool{}
	for i := 0; i < plan.Len(); i++ {
		row := plan.Row(i)
		if row["competitor_scope"] != "branch" {
			t.Errorf("row %d competitor_scope = %v", i, row["competitor_scope"])
		}
		ids[row["record_id"].(string)] = true
		if row["supplier"] == "مثال مورد أ" {
			stores[row["store_id"].(string)] = true
		}
		if row[ColWriteMode] != string(ModeReplacePeriods) {
			t.Errorf("row %d write mode = %v", i, row[ColWriteMode])
		}
	}
	if len(ids) != len(facts) {
		t.Errorf("record ids are not unique: %d of %d", len(ids), len(facts))
	}
	if len(stores) != 3 {
		t.Errorf("one competitor SKU must span three distinct store ids, got %v", stores)
	}
}

func TestCompetitorReplayPlanIsScopedToOneArchivesCompetitorRows(t *testing.T) {
	now := time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)
	meta := Meta{TenantID: "adeco", BatchID: "batch_orig", ArchiveID: "arch_orig", SourceFile: "مثال.xlsx"}
	facts := []domain.SellOutFact{branchFact("fat_smouha", "مثال مورد", "6223000000101")}

	plan, err := StreamSellOutCompetitorReplace(meta, facts, now)
	if err != nil {
		t.Fatal(err)
	}
	where := plan.EffectiveDeleteWhere()
	for _, want := range []string{"tenant_id = @tenant_id", "archive_id = @archive_id", "IFNULL(archive_id, '') != ''", "NOT IFNULL(is_own_brand, FALSE)", "TRIM(IFNULL(supplier, '')) != ''"} {
		if !strings.Contains(where, want) {
			t.Errorf("delete predicate missing %q: %s", want, where)
		}
	}
	for _, forbidden := range []string{"batch_id =", "source_file"} {
		if strings.Contains(where, forbidden) {
			t.Errorf("a competitor replay must not match by %q: %s", forbidden, where)
		}
	}
	row := plan.Row(0)
	if row[ColBatchID] != "batch_orig" || row[ColArchiveID] != "arch_orig" || row[ColSourceFile] != "مثال.xlsx" ||
		row[ColWriteMode] != string(ModeReplacePeriods) || !strings.HasPrefix(fmt.Sprint(row[ColIngestedAt]), "2026-12-01T09:00:00") {
		t.Errorf("replayed row must keep the archive identity and ingested_at: %+v", row)
	}
	sql := BuildReplaceSQL("`p.d.t`", "`p.d.s`", plan.Table.Schema, where)
	if !strings.HasPrefix(sql, "BEGIN TRANSACTION;") || !strings.HasSuffix(sql, "COMMIT TRANSACTION;") ||
		strings.Count(sql, "DELETE FROM") != 1 {
		t.Errorf("replace must be one atomic DELETE+INSERT: %s", sql)
	}

	// Normal uploads keep the unchanged archive key and no extra predicate.
	normal := StreamSellOut(meta, facts, ModeReplacePeriods, now)
	if normal.ExtraDeleteWhere != "" || normal.EffectiveDeleteWhere() != archiveDeleteWhere {
		t.Errorf("normal upload delete predicate changed: %s", normal.EffectiveDeleteWhere())
	}

	own := facts[0]
	own.IsOwnBrand = true
	if _, err := StreamSellOutCompetitorReplace(meta, []domain.SellOutFact{own}, now); err == nil {
		t.Error("an own-brand row must be refused")
	}
	if _, err := StreamSellOutCompetitorReplace(Meta{TenantID: "adeco", BatchID: "b"}, facts, now); err == nil {
		t.Error("a missing archive id must be refused")
	}
	if _, err := StreamSellOutCompetitorReplace(Meta{TenantID: "adeco", ArchiveID: "a"}, facts, now); err == nil {
		t.Error("a missing batch id must be refused")
	}
}

func TestCompetitorArchiveInfoSQLIsReadOnly(t *testing.T) {
	sql := CompetitorArchiveInfoSQL("`p.d.sell_out_facts`")
	upper := strings.ToUpper(sql)
	for _, bad := range []string{"DELETE ", "INSERT ", "UPDATE ", "MERGE ", "DROP "} {
		if strings.Contains(upper, bad) {
			t.Fatalf("the BEFORE query must be read-only: %s", sql)
		}
	}
	if !strings.Contains(sql, "archive_id = @archive_id") || !strings.Contains(sql, "tenant_id = @tenant_id") {
		t.Fatalf("the BEFORE query must be scoped to one tenant and archive: %s", sql)
	}
}

func TestRecordsFilterSQLBranchFilterNeverShowsLegacyCompetitorRows(t *testing.T) {
	for _, supplier := range []string{"all_market", "الكل", "مثال مورد"} {
		where, _ := RecordsFilterSQL(RecordsQuery{TenantID: "t", Store: "fat_smouha", Supplier: supplier})
		if !strings.Contains(where, "IFNULL(competitor_scope, '') = 'branch'") {
			t.Errorf("supplier %q + branch must require competitor_scope = 'branch': %s", supplier, where)
		}
	}
	where, _ := RecordsFilterSQL(RecordsQuery{TenantID: "t", Store: "fat_smouha", Supplier: "own"})
	if strings.Contains(where, "competitor_scope") {
		t.Errorf("own-only needs no scope predicate: %s", where)
	}
	where, _ = RecordsFilterSQL(RecordsQuery{TenantID: "t", Supplier: "all_market"})
	if strings.Contains(where, "competitor_scope") {
		t.Errorf("a chain-level query must not reference the new column (it may not exist yet): %s", where)
	}
}

// SUM over an INT64 column is INT64 and does not scan into the float64 fields of the BEFORE rows
// (the production dry run exited on it). Every numeric aggregate of the outer select is cast.
func TestCompetitorArchiveInfoSQLCastsEveryAggregateToFloat64(t *testing.T) {
	sql := CompetitorArchiveInfoSQL("`p.d.sell_out_facts`")
	for _, want := range []string{
		"CAST(IFNULL(SUM(units), 0) AS FLOAT64) units",
		"CAST(IFNULL(SUM(rev), 0) AS FLOAT64) rev",
		"CAST(IFNULL(SUM(unalloc_rev), 0) AS FLOAT64) unalloc_rev",
		"CAST(IFNULL(AVG(NULLIF(stores, 0)), 0) AS FLOAT64) avg_stores",
	} {
		if !strings.Contains(sql, want) {
			t.Errorf("BEFORE query lacks %q:\n%s", want, sql)
		}
	}
	outer := sql[strings.LastIndex(sql, "SELECT batch_id"):]
	if strings.Contains(outer, "IFNULL(SUM(units), 0) units") && !strings.Contains(outer, "AS FLOAT64) units") {
		t.Errorf("units must not be selected as a bare INT64 sum:\n%s", outer)
	}
	if strings.Contains(strings.ToUpper(sql), "DELETE") || strings.Contains(strings.ToUpper(sql), "INSERT") {
		t.Errorf("the BEFORE query must be read-only:\n%s", sql)
	}
}

func TestCompetitorArchiveBatchSQLReadsTheArchivesServingBatches(t *testing.T) {
	sql := CompetitorArchiveBatchSQL("`p.d.sell_out_facts`")
	for _, want := range []string{
		"SELECT DISTINCT IFNULL(batch_id, '')",
		"tenant_id = @tenant_id AND archive_id = @archive_id",
		"IFNULL(write_mode, 'replace_periods') = 'replace_periods'",
	} {
		if !strings.Contains(sql, want) {
			t.Errorf("batch query lacks %q:\n%s", want, sql)
		}
	}
	if strings.Contains(sql, CompetitorRowSQL) {
		t.Errorf("the batch id comes from ALL of the archive's rows, own-brand included:\n%s", sql)
	}
	if strings.Contains(strings.ToUpper(sql), "DELETE") || strings.Contains(strings.ToUpper(sql), "INSERT") {
		t.Errorf("the batch query must be read-only:\n%s", sql)
	}
}
