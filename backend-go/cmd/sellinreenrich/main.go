// Command sellinreenrich scopes, previews (dry-run by default), and optionally applies
// TDS-7 BigQuery re-enrichment on sell_in_records for in25.xlsx and in26.xlsx:
//   - extra_discount_pct on Aug-Oct 2026 rows using saved chain discount profiles
//   - 2025 return sign normalization (-ABS on return rows)
//   - source_kind = 'actual' on unlabelled actual rows (BUG-6)
//
// Usage (dry-run by default — prints SQL & BEFORE preview when PROJECT_ID env is set,
// or prints the SQL plan offline when PROJECT_ID is unset or --sql-only is passed):
//
//	PROJECT_ID=... BIGQUERY_DATASET=tashil_analytics go run ./cmd/sellinreenrich \
//	  --tenant=tenant-adeco --files=in25.xlsx,in26.xlsx --profiles=chain_discount_profiles.json
//
// Writing requires explicit --apply (creates backup table, verifies backup row count,
// runs scoped UPDATEs, and verifies AFTER invariants & sheet totals).
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"regexp"
	"strings"
	"time"

	"cloud.google.com/go/bigquery"
	"google.golang.org/api/iterator"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

var validIdentifier = regexp.MustCompile(`^[A-Za-z0-9_]+$`)

func main() {
	tenant := flag.String("tenant", "tenant-adeco", "tenant id to scope")
	filesCSV := flag.String("files", "in25.xlsx,in26.xlsx", "comma-separated source filenames to scope")
	profilesPath := flag.String("profiles", "", "path to chain_discount_profiles JSON (required with --apply unless --skip-extra-discount)")
	skipExtraDiscount := flag.Bool("skip-extra-discount", false, "explicitly allow --apply without --profiles")
	backupTable := flag.String("backup-table", "", "backup table name (default sell_in_records_backup_tds7_<YYYYMMDD>)")
	apply := flag.Bool("apply", false, "execute backup + UPDATEs in BigQuery (default false = dry-run)")
	sqlOnly := flag.Bool("sql-only", false, "print SQL plan only without connecting to BigQuery")
	flag.Parse()

	cfg := config.Load()
	envProject := strings.TrimSpace(os.Getenv("PROJECT_ID"))
	project := envProject
	if project == "" {
		project = "PROJECT_ID"
	}
	dataset := strings.TrimSpace(cfg.BigQueryDataset)
	if dataset == "" {
		dataset = "tashil_analytics"
	}
	location := strings.TrimSpace(os.Getenv("BIGQUERY_LOCATION"))
	if location == "" {
		location = strings.TrimSpace(cfg.ChatBQLocation)
	}
	if location == "" {
		location = "europe-west1"
	}

	bkName := strings.TrimSpace(*backupTable)
	if bkName == "" {
		bkName = "sell_in_records_backup_tds7_" + time.Now().UTC().Format("20060102")
	}
	if !validIdentifier.MatchString(bkName) {
		log.Fatalf("invalid --backup-table %q: must match ^[A-Za-z0-9_]+$", bkName)
	}

	if *apply && strings.TrimSpace(*profilesPath) == "" && !*skipExtraDiscount {
		log.Fatal("--profiles is required with --apply (or pass --skip-extra-discount explicitly)")
	}

	extraDiscounts := map[string]float64{}
	if strings.TrimSpace(*profilesPath) != "" {
		loaded, err := LoadChainExtraDiscounts(*profilesPath)
		if err != nil {
			log.Fatalf("load profiles: %v", err)
		}
		extraDiscounts = loaded
	}

	tableRef := fmt.Sprintf("`%s.%s.%s`", project, dataset, bqsink.TableSellIn)
	backupRef := fmt.Sprintf("`%s.%s.%s`", project, dataset, bkName)
	rcfg := ReenrichConfig{
		TenantID:           *tenant,
		TableRef:           tableRef,
		BackupTableRef:     backupRef,
		SourceFiles:        strings.Split(*filesCSV, ","),
		ChainExtraDiscount: extraDiscounts,
		Apply:              *apply,
	}
	plan, err := BuildReenrichPlan(rcfg)
	if err != nil {
		log.Fatalf("build plan: %v", err)
	}

	printSQLPlan(plan)
	if *sqlOnly || envProject == "" {
		if *apply {
			log.Fatal("PROJECT_ID env var must be set when --apply is enabled")
		}
		fmt.Println("\n-- Dry-run (--sql-only or PROJECT_ID env unset): no BigQuery queries executed.")
		return
	}

	ctx := context.Background()
	bq, err := bigquery.NewClient(ctx, envProject)
	if err != nil {
		log.Fatalf("bigquery client: %v", err)
	}
	bq.Location = location
	defer bq.Close()

	before, err := runPreview(ctx, bq, plan.PreviewSQL)
	if err != nil {
		log.Fatalf("preview BEFORE: %v", err)
	}
	printSummary("BEFORE", before)

	if !*apply {
		fmt.Println("\nDRY-RUN COMPLETE: no writes performed. Pass --apply to create backup and run UPDATEs.")
		return
	}

	var expectedBackupRows int64
	for _, g := range before {
		expectedBackupRows += g.RowCount
	}

	fmt.Printf("\nCreating backup table %s (location=%s)...\n", backupRef, location)
	if err := runDML(ctx, bq, plan.BackupSQL); err != nil {
		log.Fatalf("backup failed (aborted before UPDATEs): %v", err)
	}
	backupCount, err := countTableRows(ctx, bq, backupRef)
	if err != nil {
		log.Fatalf("backup count check failed (aborted before UPDATEs): %v", err)
	}
	if backupCount != expectedBackupRows {
		log.Fatalf("backup row count mismatch: backup=%d before=%d (aborted before UPDATEs)", backupCount, expectedBackupRows)
	}
	fmt.Printf("Backup verified: %d rows in %s.\n", backupCount, backupRef)

	for _, u := range plan.Updates {
		fmt.Printf("Applying %s...\n", u.Name)
		if err := runDML(ctx, bq, u); err != nil {
			log.Fatalf("update %s failed (restore from %s using rollback SQL): %v", u.Name, backupRef, err)
		}
	}

	after, err := runPreview(ctx, bq, plan.PreviewSQL)
	if err != nil {
		log.Fatalf("preview AFTER: %v", err)
	}
	printSummary("AFTER", after)
	if err := VerifyBeforeAfter(before, after, ReferenceSheetTotals); err != nil {
		log.Fatalf("AFTER verification failed (restore from %s using rollback SQL): %v", backupRef, err)
	}
	fmt.Println("AFTER verification passed: counts, signed net totals, and sheet totals match.")
}

