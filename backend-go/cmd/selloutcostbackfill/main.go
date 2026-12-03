// Command selloutcostbackfill prints the one-off BigQuery script that re-materialises the Sell-Out
// retailer cost columns (factory_unit_cost, total_factory_cost, retailer_gross_profit,
// retailer_margin_pct) on the excl.-VAT basis with price-list effective dating.
//
// It only prints SQL: a read-only preview (cost before/after by month) and the UPDATE script. It never
// connects to BigQuery. Run the preview first, then the UPDATE with `bq query --use_legacy_sql=false`
// after owner approval. Rows still in the streaming buffer cannot be updated; wait ~90 minutes after
// the last upload.
//
//	TASHIL_PRODUCT_MASTER_DIR=data/product_master PROJECT_ID=... BIGQUERY_DATASET=tashil_analytics \
//	  go run ./cmd/selloutcostbackfill -tenant=tenant-adeco [-effective-from=2026-08-01]
package main

import (
	"flag"
	"fmt"
	"log"
	"os"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

func main() {
	tenant := flag.String("tenant", "tenant-adeco", "tenant id")
	effectiveFrom := flag.String("effective-from", "", "price list effective date YYYY-MM-DD (default: from the product master file name / sheet label)")
	flag.Parse()

	cfg := config.Load()
	if cfg.ProjectID == "" || cfg.BigQueryDataset == "" {
		log.Fatal("PROJECT_ID and BIGQUERY_DATASET are required to name the table")
	}
	pm := bigquery.NewClient(cfg.ProjectID, cfg.BigQueryDataset, true)
	costs := pm.SellOutUnitCostsExclVAT(*tenant)
	if len(costs) == 0 {
		log.Fatalf("no priced items in the product master for %s (set TASHIL_PRODUCT_MASTER_DIR)", *tenant)
	}
	from := *effectiveFrom
	if from == "" {
		from = pm.ProductMasterEffectiveFrom(*tenant)
	}
	table := fmt.Sprintf("`%s.%s.%s`", cfg.ProjectID, cfg.BigQueryDataset, bqsink.TableSellOut)

	fmt.Fprintf(os.Stderr, "tenant=%s priced items=%d price list effective from=%q\n", *tenant, len(costs), from)
	fmt.Println("-- 1) READ-ONLY preview: own-brand cost before/after by month")
	fmt.Println(bqsink.SellOutCostBackfillPreviewSQL(table, *tenant, from, costs))
	fmt.Println()
	fmt.Println("-- 2) BACKFILL (NOT executed; owner approval required)")
	fmt.Println(bqsink.SellOutCostBackfillSQL(table, *tenant, from, costs))
}
