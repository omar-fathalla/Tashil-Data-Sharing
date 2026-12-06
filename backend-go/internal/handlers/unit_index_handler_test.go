package handlers

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/unitindex"
)

type fixedUnitIndexSource struct{ ds *unitindex.Dataset }

func (s fixedUnitIndexSource) UnitIndexDataset(string) *unitindex.Dataset { return s.ds }

const (
	uiDish  = "صابون سائل اطباق"
	uiRehab = "fat_rehab_city"
	uiNasr  = "fat_nasr_city"
)

func uiSale(bc, name, chain, store, date string, own bool, units, price float64) unitindex.Row {
	return unitindex.Row{Barcode: bc, Name: name, Category: uiDish, Chain: chain, ChainLabel: chain, StoreID: store,
		StoreName: store, Date: date, IsOwn: own, Units: units, Revenue: units * price, UnitPrice: price}
}

// Two complete months (Sep, Oct) and a partial November upload.
func uiRows() []unitindex.Row {
	var rows []unitindex.Row
	for _, d := range []string{"2026-09-10", "2026-10-10"} {
		rows = append(rows,
			uiSale("own4", "فيبا 4 كجم ليمون", "fathalla", uiRehab, d, true, 10, 42.82),
			uiSale("c3", "بريل 3 كجم", "fathalla", uiRehab, d, false, 20, 36),
			uiSale("c4", "اوكسي 4 كجم", "fathalla", uiRehab, d, false, 10, 44),
			uiSale("c5", "فيري 5 كجم", "fathalla", uiNasr, d, false, 4, 70),
			uiSale("own4", "فيبا 4 كجم ليمون", "fathalla", uiNasr, d, true, 5, 43),
			uiSale("own4", "فيبا 4 كجم ليمون", "carrefour", "car_maadi", d, true, 3, 45),
			uiSale("k3", "بريل 3 كجم", "carrefour", "car_maadi", d, false, 3, 40),
		)
	}
	rows = append(rows, uiSale("c3", "بريل 3 كجم", "fathalla", uiRehab, "2026-11-02", false, 1, 36))
	return rows
}

func uiMux(h *UnitIndexHandler) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v1/analytics/competitive-unit-index", h.HandleIndex)
	mux.HandleFunc("GET /api/v1/analytics/competitive-unit-index/sku/{barcode}", h.HandleSKU)
	mux.HandleFunc("GET /api/v1/competitors/pack-overrides", h.HandleListPackOverrides)
	mux.HandleFunc("POST /api/v1/competitors/pack-overrides", h.HandleSavePackOverride)
	mux.HandleFunc("DELETE /api/v1/competitors/pack-overrides/{id}", h.HandleDeletePackOverride)
	return mux
}

func newUIHandler(t *testing.T) (*UnitIndexHandler, *firestore.Client) {
	t.Helper()
	fs := firestore.NewClient("test-db", true)
	h := NewUnitIndexHandler(fixedUnitIndexSource{unitindex.Prepare(uiRows())}, fs, fs, fs)
	h.now = func() time.Time { return time.Date(2026, 11, 20, 12, 0, 0, 0, time.UTC) }
	return h, fs
}

var uiAdmin = &domain.UserClaims{UserID: "u1", TenantID: "tenant-adeco", Email: "a@adeco.com", Role: domain.RoleVendorAdmin}

func uiPath(m map[string]interface{}, keys ...string) interface{} {
	var cur interface{} = m
	for _, k := range keys {
		mm, ok := cur.(map[string]interface{})
		if !ok {
			return nil
		}
		cur = mm[k]
	}
	return cur
}

func TestUnitIndexDefaultsToLatestCompleteMonthOfTopChain(t *testing.T) {
	h, _ := newUIHandler(t)
	rec, out := tmDo(t, uiMux(h), uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index", nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d %s", rec.Code, rec.Body.String())
	}
	if uiPath(out, "scope", "chain") != "fathalla" || uiPath(out, "scope", "month").(float64) != 10 ||
		uiPath(out, "scope", "year").(float64) != 2026 || uiPath(out, "scope", "is_default") != true {
		t.Fatalf("scope = %v", out["scope"])
	}
	if uiPath(out, "rules", "vat_label") != VATLabel || uiPath(out, "rules", "band_max").(float64) != 2 {
		t.Fatalf("rules = %v", out["rules"])
	}
	k := uiPath(out, "result", "kpis").(map[string]interface{})
	if k["matched"].(float64) != 1 || k["index"] == nil || k["index_prev"] == nil || k["prev_month"] != "2026-09" {
		t.Fatalf("kpis = %v", k)
	}
	if n := len(uiPath(out, "options", "stores").([]interface{})); n != 2 {
		t.Fatalf("store options = %d, want the 2 fathalla branches", n)
	}
	if n := len(uiPath(out, "options", "chains").([]interface{})); n != 2 {
		t.Fatalf("chain options = %v", out["options"])
	}
}