func formatParamComments(params []bigquery.QueryParameter) string {
	if len(params) == 0 {
		return ""
	}
	var b strings.Builder
	b.WriteString("-- Parameters:")
	for _, p := range params {
		fmt.Fprintf(&b, " %s=%v", p.Name, p.Value)
	}
	b.WriteString("\n")
	return b.String()
}

func printSQLPlan(plan ReenrichPlan) {
	fmt.Printf("-- TDS-7 Scoped Sell-In Re-enrich Plan (apply=%v, tenant=%s, files=%v)\n",
		plan.Config.Apply, plan.Config.TenantID, plan.Config.SourceFiles)
	fmt.Printf("-- 1) PREVIEW:\n%s%s;\n\n", formatParamComments(plan.PreviewSQL.Params), plan.PreviewSQL.SQL)
	fmt.Printf("-- 2) BACKUP:\n%s%s;\n\n", formatParamComments(plan.BackupSQL.Params), plan.BackupSQL.SQL)
	for i, u := range plan.Updates {
		fmt.Printf("-- 3.%d) %s:\n%s%s;\n\n", i+1, u.Name, formatParamComments(u.Params), u.SQL)
	}
	fmt.Println("-- 4) ROLLBACK PLAN:")
	for _, r := range plan.RollbackSQL {
		fmt.Printf("-- [%s]\n%s%s\n", r.Name, formatParamComments(r.Params), r.SQL)
	}
}

func countTableRows(ctx context.Context, bq *bigquery.Client, tableRef string) (int64, error) {
	it, err := bq.Query("SELECT COUNT(*) AS n FROM " + tableRef).Read(ctx)
	if err != nil {
		return 0, err
	}
	var row struct {
		N int64 `bigquery:"n"`
	}
	if err := it.Next(&row); err != nil {
		return 0, err
	}
	return row.N, nil
}

func runPreview(ctx context.Context, bq *bigquery.Client, stmt ReenrichStatement) ([]GroupSummary, error) {
	q := bq.Query(stmt.SQL)
	q.Parameters = stmt.Params
	it, err := q.Read(ctx)
	if err != nil {
		return nil, err
	}
	var out []GroupSummary
	for {
		var g GroupSummary
		err := it.Next(&g)
		if err == iterator.Done {
			break
		}
		if err != nil {
			return nil, err
		}
		out = append(out, g)
	}
	return out, nil
}

func runDML(ctx context.Context, bq *bigquery.Client, stmt ReenrichStatement) error {
	q := bq.Query(stmt.SQL)
	q.Parameters = stmt.Params
	job, err := q.Run(ctx)
	if err != nil {
		return err
	}
	st, err := job.Wait(ctx)
	if err != nil {
		return err
	}
	return st.Err()
}

func printSummary(label string, rows []GroupSummary) {
	fmt.Printf("\n=== %s ===\n", label)
	for _, g := range rows {
		fmt.Printf("file=%-10s chain=%-14s year=%d rows=%6d signed_net=%13.2f raw_net=%13.2f pos_returns=%5d missing_kind=%6d zero_extra_aug_oct=%5d\n",
			g.SourceFile, g.Chain, g.Year, g.RowCount, g.SignedNetValueEGP, g.RawNetValueEGP, g.PositiveReturnRows, g.MissingSourceKind, g.ZeroExtraDiscountAug)
	}
}
