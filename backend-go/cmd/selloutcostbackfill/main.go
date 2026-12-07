// Command selloutcostbackfill prints the one-off BigQuery script that re-materialises the Sell-Out
// retailer cost columns (factory_unit_cost, total_factory_cost, retailer_gross_profit,
// retailer_margin_pct) on the excl.-VAT basis with price-list effective dating, one block per chain:
// cost = K × (1 − invoice%) × (1 − extra%) with THAT chain's saved terms (domain.ChainCostTerms).
//
// It only reads the product master JSON and a JSON copy of the tenant's chain discount profiles and
// prints SQL: per chain a read-only preview (cost before/after by month) and the UPDATE script. It
// never connects to BigQuery or Firestore and writes no files. Run the previews first, then the
// UPDATEs with `bq query --use_legacy_sql=false` after owner approval. Rows still in the streaming
// buffer cannot be updated; wait ~90 minutes after the last upload.
//
//	PROJECT_ID=... BIGQUERY_DATASET=tashil_analytics go run ./cmd/selloutcostbackfill \
//	  -tenant=tenant-adeco -profiles=chain_discount_profiles.json [-chain=all] \
//	  [-pm=data/product_master/tenant-adeco.json] [-effective-from=2026-08-01]
//
// -profiles is a JSON copy of the tenant's chain_discount_profiles document ({"profiles": [...]}) or
// its profiles array. -chain=all (default) prints every chain that has a saved profile; a chain with
// no saved profile already carries the default terms and is listed, not repriced.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

func main() {
	tenant := flag.String("tenant", "tenant-adeco", "tenant id")
	chain := flag.String("chain", "all", "retailer chain to reprice with its saved terms, or all (every chain with a saved profile)")
	profilesPath := flag.String("profiles", "", "JSON copy of the tenant's chain discount profiles (required)")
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
	profiles, err := loadChainProfiles(*profilesPath)
	if err != nil {
		log.Fatal(err)
	}
	from := *effectiveFrom
	if from == "" {
		from = pm.EffectiveFrom
	}
	if from == "" {
		from = domain.PriceListEffectiveFrom(pm.SourceFilename, pm.SheetDateLabel)
	}
	table := fmt.Sprintf("`%s.%s.%s`", cfg.ProjectID, cfg.BigQueryDataset, bqsink.TableSellOut)

	chains := selectedChains(*chain, profiles)
	fmt.Println("-- NOT executed; owner approval required")
	if want := normChain(*chain); want != "all" && want != "" {
		if _, ok := profiles[want]; !ok {
			fmt.Printf("-- chain=%s has NO saved discount profile: its rows keep the default terms; nothing to reprice\n", want)
		}
	}
	for _, ch := range chains {
		terms := domain.ChainCostTermsFor(profiles[ch], true)
		costs := chainCosts(pm.Items, terms)
		if len(costs) == 0 {
			log.Fatalf("no priced items in %s", path)
		}
		fmt.Fprintf(os.Stderr, "tenant=%s chain=%s priced items=%d price list effective from=%q\n", *tenant, ch, len(costs), from)
		fmt.Println()
		fmt.Printf("-- chain=%s terms: invoice %g%%, extra %g%% (saved chain profile); cost = K × (1 − invoice%%) × (1 − extra%%)\n",
			ch, terms.InvoicePct, terms.ExtraPct)
		fmt.Printf("-- 1) READ-ONLY preview (%s): own-brand cost before/after by month\n", ch)
		fmt.Println(bqsink.SellOutCostBackfillPreviewSQL(table, *tenant, ch, from, costs))
		fmt.Println()
		fmt.Printf("-- 2) BACKFILL (%s; NOT executed; owner approval required)\n", ch)
		fmt.Println(bqsink.SellOutCostBackfillSQL(table, *tenant, ch, from, costs))
	}
	if len(chains) == 0 {
		fmt.Println("-- no chain with a saved discount profile selected; nothing to reprice")
	}
}

func normChain(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// selectedChains are the chains to reprice: the requested one when it has a saved profile, or every
// chain with a saved profile for "all".
func selectedChains(chain string, profiles map[string]domain.ChainDiscountProfile) []string {
	want := normChain(chain)
	if want != "all" && want != "" {
		if _, ok := profiles[want]; ok {
			return []string{want}
		}
		return nil
	}
	out := make([]string, 0, len(profiles))
	for k := range profiles {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

func chainCosts(items []domain.ProductMasterItem, terms domain.ChainCostTerms) map[string]float64 {
	costs := map[string]float64{}
	for _, it := range items {
		if code, v := domain.NormalizeItemCode(it.ItemCode), terms.ChainNetUnitCostExclVAT(it); code != "" && v > 0 {
			costs[code] = v
		}
	}
	return costs
}

// loadChainProfiles reads the saved profiles (keyed by normalised chain) from a JSON copy of the
// profiles document or its profiles array.
func loadChainProfiles(path string) (map[string]domain.ChainDiscountProfile, error) {
	if strings.TrimSpace(path) == "" {
		return nil, fmt.Errorf("-profiles is required: each chain is repriced with its own saved terms")
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var doc domain.ChainDiscountProfiles
	if err := json.Unmarshal(raw, &doc); err != nil || len(doc.Profiles) == 0 {
		var list []domain.ChainDiscountProfile
		if lerr := json.Unmarshal(raw, &list); lerr != nil {
			return nil, fmt.Errorf("%s: not a chain discount profiles document or list", path)
		}
		doc.Profiles = list
	}
	out := map[string]domain.ChainDiscountProfile{}
	for _, p := range doc.Profiles {
		if k := normChain(p.Chain); k != "" {
			out[k] = p
		}
	}
	return out, nil
}
