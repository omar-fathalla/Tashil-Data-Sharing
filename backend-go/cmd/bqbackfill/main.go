// Command bqbackfill loads archive files into the BigQuery sink tables.
//
// Sell-In month-cycle force replay (one archive only — no orphan cleanup) — preferred:
//
//	TASHIL_ARCHIVE_DIR=... PROJECT_ID=... BIGQUERY_DATASET=... \
//	  USE_MOCK_SERVICES=true go run ./cmd/bqbackfill \
//	  -archive-id=arch_sellin_adeco_fathalla_1794178032976473890 \
//	  -tenant=tenant-adeco -kind=sell_in
//
// Dry-run prints per-month BEFORE/AFTER rows and net TO (no aggregates writer / no BQ writes).
// Pass -execute to replace only that archive's sell_in_records rows and synchronously
// refresh agg_sell_through (process waits for the mirror write).
//
// Sell-Out competitor-row replay (TDS-10, one archive only; dry run by default):
//
//	TASHIL_ARCHIVE_DIR=... PROJECT_ID=... USE_MOCK_SERVICES=true go run ./cmd/bqbackfill \
//	  -kind=sell_out -scope=competitors -tenant=tenant-adeco -archive-id=<archive id> -dataset=<dataset>
//
// -competitor-total=sheet_total (default) keeps the sheet's total column as the truth and books any
// difference to the branch columns on the product's unallocated gap row; branch_sum keeps the branch
// sum and writes no gap row. Every such product is listed in the report.
//
// It re-parses the archived workbook and replaces only that archive's competitor rows in one atomic
// DELETE+INSERT. -execute needs an explicit -dataset and, for tashil_analytics, -allow-prod. See
// docs/TDS10_REINGEST_RUNBOOK.md.
//
// Unscoped -execute is refused by default (never all-tenant orphan cleanup). The old
// full-archive reconcile requires explicit opt-in:
//
//	go run ./cmd/bqbackfill -legacy-reconcile-all
//	go run ./cmd/bqbackfill -legacy-reconcile-all -execute
//
// Note: like server startup, parsing may write stores/OOS alerts to Firestore when USE_MOCK_SERVICES=false.
// Run with USE_MOCK_SERVICES=true to keep Firestore and Gemini in local mock mode (recommended).
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"log"
	"os"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
	"github.com/tashil/data-sharing/backend/internal/service/ingestion"
)

func main() {
	f := parseBackfillFlags()
	if err := runBackfillEntry(f, mainScopedReplay, mainLegacyReconcile, mainCompetitorReplay); err != nil {
		log.Fatal(err)
	}
}

func parseBackfillFlags() backfillCLIFlags {
	execute := flag.Bool("execute", false, "actually write to BigQuery (default: dry-run / list only)")
	legacyAll := flag.Bool("legacy-reconcile-all", false, "opt-in to full-archive reconcile + orphan cleanup across all tenants (dangerous; off by default)")
	archiveID := flag.String("archive-id", "", "force re-parse + replace only this archive id (sell-in month-cycle replay; required for scoped mode)")
	tenant := flag.String("tenant", "tenant-adeco", "tenant id for scoped sell-in replay (setting this selects scoped mode)")
	kind := flag.String("kind", "sell_in", "sheet kind for scoped sell-in replay (setting this selects scoped mode; sell_in only)")
	scope := flag.String("scope", "", `with -kind=sell_out: "competitors" re-parses ONE archive and replaces only its competitor rows (TDS-10)`)
	dataset := flag.String("dataset", "", "BigQuery dataset for -scope=competitors (required with -execute)")
	allowProd := flag.Bool("allow-prod", false, "allow -scope=competitors -execute on the production dataset tashil_analytics")
	competitorTotal := flag.String("competitor-total", "sheet_total", `with -scope=competitors: when a product's branch columns differ from the sheet total column, "sheet_total" (default) keeps the sheet total and books the difference on the unallocated gap row, "branch_sum" keeps the branch sum and writes no gap row`)
	flag.Parse()

	f := backfillCLIFlags{
		CompetitorTotal:    *competitorTotal,
		Scope:              *scope,
		Dataset:            *dataset,
		AllowProd:          *allowProd,
		Execute:            *execute,
		LegacyReconcileAll: *legacyAll,
		ArchiveID:          *archiveID,
		Tenant:             *tenant,
		Kind:               *kind,
	}
	flag.Visit(func(fl *flag.Flag) {
		switch fl.Name {
		case "archive-id":
			f.ArchiveIDFlagSet = true
		case "tenant":
			f.TenantFlagSet = true
		case "kind":
			f.KindFlagSet = true
		case "scope":
			f.ScopeFlagSet = true
		}
	})
	return f
}

