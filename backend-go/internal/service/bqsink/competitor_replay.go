package bqsink

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"cloud.google.com/go/bigquery"
	"google.golang.org/api/iterator"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// CompetitorRowSQL is TRUE for a stored competitor row (not own-brand, with a supplier).
const CompetitorRowSQL = "(NOT IFNULL(is_own_brand, FALSE) AND TRIM(IFNULL(supplier, '')) != '')"

// competitorArchiveDeleteWhere selects the rows one archive owns. It is deliberately stricter than
// archiveDeleteWhere (no batch or legacy file-name clauses): a competitor replay must never touch a
// row that does not carry the archive id.
const competitorArchiveDeleteWhere = "tenant_id = @tenant_id AND IFNULL(archive_id, '') != '' AND archive_id = @archive_id"

// StreamSellOutCompetitorReplace is the write plan of the scoped competitor re-ingest: it loads the
// given competitor facts of ONE archive and, in the same atomic DELETE+INSERT transaction used by every
// replace, removes only that archive's competitor rows (own-brand rows are never read back, rewritten
// or deleted). The archive's batch_id, archive_id and source_file come from meta and the rows are
// written as write_mode=replace_periods with ingestedAt as their ingested_at, so the read view's
// winning batch per chain x month cannot change.
func StreamSellOutCompetitorReplace(meta Meta, facts []domain.SellOutFact, ingestedAt time.Time) (Plan, error) {
	if strings.TrimSpace(meta.ArchiveID) == "" {
		return Plan{}, errors.New("competitor replay needs an archive id")
	}
	if strings.TrimSpace(meta.BatchID) == "" {
		return Plan{}, errors.New("competitor replay needs the archive's original batch id")
	}
	for i := range facts {
		if !domain.IsCompetitorFact(facts[i]) {
			return Plan{}, fmt.Errorf("competitor replay refused: row %d is an own-brand row", i)
		}
	}
	p := StreamSellOut(meta, facts, ModeReplacePeriods, ingestedAt)
	p.DeleteWhere = competitorArchiveDeleteWhere
	p.ExtraDeleteWhere = CompetitorRowSQL
	return p, nil
}

// CompetitorMonthStat is the stored competitor rows of one archive for one chain x month.
type CompetitorMonthStat struct {
	Chain     string
	Month     string
	Rows      int
	SKUMonths int
	Revenue   float64
	Units     float64
	// AvgStores is the average number of distinct named branches per competitor SKU-month.
	AvgStores float64
	// UnallocatedRevenue is the part of Revenue on the unallocated reconciliation rows (the booked
	// difference between the sheet total and its branch columns).
	UnallocatedRevenue float64
}

// CompetitorArchiveInfo is what the stored competitor rows of one archive look like today.
type CompetitorArchiveInfo struct {
	// BatchIDs are the batch ids carried by the archive's stored competitor rows.
	BatchIDs []string
	// ServingBatchIDs are the distinct batch ids stored in BigQuery for ALL of the archive's
	// replace_periods rows (own-brand and competitor). The replay needs exactly one: it is the batch
	// the read view competes on, and the one every replayed row must carry. It can differ from the
	// batch id in the archive's GCS metadata file, which a backend restart rewrites.
	ServingBatchIDs []string
	SourceFile      string
	WriteModes      []string
	IngestedAt      time.Time
	Months          []CompetitorMonthStat
	// OwnRows is the number of own-brand rows of the archive (reported, never touched).
	OwnRows int
}

// CompetitorReplayer is implemented by sinks that can run the scoped competitor re-ingest.
type CompetitorReplayer interface {
	// CompetitorArchiveInfo reads the BEFORE state (read-only).
	CompetitorArchiveInfo(ctx context.Context, tenantID, archiveID string) (*CompetitorArchiveInfo, error)
	// ReplaceArchiveCompetitors runs StreamSellOutCompetitorReplace.
	ReplaceArchiveCompetitors(ctx context.Context, meta Meta, facts []domain.SellOutFact, ingestedAt time.Time) *Result
}

// CompetitorArchiveBatchSQL is the read-only query for the batch ids of an archive's serving rows
// (tableRef already back-quoted).
func CompetitorArchiveBatchSQL(tableRef string) string {
	return "SELECT DISTINCT IFNULL(batch_id, '') batch_id FROM " + tableRef +
		" WHERE tenant_id = @tenant_id AND archive_id = @archive_id" +
		" AND IFNULL(write_mode, 'replace_periods') = 'replace_periods' ORDER BY 1"
}

