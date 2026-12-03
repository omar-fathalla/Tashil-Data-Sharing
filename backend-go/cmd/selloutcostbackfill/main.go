// Command selloutcostbackfill prints the one-off BigQuery script that re-materialises the Sell-Out
// retailer cost columns (factory_unit_cost, total_factory_cost, retailer_gross_profit,
// retailer_margin_pct) on the excl.-VAT basis with price-list effective dating.
//
// It only reads the product master JSON and prints SQL: a read-only preview (cost before/after by
// month) and the UPDATE script. It never connects to BigQuery and writes no files. Run the preview
// first, then the UPDATE with `bq query --use_legacy_sql=false` after owner approval. Rows still in
// the streaming buffer cannot be updated; wait ~90 minutes after the last upload.
//
//	PROJECT_ID=... BIGQUERY_DATASET=tashil_analytics go run ./cmd/selloutcostbackfill \
//	  -tenant=tenant-adeco [-pm=data/product_master/tenant-adeco.json] [-effective-from=2026-08-01]
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

func main() {
	tenant := flag.String("tenant", "tenant-adeco", "tenant id")
	pmPath := flag.String("pm", "", "product master JSON (default data/product_master/<tenant>.json)")
	effectiveFrom := flag.String("effective-from", "", "price list effective date YYYY-MM-DD (default: from the product master file name / sheet label)")
	flag.Parse()

	cfg := config.Load()
	if cfg.ProjectID == "" || cfg.BigQueryDataset == "" {
		log.Fatal("PROJECT_ID and BIGQUERY_DATASET are required to name the table")
	}
	path := *pmPath
	if path == "" {
		path = filepath.Join("data", "product_master", *tenant+".json")
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		log.Fatal(err)
	}
	var pm domain.ProductMasterSummaryResponse
	if err := json.Unmarshal(raw, &pm); err != nil {
		log.Fatalf("%s: %v", path, err)
	}
	costs := map[string]float64{}
	for _, it := range pm.Items {
		if code, v := domain.NormalizeItemCode(it.ItemCode), it.NetUnitCostExclVAT(); code != "" && v > 0 {
			costs[code] = v
		}
	}
	if len(costs) == 0 {
		log.Fatalf("no priced items in %s", path)
	}
	from := *effectiveFrom
	if from == "" {
		from = pm.EffectiveFrom
	}
	if from == "" {
		from = domain.PriceListEffectiveFrom(pm.SourceFilename, pm.SheetDateLabel)
	}
	table := fmt.Sprintf("`%s.%s.%s`", cfg.ProjectID, cfg.BigQueryDataset, bqsink.TableSellOut)

	fmt.Fprintf(os.Stderr, "tenant=%s priced items=%d price list effective from=%q\n", *tenant, len(costs), from)
	fmt.Println("-- 1) READ-ONLY preview: own-brand cost before/after by month")
	fmt.Println(bqsink.SellOutCostBackfillPreviewSQL(table, *tenant, from, costs))
	fmt.Println()
	fmt.Println("-- 2) BACKFILL (NOT executed; owner approval required)")
	fmt.Println(bqsink.SellOutCostBackfillSQL(table, *tenant, from, costs))
}
