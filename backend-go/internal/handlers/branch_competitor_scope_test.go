package handlers

import (
	"context"
	"encoding/csv"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

const branchScopeTenant = "tenant-branch-scope-test"

func seedBranchScopeTenant(t *testing.T) *AnalyticsHandler {
	t.Helper()
	handler, bqClient := setupTestAnalyticsHandler()
	mk := func(id, store, name, supplier string, own bool, rev float64) domain.SellOutFact {
		return domain.SellOutFact{
			RecordID: id, TenantID: branchScopeTenant, RetailerChain: "fathalla", StoreID: store, StoreName: name,
			Barcode: "62211" + id, SKUName: "صنف " + id, Supplier: supplier, IsOwnBrand: own, QuantitySold: 1, NetRevenue: rev,
			TransactionDate: "2026-10-15",
		}
	}
	if err := bqClient.InsertSellOutFacts(context.Background(), []domain.SellOutFact{
		mk("own1", "fat_smouha", "فرع سموحة", "", true, 100),
		mk("own2", "fat_smouha_mini", "فرع سموحة ميني", "", true, 10),
		// Competitor rows live on the chain's best-selling branch only.
		mk("cmp1", "fat_smouha", "فرع سموحة", "Persil", false, 500),
	}); err != nil {
		t.Fatal(err)
	}
	return handler
}

func recordIDs(t *testing.T, records interface{}) []string {
	t.Helper()
	raw, _ := json.Marshal(records)
	var page []domain.SellOutFact
	_ = json.Unmarshal(raw, &page)
	ids := make([]string, 0, len(page))
	for _, r := range page {
		ids = append(ids, r.RecordID)
	}
	return ids
}

func getRecords(t *testing.T, h *AnalyticsHandler, query string) PaginatedRecordsResponse {
	t.Helper()
	rec := httptest.NewRecorder()
	h.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?"+query, branchScopeTenant))
	return decodeRecords(t, rec)
}

func TestRecordsBranchFilterIsExactAcrossHandlerAndExport(t *testing.T) {
	h := seedBranchScopeTenant(t)
	resp := getRecords(t, h, "store_id=fat_smouha&supplier=own")
	if ids := recordIDs(t, resp.Records); len(ids) != 1 || ids[0] != "own1" {
		t.Fatalf("Smouha must not pull Smouha Mini: %v", ids)
	}
	resp = getRecords(t, h, "store_id=fat_smouha_mini&supplier=own")
	if ids := recordIDs(t, resp.Records); len(ids) != 1 || ids[0] != "own2" {
		t.Fatalf("Smouha Mini must not pull Smouha: %v", ids)
	}

	rec := httptest.NewRecorder()
	h.HandleRecordsExport(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records/export?store_id=fat_smouha", branchScopeTenant))
	rows, err := csv.NewReader(strings.NewReader(strings.TrimPrefix(rec.Body.String(), "\uFEFF"))).ReadAll()
	if err != nil || len(rows) != 2 || rows[1][2] != "fat_smouha" {
		t.Fatalf("export must be exact too: %v %v", rows, err)
	}
}

func TestRecordsBranchViewNeverServesCompetitorRows(t *testing.T) {
	h := seedBranchScopeTenant(t)

	chainWide := getRecords(t, h, "supplier=all_market")
	if len(recordIDs(t, chainWide.Records)) != 3 || chainWide.CompetitorNoteAR != "" {
		t.Fatalf("chain-level full market keeps competitors and has no note: %+v", chainWide)
	}

	full := getRecords(t, h, "store_id=fat_smouha&supplier=all_market")
	if ids := recordIDs(t, full.Records); len(ids) != 1 || ids[0] != "own1" {
		t.Fatalf("branch + full market must drop competitor rows: %v", ids)
	}
	if full.TotalNetRevenue != 100 || full.CompetitorNoteAR != domain.CompetitorChainOnlyNoteAR {
		t.Fatalf("branch full-market totals must be own-only with the chain-only note: %+v", full)
	}

	named := getRecords(t, h, "store_id=fat_smouha&supplier=Persil")
	if named.TotalCount != 0 || len(recordIDs(t, named.Records)) != 0 || named.CompetitorNoteAR != domain.CompetitorChainOnlyNoteAR {
		t.Fatalf("a named competitor has no branch-level rows: %+v", named)
	}

	own := getRecords(t, h, "store_id=fat_smouha")
	if own.CompetitorNoteAR != "" || own.TotalCount != 1 {
		t.Fatalf("own-brand branch view needs no note: %+v", own)
	}

	rec := httptest.NewRecorder()
	h.HandleRecordsExport(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records/export?store_id=fat_smouha&supplier=all", branchScopeTenant))
	if strings.Contains(rec.Body.String(), "Persil") {
		t.Fatal("export of a branch view must not contain competitor rows")
	}
}

func TestRecordsBranchViewNarrowsBigQuerySupplierFilter(t *testing.T) {
	h := seedBranchScopeTenant(t)
	fake := &fakeRecordsQuerier{res: &bqsink.RecordsResult{
		Totals: bqsink.RecordsTotals{TotalCount: 1, NetRevenue: 100, UnitsSold: 1, Stores: 1, SKUs: 1},
		Page:   []domain.SellOutFact{{RecordID: "own1", NetRevenue: 100}},
	}}
	h.WithRecordsQuerier(fake)
	rec := httptest.NewRecorder()
	h.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?store_id=fat_smouha&supplier=all_market", branchScopeTenant))
	resp := decodeRecords(t, rec)
	if fake.calls != 1 || fake.last.Supplier != "own" || fake.last.Store != "fat_smouha" {
		t.Fatalf("BigQuery must be asked for own-brand rows of the exact branch: %+v", fake.last)
	}
	if resp.CompetitorNoteAR != domain.CompetitorChainOnlyNoteAR {
		t.Fatalf("BigQuery response must carry the note: %+v", resp)
	}

	fake.calls = 0
	rec = httptest.NewRecorder()
	h.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?store_id=fat_smouha&supplier=Persil", branchScopeTenant))
	if fake.calls != 0 {
		t.Fatalf("a named competitor in a branch view must not query BigQuery")
	}
}
