package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/unitindex"
)

const branchLevelTenant = "tenant-branch-level-test"

func seedBranchLevelTenant(t *testing.T) *AnalyticsHandler {
	t.Helper()
	handler, bqClient := setupTestAnalyticsHandler()
	mk := func(id, store, supplier string, own bool, scope string, rev float64) domain.SellOutFact {
		return domain.SellOutFact{
			RecordID: id, TenantID: branchLevelTenant, RetailerChain: "fathalla", StoreID: store, StoreName: store,
			Barcode: "62211" + id, SKUName: "صنف " + id, Supplier: supplier, IsOwnBrand: own, CompetitorScope: scope,
			QuantitySold: 1, NetRevenue: rev, TransactionDate: "2026-10-15",
		}
	}
	if err := bqClient.InsertSellOutFacts(context.Background(), []domain.SellOutFact{
		mk("own1", "fat_smouha", "", true, "", 100),
		mk("own2", "fat_stanley", "", true, "", 10),
		mk("cmp1", "fat_smouha", "مثال مورد", false, "branch", 40),
		mk("cmp2", "fat_stanley", "مثال مورد", false, "branch", 25),
	}); err != nil {
		t.Fatal(err)
	}
	return handler
}

func getBranchLevelRecords(t *testing.T, h *AnalyticsHandler, query string) PaginatedRecordsResponse {
	t.Helper()
	rec := httptest.NewRecorder()
	h.HandleRecords(rec, authenticatedRequest(http.MethodGet, "/api/v1/analytics/records?"+query, branchLevelTenant))
	return decodeRecords(t, rec)
}

func TestRecordsBranchViewServesThatBranchsCompetitorRowsOnBranchLevelData(t *testing.T) {
	h := seedBranchLevelTenant(t)

	full := getBranchLevelRecords(t, h, "store_id=fat_smouha&supplier=all_market")
	ids := recordIDs(t, full.Records)
	if len(ids) != 2 || full.TotalNetRevenue != 140 {
		t.Fatalf("branch + full market = own + that branch's competitors, got %v rev=%v", ids, full.TotalNetRevenue)
	}
	for _, id := range ids {
		if id == "cmp2" || id == "own2" {
			t.Fatalf("another branch leaked into fat_smouha: %v", ids)
		}
	}
	if full.CompetitorNoteAR != "" {
		t.Fatalf("branch-level data carries no chain-only note: %q", full.CompetitorNoteAR)
	}

	named := getBranchLevelRecords(t, h, "store_id=fat_smouha&supplier="+url.QueryEscape("مثال مورد"))
	if ids := recordIDs(t, named.Records); len(ids) != 1 || ids[0] != "cmp1" || named.CompetitorNoteAR != "" {
		t.Fatalf("a named competitor in a branch view returns its branch rows: %v %+v", ids, named)
	}

	chainWide := getBranchLevelRecords(t, h, "supplier=all_market")
	if len(recordIDs(t, chainWide.Records)) != 4 {
		t.Fatalf("chain-level full market keeps every row: %v", recordIDs(t, chainWide.Records))
	}

	// A period outside the branch-level months (no competitor rows at all) still resolves legacy-safe.
	other := getBranchLevelRecords(t, h, "store_id=fat_smouha&supplier=all_market&start_date=2025-01-01&end_date=2025-01-31")
	if other.TotalCount != 0 {
		t.Fatalf("no rows expected outside the data: %+v", other)
	}
}

func branchLevelUIRows(octBranchLevel bool) []unitindex.Row {
	rows := uiRows()
	for i := range rows {
		if !rows[i].IsOwn && rows[i].Date[:7] == "2026-10" {
			rows[i].CompetitorBranch = octBranchLevel
		}
	}
	return rows
}

func TestUnitIndexScopeReportsBranchLevelPerPeriodAndHonoursBranchOnly(t *testing.T) {
	fs := firestore.NewClient("test-db", true)
	h := NewUnitIndexHandler(fixedUnitIndexSource{unitindex.Prepare(branchLevelUIRows(true))}, fs, fs, fs)
	h.now = func() time.Time { return time.Date(2026, 11, 20, 12, 0, 0, 0, time.UTC) }
	mux := uiMux(h)
	base := "/api/v1/analytics/competitive-unit-index?chain=fathalla&store=" + uiNasr

	_, oct := tmDo(t, mux, uiAdmin, "GET", base+"&year=2026&month=10&branch_only=true", nil)
	if uiPath(oct, "scope", "competitor_branch_level") != true || uiPath(oct, "scope", "competitor_chain_only") != false ||
		uiPath(oct, "scope", "competitor_note_ar") != nil || uiPath(oct, "scope", "branch_only") != true {
		t.Fatalf("branch-level October scope = %v", oct["scope"])
	}
	if uiPath(oct, "result", "competitor_branch_level") != true {
		t.Fatalf("result must report branch-level: %v", oct["result"])
	}
	if uiPath(oct, "result", "kpis", "chain_fallback").(float64) != 0 {
		t.Fatalf("branch-only must not fall back to the chain: %v", uiPath(oct, "result", "kpis"))
	}
	sawCoverage := false
	for _, st := range uiPath(oct, "options", "stores").([]interface{}) {
		if _, has := st.(map[string]interface{})["competitor_skus"]; has {
			sawCoverage = true
		}
	}
	if !sawCoverage {
		t.Fatalf("branch-level periods report per-branch competitor coverage: %v", uiPath(oct, "options", "stores"))
	}

	_, fallback := tmDo(t, mux, uiAdmin, "GET", base+"&year=2026&month=10", nil)
	if uiPath(fallback, "result", "kpis", "chain_fallback").(float64) < 1 {
		t.Fatalf("branch-level, toggle off: Nasr has 1 competitor so the chain fallback applies: %v", uiPath(fallback, "result", "kpis"))
	}

	_, sep := tmDo(t, mux, uiAdmin, "GET", base+"&year=2026&month=9&branch_only=true", nil)
	if uiPath(sep, "scope", "competitor_branch_level") != false || uiPath(sep, "scope", "competitor_chain_only") != true ||
		uiPath(sep, "scope", "competitor_note_ar") != domain.CompetitorChainOnlyNoteAR || uiPath(sep, "scope", "branch_only") != false {
		t.Fatalf("legacy September scope ignores branch_only and carries the note: %v", sep["scope"])
	}

	_, all := tmDo(t, mux, uiAdmin, "GET", base+"&year=2026&month=0&branch_only=true", nil)
	if uiPath(all, "scope", "competitor_branch_level") != false || uiPath(all, "scope", "competitor_chain_only") != true {
		t.Fatalf("a mixed legacy+branch period behaves as legacy: %v", all["scope"])
	}

	_, chain := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=10", nil)
	if uiPath(chain, "scope", "competitor_chain_only") != false || uiPath(chain, "scope", "competitor_note_ar") != nil {
		t.Fatalf("chain view never carries the note: %v", chain["scope"])
	}
}

func TestUnitIndexLegacyDataIsUnchanged(t *testing.T) {
	h, _ := newUIHandler(t)
	_, out := tmDo(t, uiMux(h), uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&store="+uiNasr+"&year=2026&month=10&branch_only=true", nil)
	if uiPath(out, "scope", "competitor_branch_level") != false || uiPath(out, "scope", "branch_only") != false ||
		uiPath(out, "scope", "competitor_chain_only") != true {
		t.Fatalf("legacy data must behave exactly like before: %v", out["scope"])
	}
}
