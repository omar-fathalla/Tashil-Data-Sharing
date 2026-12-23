package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

func TestTargetsSingleTargetPerYearRule(t *testing.T) {
	t.Setenv("TASHIL_TARGETS_DIR", t.TempDir())
	h, bq := setupTestAnalyticsHandler()
	ctx := context.Background()

	// Seed a Sell-Out row so share-target baseline has data if needed.
	_ = bq.InsertSellOutFacts(ctx, []domain.SellOutFact{{
		RecordID: "sy-1", TenantID: dsiHandlerTenant, RetailerChain: "fathalla",
		StoreID: "s1", StoreName: "سموحة", Barcode: "100", SKUName: "Oil",
		Category: "زيوت", QuantitySold: 10, NetRevenue: 1000, UnitPrice: 100,
		TransactionDate: "2026-06-01",
	}})

	postTarget := func(body string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		h.HandleTargets(rec, ownerRequest(http.MethodPost, "/api/v1/analytics/targets?target_type=sell_out", []byte(body), "application/json"))
		return rec
	}

	// 1. First target for (fathalla, 2026) succeeds.
	rec := postTarget(`{"retailer_chain":"fathalla","year":2026,"target_revenue_egp":200000000}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("first 2026 target: want 200, got %d %s", rec.Code, rec.Body.String())
	}
	var sum domain.TargetsSummaryResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &sum); err != nil || len(sum.Items) != 1 {
		t.Fatalf("want 1 item, got %+v err=%v", sum.Items, err)
	}
	firstID := sum.Items[0].ID

	// 2. Second target for (fathalla, 2026) — even with different branch/month/category — returns 409 Conflict.
	dup := postTarget(`{"retailer_chain":"Fathalla","year":2026,"month":3,"branch_name":"فرع محدد","category":"زيوت","target_revenue_egp":235098977.57}`)
	if dup.Code != http.StatusConflict {
		t.Fatalf("duplicate (fathalla, 2026): want 409, got %d %s", dup.Code, dup.Body.String())
	}
	var errBody map[string]string
	if err := json.Unmarshal(dup.Body.Bytes(), &errBody); err != nil {
		t.Fatal(err)
	}
	if errBody["code"] != "target_year_exists" || errBody["error"] == "" {
		t.Fatalf("unexpected conflict payload: %+v", errBody)
	}

	// 2b. Second target for (fathalla, 2026) with NO id and matching default scope
	// (month=0, all branches, all categories — what the UI add form sends) must ALSO return 409
	// and leave the original 200,000,000 target unchanged.
	dupDefault := postTarget(`{"retailer_chain":"fathalla","year":2026,"target_revenue_egp":235098977.57}`)
	if dupDefault.Code != http.StatusConflict {
		t.Fatalf("duplicate default-scope (fathalla, 2026) without id: want 409, got %d %s", dupDefault.Code, dupDefault.Body.String())
	}
	if sumCheck, err := bq.GetTargetsSummary(ctx, dsiHandlerTenant, "sell_out", "fathalla", 2026); err != nil || len(sumCheck.Items) != 1 || sumCheck.Items[0].TargetRevenueEGP != 200000000 {
		t.Fatalf("original 200M target must remain untouched, got %+v err=%v", sumCheck, err)
	}

	// 3. Batch POST containing a non-conflicting item (spinneys, 2026) AND a duplicate (fathalla, 2026)
	// returns 409 Conflict with ZERO partial writes.
	batchDup := postTarget(`{"targets":[{"retailer_chain":"spinneys","year":2026,"target_revenue_egp":1000},{"retailer_chain":"fathalla","year":2026,"target_revenue_egp":500}]}`)
	if batchDup.Code != http.StatusConflict {
		t.Fatalf("batch duplicate: want 409, got %d %s", batchDup.Code, batchDup.Body.String())
	}
	if bq.HasTargetForYear(ctx, dsiHandlerTenant, "sell_out", "spinneys", 2026) {
		t.Fatalf("batch POST must not partially write spinneys 2026 before rejecting duplicate fathalla 2026")
	}

	// 3b. Intra-batch duplicate (two spinneys 2026 items in one batch) returns 409 with ZERO writes.
	intraDup := postTarget(`{"targets":[{"retailer_chain":"spinneys","year":2026,"target_revenue_egp":1000},{"retailer_chain":"spinneys","year":2026,"month":2,"target_revenue_egp":2000}]}`)
	if intraDup.Code != http.StatusConflict {
		t.Fatalf("intra-batch duplicate: want 409, got %d %s", intraDup.Code, intraDup.Body.String())
	}
	if bq.HasTargetForYear(ctx, dsiHandlerTenant, "sell_out", "spinneys", 2026) {
		t.Fatalf("intra-batch duplicate must not partially write spinneys 2026")
	}

	// 4. Share-target creation for (fathalla, 2026) also returns 409 Conflict when one already exists.
	if _, err := bq.UpsertTarget(ctx, dsiHandlerTenant, domain.TargetRecord{
		ID: "share_dup_2026", TargetType: "sell_out", RetailerChain: "fathalla", Year: 2026, Origin: "market_share", TargetRevenueEGP: 235098977.57,
	}); err != bigquery.ErrTargetYearExists {
		t.Fatalf("expected ErrTargetYearExists from UpsertTarget, got %v", err)
	}
	shareRec := httptest.NewRecorder()
	h.HandleShareTargetSave(shareRec, ownerRequest(
		http.MethodPost,
		"/api/v1/sellout/share-target",
		[]byte(`{"retailer_chain":"fathalla","year":2026,"months_with_data":6,"categories":[{"category":"زيوت","desired_share_pct":20}]}`),
		"application/json",
	))
	if shareRec.Code != http.StatusConflict {
		t.Fatalf("share-target duplicate (fathalla, 2026): want 409, got %d %s", shareRec.Code, shareRec.Body.String())
	}

	// 5. Different year (2027) and different chain (carrefour, 2026) succeed.
	rec27 := postTarget(`{"retailer_chain":"fathalla","year":2027,"target_revenue_egp":190000000}`)
	if rec27.Code != http.StatusOK {
		t.Fatalf("(fathalla, 2027): want 200, got %d %s", rec27.Code, rec27.Body.String())
	}
	var sum27 domain.TargetsSummaryResponse
	_ = json.Unmarshal(rec27.Body.Bytes(), &sum27)
	var id27 string
	for _, it := range sum27.Items {
		if it.Year == 2027 {
			id27 = it.ID
		}
	}
	if recCar := postTarget(`{"retailer_chain":"carrefour","year":2026,"target_revenue_egp":100000000}`); recCar.Code != http.StatusOK {
		t.Fatalf("(carrefour, 2026): want 200, got %d %s", recCar.Code, recCar.Body.String())
	}

	// 6. Editing the existing (fathalla, 2026) by ID succeeds; moving 2027 -> 2026 returns 409.
	editSame := postTarget(`{"id":"` + firstID + `","retailer_chain":"fathalla","year":2026,"target_revenue_egp":205000000}`)
	if editSame.Code != http.StatusOK {
		t.Fatalf("edit same target: want 200, got %d %s", editSame.Code, editSame.Body.String())
	}
	moveConflict := postTarget(`{"id":"` + id27 + `","retailer_chain":"fathalla","year":2026,"target_revenue_egp":190000000}`)
	if moveConflict.Code != http.StatusConflict {
		t.Fatalf("move 2027 target to 2026: want 409, got %d %s", moveConflict.Code, moveConflict.Body.String())
	}

	// 7. Deleting the 2026 target allows creating a new 2026 target.
	delRec := httptest.NewRecorder()
	h.HandleTargets(delRec, ownerRequest(http.MethodDelete, "/api/v1/analytics/targets?target_type=sell_out&id="+url.QueryEscape(firstID), nil, ""))
	if delRec.Code != http.StatusOK {
		t.Fatalf("delete 2026 target: want 200, got %d %s", delRec.Code, delRec.Body.String())
	}
	recreate := postTarget(`{"retailer_chain":"fathalla","year":2026,"target_revenue_egp":200000000}`)
	if recreate.Code != http.StatusOK {
		t.Fatalf("recreate after delete: want 200, got %d %s", recreate.Code, recreate.Body.String())
	}
}