func TestUnitIndexBranchViewIsChainLevelForCompetitors(t *testing.T) {
	h, _ := newUIHandler(t)
	mux := uiMux(h)
	_, chain := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=10", nil)
	_, branch := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&store="+uiRehab+"&year=2026&month=10", nil)
	_, only := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&store="+uiRehab+"&year=2026&month=10&branch_only=true", nil)
	if uiPath(branch, "scope", "store") != uiRehab || uiPath(only, "scope", "branch_only") != false {
		t.Fatalf("scopes = %v / %v", branch["scope"], only["scope"])
	}
	for name, out := range map[string]map[string]interface{}{"branch": branch, "branch_only": only} {
		if uiPath(out, "scope", "competitor_chain_only") != true || uiPath(out, "scope", "competitor_note_ar") != domain.CompetitorChainOnlyNoteAR {
			t.Fatalf("%s scope must carry the chain-only note: %v", name, out["scope"])
		}
		if uiPath(out, "result", "competitor_chain_only") != true || uiPath(out, "result", "competitor_note_ar") != domain.CompetitorChainOnlyNoteAR {
			t.Fatalf("%s result must carry the chain-only note: %v", name, out["result"])
		}
		// Rehab alone has 2 competitors; the chain-level reference is used, never the branch's own set.
		if uiPath(out, "result", "kpis", "chain_fallback").(float64) != 0 {
			t.Fatalf("%s kpis = %v", name, uiPath(out, "result", "kpis"))
		}
		if uiPath(out, "result", "kpis", "volume_share") != nil {
			t.Fatalf("%s must not show a branch-level market share: %v", name, uiPath(out, "result", "kpis"))
		}
		for _, st := range uiPath(out, "options", "stores").([]interface{}) {
			if _, has := st.(map[string]interface{})["competitor_skus"]; has {
				t.Fatalf("%s store options must not report per-branch competitor counts: %v", name, st)
			}
		}
	}
	if uiPath(chain, "scope", "competitor_chain_only") != false || uiPath(chain, "scope", "competitor_note_ar") != nil {
		t.Fatalf("chain scope has no note: %v", chain["scope"])
	}
	ci, bi, oi := uiPath(chain, "result", "kpis", "index"), uiPath(branch, "result", "kpis", "index"), uiPath(only, "result", "kpis", "index")
	if bi != oi {
		t.Fatalf("branch_only must change nothing: %v vs %v", bi, oi)
	}
	_ = ci
}

func TestUnitIndexAllMonthsAndFilters(t *testing.T) {
	h, _ := newUIHandler(t)
	mux := uiMux(h)
	_, all := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=0", nil)
	months := uiPath(all, "result", "months").([]interface{})
	if len(months) != 3 || uiPath(all, "result", "kpis", "index_prev") != nil {
		t.Fatalf("all months = %v kpis=%v", months, uiPath(all, "result", "kpis"))
	}
	_, none := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=10&search=xyz", nil)
	if uiPath(none, "result", "kpis", "sold").(float64) != 0 || uiPath(none, "result", "kpis", "index") != nil {
		t.Fatalf("search should empty the KPIs: %v", uiPath(none, "result", "kpis"))
	}
}

func TestUnitIndexRejectsBadParamsInArabic(t *testing.T) {
	h, _ := newUIHandler(t)
	mux := uiMux(h)
	for _, path := range []string{
		"/api/v1/analytics/competitive-unit-index?month=13",
		"/api/v1/analytics/competitive-unit-index?year=abc",
		"/api/v1/analytics/competitive-unit-index?chain=nope",
		"/api/v1/analytics/competitive-unit-index?chain=fathalla&store=car_maadi",
	} {
		rec, out := tmDo(t, mux, uiAdmin, "GET", path, nil)
		msg, _ := out["error"].(string)
		if rec.Code != http.StatusBadRequest || !strings.ContainsAny(msg, "ابتثجحخدذرزسشصضطظعغفقكلمنهوي") {
			t.Errorf("%s: %d %q", path, rec.Code, msg)
		}
	}
	if rec, _ := tmDo(t, mux, nil, "GET", "/api/v1/analytics/competitive-unit-index", nil); rec.Code != http.StatusUnauthorized {
		t.Fatalf("no claims: %d", rec.Code)
	}
}

func TestUnitIndexChainKAMIsPinnedToChain(t *testing.T) {
	h, _ := newUIHandler(t)
	kam := &domain.UserClaims{UserID: "k", TenantID: "tenant-adeco", Role: domain.RoleChainKAM, AssignedChain: "carrefour"}
	rec, out := tmDo(t, uiMux(h), kam, "GET", "/api/v1/analytics/competitive-unit-index?chain=fathalla", nil)
	if rec.Code != http.StatusOK || uiPath(out, "scope", "chain") != "carrefour" {
		t.Fatalf("kam scope: %d %v", rec.Code, out["scope"])
	}
	chains := uiPath(out, "options", "chains").([]interface{})
	if len(chains) != 1 {
		t.Fatalf("kam must only see its chain: %v", chains)
	}
}