// wireBackfillProcessor builds the processor the same way main does.
// execute=false: sink may read for BEFORE counts; no aggregates writer / no scheduleRecompute.
// execute=true: attach sync-only aggregates mirror (Materialize waits; no background writes).
func wireBackfillProcessor(
	archDir, tenantHint string,
	execute bool,
	bqRepo *bigquery.Client,
	fsRepo *firestore.Client,
	agent gemini.Agent,
	sink bqsink.Sink,
) *ingestion.Processor {
	p := ingestion.NewProcessor(agent, bqRepo, fsRepo).WithArchiveDir(archDir).WithSink(sink)
	if !execute {
		return p
	}
	if bqs, ok := sink.(*bqsink.BigQuerySink); ok {
		bqRepo.AttachAggregatesWriterForSyncMirror(bqs, tenantHint)
		bqRepo.DisableBackgroundAggregatesMirror()
		p.WithSellInStore(bqs, fsRepo)
		p.WithSellOutStore(bqs, fsRepo)
	} else if w, ok := sink.(bigquery.AggregatesWriter); ok {
		// Test sinks that also mirror aggregates.
		bqRepo.AttachAggregatesWriterForSyncMirror(w, tenantHint)
		bqRepo.DisableBackgroundAggregatesMirror()
	}
	return p
}

func mustProcessor(tenantHint string, execute bool) (*ingestion.Processor, *bigquery.Client, string) {
	cfg := config.Load()
	archDir := os.Getenv("TASHIL_ARCHIVE_DIR")
	if archDir == "" {
		log.Fatal("TASHIL_ARCHIVE_DIR is required")
	}
	bqRepo := bigquery.NewClient(cfg.ProjectID, cfg.BigQueryDataset, true)
	fsRepo := firestore.NewClient(cfg.FirestoreDatabase, cfg.UseMockServices)
	agent := gemini.NewAgent(cfg.GeminiAPIKey, cfg.GeminiModel, cfg.UseMockServices).WithTier2Model(cfg.GeminiTier2Model)

	sinkCfg := bqsink.ConfigFromEnv(cfg.ProjectID, cfg.BigQueryDataset)
	sinkCfg.Enabled = true
	sink := bqsink.New(context.Background(), sinkCfg)
	p := wireBackfillProcessor(archDir, tenantHint, execute, bqRepo, fsRepo, agent, sink)
	return p, bqRepo, archDir
}

func mainScopedReplay(archiveID, tenant, kind string, execute bool) {
	p, _, _ := mustProcessor(tenant, execute)
	runScopedSellInReplay(p, tenant, archiveID, kind, execute)
}

// mainCompetitorReplay runs the scoped Sell-Out competitor replay. Firestore and the agent are always
// mock: the replay never reads or writes stores, OOS alerts or any other Firestore data.
func mainCompetitorReplay(f backfillCLIFlags) {
	cfg := config.Load()
	if ds := strings.TrimSpace(f.Dataset); ds != "" {
		cfg.BigQueryDataset = ds
	}
	archDir := os.Getenv("TASHIL_ARCHIVE_DIR")
	if archDir == "" {
		log.Fatal("TASHIL_ARCHIVE_DIR is required")
	}
	bqRepo := bigquery.NewClient(cfg.ProjectID, cfg.BigQueryDataset, true)
	fsRepo := firestore.NewClient(cfg.FirestoreDatabase, true)
	agent := gemini.NewAgent(cfg.GeminiAPIKey, cfg.GeminiModel, true)
	sinkCfg := bqsink.ConfigFromEnv(cfg.ProjectID, cfg.BigQueryDataset)
	sinkCfg.Enabled = true
	sink := bqsink.New(context.Background(), sinkCfg)
	p := wireCompetitorReplayProcessor(archDir, f.Execute, bqRepo, fsRepo, agent, sink)
	fmt.Printf("dataset=%s project=%s execute=%v\n", cfg.BigQueryDataset, cfg.ProjectID, f.Execute)
	if !runCompetitorReplay(os.Stdout, p, f.Tenant, f.ArchiveID, f.Execute, f.CompetitorTotal) {
		os.Exit(1)
	}
}

