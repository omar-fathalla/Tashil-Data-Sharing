// Command sellinreenrich scopes, previews (dry-run by default), and optionally applies
// TDS-7 BigQuery re-enrichment on sell_in_records for in25.xlsx and in26.xlsx:
//   - extra_discount_pct on Aug-Oct 2026 rows using saved chain discount profiles
//   - 2025 return sign normalization (-ABS on return rows)
//   - source_kind = 'actual' on unlabelled actual rows (BUG-6)
//
// Usage (dry-run by default — prints SQL & BEFORE preview, makes NO writes):
//
//	PROJECT_ID=... BIGQUERY_DATASET=tashil_analytics go run ./cmd/sellinreenrich \
//	  --tenant=tenant-adeco --files=in25.xlsx,in26.xlsx --profiles=chain_discount_profiles.json
//
// Writing requires explicit --apply (creates backup table first, then runs scoped UPDATEs
// and prints AFTER counts/totals compared against sheet totals).
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"math"
	"os"
	"strings"
	"time"

	"cloud.google.com/go/bigquery"
	"google.golang.org/api/iterator"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

func main() {
	tenant := flag.String("tenant", "tenant-adeco", "tenant id to scope")
	filesCSV := flag.String("files", "in25.xlsx,in26.xlsx", "comma-separated source filenames to scope")
	profilesPath := flag.String("profiles", "", "optional path to chain_discount_profiles JSON")
	backupTable := flag.String("backup-table", "", "backup table name (default sell_in_records_backup_tds7_<YYYYMMDD>)")
	apply := flag.Bool("apply", false, "execute backup + UPDATEs in BigQuery (default false = dry-run)")
	sqlOnly := flag.Bool("sql-only", false, "print SQL plan only without connecting to BigQuery")
	flag.Parse()

	cfg := config.Load()
	project := strings.TrimSpace(cfg.ProjectID)
	dataset := strings.TrimSpace(cfg.BigQueryDataset)
	if project == "" {
		project = "PROJECT_ID"
	}
	if dataset == "" {
		dataset = "tashil_analytics"
	}
	tableRef := fmt.Sprintf("`%s.%s.%s`", project, dataset, bqsink.TableSellIn)
	bkName := strings.TrimSpace(*backupTable)
	if bkName == "" {
		bkName = "sell_in_records_backup_tds7_" + time.Now().UTC().Format("20060102")
	}
	backupRef := fmt.Sprintf("`%s.%s.%s`", project, dataset, bkName)

	extraDiscounts := map[string]float64{}
	if strings.TrimSpace(*profilesPath) != "" {
		loaded, err := LoadChainExtraDiscounts(*profilesPath)
		if err != nil {
			log.Fatalf("load profiles: %v", err)
		}
		extraDiscounts = loaded
	}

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
	if *sqlOnly || cfg.ProjectID == "" {
		if *apply {
			log.Fatal("PROJECT_ID must be set when --apply is enabled")
		}
		fmt.Println("\n-- Dry-run (--sql-only or PROJECT_ID unset): no BigQuery queries executed.")
		return
	}

	ctx := context.Background()
	bq, err := bigquery.NewClient(ctx, cfg.ProjectID)
	if err != nil {
		log.Fatalf("bigquery client: %v", err)
	}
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

	fmt.Printf("\nCreating backup table %s...\n", backupRef)
	if err := runDML(ctx, bq, plan.BackupSQL); err != nil {
		log.Fatalf("backup failed (aborted before UPDATEs): %v", err)
	}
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
	verifySheetTotals(after)
}

func printSQLPlan(plan ReenrichPlan) {
	fmt.Printf("-- TDS-7 Scoped Sell-In Re-enrich Plan (apply=%v, tenant=%s, files=%v)\n",
		plan.Config.Apply, plan.Config.TenantID, plan.Config.SourceFiles)
	fmt.Printf("-- 1) PREVIEW:\n%s;\n\n", plan.PreviewSQL.SQL)
	fmt.Printf("-- 2) BACKUP:\n%s;\n\n", plan.BackupSQL.SQL)
	for i, u := range plan.Updates {
		fmt.Printf("-- 3.%d) %s:\n%s;\n\n", i+1, u.Name, u.SQL)
	}
	fmt.Println("-- 4) ROLLBACK PLAN:")
	for _, r := range plan.RollbackSQL {
		fmt.Printf("-- [%s]\n%s;\n", r.Name, r.SQL)
	}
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

func verifySheetTotals(rows []GroupSummary) {
	for _, g := range rows {
		key := fmt.Sprintf("%d|%s", g.Year, g.Chain)
		if want, ok := ReferenceSheetTotals[key]; ok {
			diff := math.Abs(g.SignedNetValueEGP - want)
			status := "MATCH"
			if diff > 0.05 {
				status = fmt.Sprintf("MISMATCH (diff=%.2f)", diff)
				fmt.Fprintf(os.Stderr, "WARNING: %s signed_net=%.2f expected=%.2f\n", key, g.SignedNetValueEGP, want)
			}
			fmt.Printf("VERIFY %s: got=%.2f sheet=%.2f [%s]\n", key, g.SignedNetValueEGP, want, status)
		}
	}
}