// CompetitorArchiveInfoSQL is the read-only BEFORE query (tableRef already back-quoted). Every
// aggregate is cast to FLOAT64: SUM over an INT64 column (quantity_sold) is INT64 and does not scan
// into the float fields of the result.
func CompetitorArchiveInfoSQL(tableRef string) string {
	unalloc := "ENDS_WITH(LOWER(IFNULL(store_id, '')), 'unallocated')"
	return "WITH c AS (SELECT IFNULL(batch_id, '') batch_id, IFNULL(source_file, '') source_file," +
		" IFNULL(write_mode, 'replace_periods') write_mode, IFNULL(chain_key, '') chain_key, IFNULL(period_month, '') period_month," +
		" supplier, barcode, COUNT(*) n, COUNT(DISTINCT IF(" + unalloc + ", NULL, IFNULL(store_id, ''))) stores," +
		" SUM(net_revenue) rev, SUM(IF(" + unalloc + ", net_revenue, 0)) unalloc_rev, SUM(quantity_sold) units, MAX(ingested_at) ts" +
		" FROM " + tableRef + " WHERE tenant_id = @tenant_id AND archive_id = @archive_id AND " + CompetitorRowSQL +
		" GROUP BY 1, 2, 3, 4, 5, 6, 7)" +
		" SELECT batch_id, source_file, write_mode, chain_key, period_month, SUM(n) n, COUNT(*) sku_months," +
		" CAST(IFNULL(SUM(rev), 0) AS FLOAT64) rev, CAST(IFNULL(SUM(unalloc_rev), 0) AS FLOAT64) unalloc_rev," +
		" CAST(IFNULL(SUM(units), 0) AS FLOAT64) units, CAST(IFNULL(AVG(NULLIF(stores, 0)), 0) AS FLOAT64) avg_stores, MAX(ts) ts" +
		" FROM c GROUP BY 1, 2, 3, 4, 5 ORDER BY 4, 5"
}

// CompetitorArchiveInfo implements CompetitorReplayer.
func (s *BigQuerySink) CompetitorArchiveInfo(ctx context.Context, tenantID, archiveID string) (*CompetitorArchiveInfo, error) {
	tenantID = NormalizeTenant(tenantID)
	q := s.client.Query(CompetitorArchiveInfoSQL(s.ref(TableSellOut)))
	q.Location = s.cfg.Location
	q.Parameters = []bigquery.QueryParameter{{Name: "tenant_id", Value: tenantID}, {Name: "archive_id", Value: archiveID}}
	it, err := q.Read(ctx)
	if err != nil {
		return nil, fmt.Errorf("read competitor rows of archive %s: %w", archiveID, err)
	}
	info := &CompetitorArchiveInfo{}
	batches, modes := map[string]bool{}, map[string]bool{}
	for {
		var row struct {
			BatchID    string    `bigquery:"batch_id"`
			Source     string    `bigquery:"source_file"`
			WriteMode  string    `bigquery:"write_mode"`
			Chain      string    `bigquery:"chain_key"`
			Month      string    `bigquery:"period_month"`
			N          int64     `bigquery:"n"`
			SKUMonths  int64     `bigquery:"sku_months"`
			Rev        float64   `bigquery:"rev"`
			UnallocRev float64   `bigquery:"unalloc_rev"`
			Units      float64   `bigquery:"units"`
			AvgStores  float64   `bigquery:"avg_stores"`
			TS         time.Time `bigquery:"ts"`
		}
		if err := it.Next(&row); err == iterator.Done {
			break
		} else if err != nil {
			return nil, fmt.Errorf("read competitor rows of archive %s: %w", archiveID, err)
		}
		batches[row.BatchID] = true
		modes[row.WriteMode] = true
		if info.SourceFile == "" {
			info.SourceFile = row.Source
		}
		if row.TS.After(info.IngestedAt) {
			info.IngestedAt = row.TS
		}
		info.Months = append(info.Months, CompetitorMonthStat{Chain: row.Chain, Month: row.Month, Rows: int(row.N),
			SKUMonths: int(row.SKUMonths), Revenue: row.Rev, UnallocatedRevenue: row.UnallocRev, Units: row.Units, AvgStores: row.AvgStores})
	}
	info.BatchIDs, info.WriteModes = sortedKeys(batches), sortedKeys(modes)

	bq := s.client.Query(CompetitorArchiveBatchSQL(s.ref(TableSellOut)))
	bq.Location = s.cfg.Location
	bq.Parameters = q.Parameters
	bit, err := bq.Read(ctx)
	if err != nil {
		return nil, fmt.Errorf("read batch ids of archive %s: %w", archiveID, err)
	}
	serving := map[string]bool{}
	for {
		var row struct {
			BatchID string `bigquery:"batch_id"`
		}
		if err := bit.Next(&row); err == iterator.Done {
			break
		} else if err != nil {
			return nil, fmt.Errorf("read batch ids of archive %s: %w", archiveID, err)
		}
		serving[row.BatchID] = true
	}
	info.ServingBatchIDs = sortedKeys(serving)

	oq := s.client.Query("SELECT COUNT(*) n FROM " + s.ref(TableSellOut) +
		" WHERE tenant_id = @tenant_id AND archive_id = @archive_id AND NOT " + CompetitorRowSQL)
	oq.Location = s.cfg.Location
	oq.Parameters = q.Parameters
	oit, err := oq.Read(ctx)
	if err != nil {
		return nil, fmt.Errorf("count own rows of archive %s: %w", archiveID, err)
	}
	var own struct {
		N int64 `bigquery:"n"`
	}
	if err := oit.Next(&own); err != nil && err != iterator.Done {
		return nil, err
	}
	info.OwnRows = int(own.N)
	return info, nil
}

// ReplaceArchiveCompetitors implements CompetitorReplayer.
func (s *BigQuerySink) ReplaceArchiveCompetitors(ctx context.Context, meta Meta, facts []domain.SellOutFact, ingestedAt time.Time) *Result {
	plan, err := StreamSellOutCompetitorReplace(meta, facts, ingestedAt)
	if err != nil {
		return &Result{Status: StatusFailed, Table: TableSellOut, Error: err.Error()}
	}
	return s.run(ctx, plan, "replace_competitors")
}