func TestUnitIndexUsesOwnerPinsAndExclusions(t *testing.T) {
	h, fs := newUIHandler(t)
	mux := uiMux(h)
	path := "/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=10"
	_, before := tmDo(t, mux, uiAdmin, "GET", path, nil)
	if err := fs.SaveCompetitorMapping(t.Context(), &domain.CompetitorMapping{TenantID: "tenant-adeco", OwnBarcode: "own4",
		CompetitorBarcode: "c5", RetailerChain: "Fathalla", Kind: domain.CompetitorMappingExclude}); err != nil {
		t.Fatal(err)
	}
	_, after := tmDo(t, mux, uiAdmin, "GET", path, nil)
	if uiPath(before, "result", "kpis", "index") == uiPath(after, "result", "kpis", "index") {
		t.Fatalf("exclusion did not change the index: %v", uiPath(after, "result", "kpis"))
	}
	rec, d := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index/sku/own4?chain=fathalla&year=2026&month=10", nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("detail %d %s", rec.Code, rec.Body.String())
	}
	excluded := false
	for _, c := range uiPath(d, "detail", "candidates").([]interface{}) {
		cm := c.(map[string]interface{})
		excluded = excluded || (cm["barcode"] == "c5" && cm["excluded"] == true)
	}
	if !excluded {
		t.Fatalf("candidates must flag the excluded competitor: %v", uiPath(d, "detail", "candidates"))
	}
	if rec, _ := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index/sku/c3?chain=fathalla", nil); rec.Code != http.StatusNotFound {
		t.Fatalf("competitor barcode detail: want 404, got %d", rec.Code)
	}
}

func TestPackOverridesCRUDValidationAndRoles(t *testing.T) {
	h, _ := newUIHandler(t)
	mux := uiMux(h)
	viewer := &domain.UserClaims{UserID: "v", TenantID: "tenant-adeco", Role: domain.RoleViewer}
	body := map[string]interface{}{"barcode": "own4", "qty": 2, "unit": "kg", "multiplier": 1, "note": "عبوة 2 كجم"}
	if rec, _ := tmDo(t, mux, viewer, "POST", "/api/v1/competitors/pack-overrides", body); rec.Code != http.StatusForbidden {
		t.Fatalf("viewer save: want 403, got %d", rec.Code)
	}
	for _, bad := range []map[string]interface{}{
		{"barcode": "", "qty": 1, "unit": "kg"},
		{"barcode": "own4", "qty": 0, "unit": "kg"},
		{"barcode": "own4", "qty": 40, "unit": "kg"},
		{"barcode": "own4", "qty": 1, "unit": "box"},
		{"barcode": "own4", "qty": 1, "unit": "kg", "kind": "mixed"},
	} {
		if rec, _ := tmDo(t, mux, uiAdmin, "POST", "/api/v1/competitors/pack-overrides", bad); rec.Code != http.StatusBadRequest {
			t.Errorf("%v: want 400, got %d", bad, rec.Code)
		}
	}
	rec, out := tmDo(t, mux, uiAdmin, "POST", "/api/v1/competitors/pack-overrides", body)
	if rec.Code != http.StatusOK {
		t.Fatalf("save %d %s", rec.Code, rec.Body.String())
	}
	id := uiPath(out, "override", "id").(string)
	if rec, _ = tmDo(t, mux, uiAdmin, "POST", "/api/v1/competitors/pack-overrides", body); rec.Code != http.StatusOK {
		t.Fatalf("idempotent re-save: %d", rec.Code)
	}
	_, list := tmDo(t, mux, uiAdmin, "GET", "/api/v1/competitors/pack-overrides", nil)
	if list["count"].(float64) != 1 {
		t.Fatalf("list after two saves = %v", list)
	}
	_, d := tmDo(t, mux, uiAdmin, "GET", "/api/v1/analytics/competitive-unit-index/sku/own4?chain=fathalla&year=2026&month=10", nil)
	if uiPath(d, "detail", "sku", "confidence") != "override" || uiPath(d, "detail", "sku", "qty").(float64) != 2 {
		t.Fatalf("override not applied: %v", uiPath(d, "detail", "sku"))
	}
	if rec, _ = tmDo(t, mux, uiAdmin, "DELETE", "/api/v1/competitors/pack-overrides/"+id, nil); rec.Code != http.StatusOK {
		t.Fatalf("delete %d", rec.Code)
	}
	if rec, _ = tmDo(t, mux, uiAdmin, "DELETE", "/api/v1/competitors/pack-overrides/"+id, nil); rec.Code != http.StatusNotFound {
		t.Fatalf("second delete: want 404, got %d", rec.Code)
	}
}

func TestUnitIndexBranchOptionsListEveryBranchOfTheChain(t *testing.T) {
	h, _ := newUIHandler(t)
	mux := uiMux(h)
	for _, path := range []string{
		"/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=10",
		"/api/v1/analytics/competitive-unit-index?chain=fathalla&store=" + uiRehab + "&year=2026&month=10",
		"/api/v1/analytics/competitive-unit-index?chain=fathalla&year=2026&month=0",
	} {
		_, out := tmDo(t, mux, uiAdmin, "GET", path, nil)
		stores := uiPath(out, "options", "stores").([]interface{})
		if len(stores) != 2 {
			t.Fatalf("%s: store options = %d, want both fathalla branches whatever the store or month filter", path, len(stores))
		}
	}
}