// wireCompetitorReplayProcessor builds the processor of the competitor replay: no aggregates writer
// and, for -execute, only the Sell-Out version hook (mock Firestore).
func wireCompetitorReplayProcessor(
	archDir string,
	execute bool,
	bqRepo *bigquery.Client,
	fsRepo *firestore.Client,
	agent gemini.Agent,
	sink bqsink.Sink,
) *ingestion.Processor {
	p := ingestion.NewProcessor(agent, bqRepo, fsRepo).WithArchiveDir(archDir).WithSink(sink)
	if bqs, ok := sink.(*bqsink.BigQuerySink); ok && execute {
		p.WithSellOutStore(bqs, fsRepo)
	}
	return p
}

// runCompetitorReplay prints the report and returns false when the dry run or execute failed
// (any failed safety check, or an error), which main turns into exit status 1.
func runCompetitorReplay(w io.Writer, p *ingestion.Processor, tenantID, archiveID string, execute bool, competitorTotal string) bool {
	policy, err := ingestion.ParseCompetitorTotalPolicy(competitorTotal)
	if err != nil {
		fmt.Fprintf(w, "error: %v\n", err)
		return false
	}
	rep, err := p.ReplaySellOutCompetitorsWithOptions(context.Background(), tenantID, archiveID, execute,
		ingestion.SellOutCompetitorReplayOptions{TotalPolicy: policy})
	if rep != nil {
		fmt.Fprint(w, ingestion.FormatSellOutCompetitorReplayDryRun(rep))
		if execute && rep.Executed {
			fmt.Fprintf(w, "executed: rows_written=%d sink=%s\n", rep.RowsWritten, rep.SinkStatus)
		}
	}
	if err != nil {
		fmt.Fprintf(w, "error: %v\n", err)
		return false
	}
	return rep.OK()
}

func mainLegacyReconcile(execute bool) {
	p, _, archDir := mustProcessor("tenant-adeco", execute)
	runLegacyReconcile(p, archDir, execute)
}

func runLegacyReconcile(p *ingestion.Processor, archDir string, execute bool) {
	list := p.ListArchivedFiles(context.Background(), "all", "", "", "", "all")
	fmt.Printf("archive %s: %d file(s) [legacy-reconcile-all]\n", archDir, len(list.Files))
	for _, f := range list.Files {
		fmt.Printf("  %-15s %-14s %-12s %s\n", f.FileType, f.TenantID, f.RetailChain, f.FileName)
	}

	tenants := map[string]bool{}
	for _, f := range list.Files {
		tenants[f.TenantID] = true
	}
	for t := range tenants {
		rep, err := p.ReconcileArchivesToSink(context.Background(), t, execute)
		if err != nil {
			log.Printf("tenant %s: %v", t, err)
		}
		if rep == nil {
			continue
		}
		for _, f := range rep.Files {
			fmt.Printf("  %-14s %-45s archive=%-7d bq_before=%-7d legacy=%-7d bq_after=%-7d %s\n", f.Kind, f.FileName, f.ArchiveRows, f.StoredBefore, f.LegacyBefore, f.StoredAfter, f.Action)
		}
		for k, n := range rep.OrphanRows {
			fmt.Printf("  orphan rows %s: %d (deleted=%v)\n", k, n, rep.OrphanDeleted[k])
		}
	}
	if !execute {
		fmt.Println("dry run: pass -execute with -legacy-reconcile-all to write missing files and drop orphan rows")
	}
}

func runScopedSellInReplay(p *ingestion.Processor, tenantID, archiveID, kind string, execute bool) {
	rep, err := p.ReplaySellInArchive(context.Background(), tenantID, archiveID, kind, execute)
	if err != nil {
		if rep != nil {
			fmt.Print(ingestion.FormatSellInArchiveReplayDryRun(rep))
			if execute {
				fmt.Printf("executed_partial: rows_written=%d sink=%s aggregates=%s\n",
					rep.RowsWritten, rep.SinkStatus, rep.AggRefresh)
			}
		}
		log.Fatal(err)
	}
	fmt.Print(ingestion.FormatSellInArchiveReplayDryRun(rep))
	if execute {
		fmt.Printf("executed: rows_written=%d sink=%s aggregates=%s\n",
			rep.RowsWritten, rep.SinkStatus, rep.AggRefresh)
	}
}
