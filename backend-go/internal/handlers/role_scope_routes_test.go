package handlers

import (
	"context"
	"encoding/csv"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
	"github.com/tashil/data-sharing/backend/internal/service/ingestion"
	"github.com/tashil/data-sharing/backend/internal/service/matcher"
	"github.com/tashil/data-sharing/backend/internal/service/sellinassist"
)

const (
	scopeTestTenant = "tenant-adeco"
	scopeTestChain  = "carrefour"
	scopeTestRegion = "شرق الإسكندرية"
)

// routeExpect is what a scoped role must get from a GET route.
type routeExpect int

const (
	// expectScoped: any non-5xx status; a 200 body is checked for chain / region / cost leaks.
	expectScoped routeExpect = iota
	// expectDenied: 403 (or 401 for super-admin-only routes).
	expectDenied
	// expectPublic: no auth involved; only checked for non-5xx.
	expectPublic
)

type scopedRoute struct {
	pattern string // exactly as registered in cmd/server/main.go
	path    string // concrete path to request ({id} filled in)
	handler http.HandlerFunc
	kam     routeExpect
	sup     routeExpect
	// regionRows names the JSON array (dotted path) whose rows carry store_name / store_id and must
	// all be inside the supervisor's region.
	regionRows string
}

// costKeys are factory cost, discount and margin fields; neither chain_kam nor field_supervisor may
// see a non-zero value in any of them.
var costKeys = map[string]bool{
	"factory_unit_cost": true, "net_carton_invoice_cost": true, "net_unit_invoice_cost": true,
	"prev_net_unit_invoice_cost": true, "prev_net_carton_invoice_cost": true,
	"invoice_discount_pct": true, "extra_discount_pct": true, "default_discount_pct": true,
	"total_factory_cost": true, "retailer_gross_profit": true, "retailer_margin_pct": true,
	"total_retailer_gross_profit": true, "avg_retailer_margin_pct": true,
	"sell_out_factory_cost_egp": true, "factory_cost_incl_vat_egp": true,
	"chain_gross_margin_egp": true, "chain_gross_margin_pct": true,
	"default_invoice_discount_pct": true, "default_additional_discount_pct": true,
}

// chainKeys hold one retail chain per value; for a chain KAM every non-empty value must be the
// assigned chain.
var chainKeys = map[string]bool{
	"retailer_chain": true, "chain_name": true, "retailer_detected": true, "active_chains": true,
}

// seedScopePricingRow adds one Pricing row whose barcode is in Product Master, so it is costed by an
// identity match. The demo rows carry only a name, and a name guess no longer prices a row.
func seedScopePricingRow(t *testing.T, bq *bigquery.Client) {
	t.Helper()
	for _, it := range bq.GetProductMasterItems(scopeTestTenant) {
		if it.Barcode == "" || it.UnitPriceInclVAT <= 0 {
			continue
		}
		err := bq.SetTenantWorkbookAnalytics(context.Background(), scopeTestTenant, bigquery.TenantWorkbookAnalytics{
			PricingItems: []domain.PricingComplianceItem{{
				TenantID: scopeTestTenant, Barcode: it.Barcode, SKUName: it.OfficialName, RetailerChain: "fathalla",
				StoreName: "فتح الله سموحة", ActualPrice: it.UnitPriceInclVAT, TransactionDate: "2026-09-10",
			}},
		})
		if err != nil {
			t.Fatal(err)
		}
		return
	}
	t.Fatal("Product Master has no priced item with a barcode")
}

func newScopeTestRoutes(t *testing.T) ([]scopedRoute, *middleware.AuthMiddleware) {
	t.Helper()
	bq := bigquery.NewClient("test-project", "test-dataset", true)
	seedScopePricingRow(t, bq)
	fs := firestore.NewClient("", true)
	proc := ingestion.NewProcessor(gemini.NewAgent("", "gemini-2.5-flash", true), bq, fs).WithArchiveDir(t.TempDir())

	analytics := NewAnalyticsHandler(bq)
	upload := NewUploadHandler(proc)
	chainDiscount := NewChainDiscountHandler(fs, fs, bq).WithKnownChains(bq)
	oos := NewOOSHandler(fs).WithBigQueryRepo(bq)
	store := NewStoreHandler(fs)
	audit := NewAuditHandler(fs)
	tm := NewTradeMarketingHandler(fs, fs).WithSalesSource(bq)
	competitor := NewCompetitorHandler(fs, fs)
	unitIndex := NewUnitIndexHandler(bq, fs, fs, fs)
	suggestions := NewCompetitorSuggestionsHandler(fs, fs, bq, nil)
	dq := NewDataQualityHandler(nil, fs)
	registry := NewCustomerRegistryHandler(proc, fs)
	productMatch := NewProductMatchHandler(matcher.NewQueue(&matcher.MemoryStore{}), bq)
	assist := NewSellInAssistHandler(sellinassist.New("", "", true))
	qa := NewArabicQAHandler(arabicqa.New(bq, "", "", true).WithChatStore(fs))
	aiUsage := NewAIUsageHandler(fs, AIUsageConfig{})
	admin := NewAdminHandler(fs)
	portal := NewPortalHandler(fs)
	authMW := middleware.NewAuthMiddleware("scope-test-secret", false)
	auth := NewAuthHandler(fs, authMW)
	ok := func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusOK) }

	// A target outside the KAM's chain, so the breakdown route proves it refuses other chains.
	targetID := "missing-target"
	if sum, err := bq.GetTargetsSummary(context.Background(), scopeTestTenant, "sell_out", "", 0); err == nil && sum != nil {
		for _, tr := range sum.Items {
			if !sameChain(tr.RetailerChain, scopeTestChain) && tr.RetailerChain != "" {
				targetID = tr.ID
				break
			}
		}
	}

	S, D, P := expectScoped, expectDenied, expectPublic
	return []scopedRoute{
		{"/livez", "/livez", ok, P, P, ""},
		{"/api/v1/health", "/api/v1/health", ok, P, P, ""},
		{"/readyz", "/readyz", ok, P, P, ""},
		{"/healthz", "/healthz", ok, P, P, ""},
		{"/api/v1/version", "/api/v1/version", Version, P, P, ""},
		{"/", "/", ok, P, P, ""},
		{"/api/v1/portal/{slug}/meta", "/api/v1/portal/adeco/meta", portal.HandleGetPortalMeta, P, P, ""},
		{"/api/v1/me", "/api/v1/me", auth.HandleMe, S, S, ""},
		{"/api/v1/admin/ai-usage", "/api/v1/admin/ai-usage", aiUsage.HandleGetAIUsage, D, D, ""},
		{"/api/v1/admin/tenants", "/api/v1/admin/tenants", admin.HandleListTenants, D, D, ""},
		{"/api/v1/admin/chains", "/api/v1/admin/chains", admin.HandleListChains, S, S, ""},
		{"/api/v1/ingest/archive", "/api/v1/ingest/archive", upload.HandleListArchive, S, D, ""},
		{"/api/v1/ingest/archive/download", "/api/v1/ingest/archive/download?id=x", upload.HandleDownloadArchivedFile, D, D, ""},
		{"/api/v1/ingest/archive/{id}/download", "/api/v1/ingest/archive/x/download", upload.HandleDownloadArchivedFile, D, D, ""},
		{"/api/v1/product-master", "/api/v1/product-master", analytics.HandleGetProductMaster, S, S, ""},
		{"/api/v1/product-master/chain-discounts", "/api/v1/product-master/chain-discounts", chainDiscount.HandleGet, D, D, ""},
		{"/api/v1/product-master/chains", "/api/v1/product-master/chains", chainDiscount.HandleListChains, S, S, ""},
		{"/api/v1/analytics/executive-summary", "/api/v1/analytics/executive-summary?period=YTD", analytics.HandleExecutiveSummary, S, S, ""},
		{"/api/v1/analytics/executive", "/api/v1/analytics/executive?period=YTD", analytics.HandleExecutiveSummary, S, S, ""},
		{"/api/v1/analytics/records", "/api/v1/analytics/records?limit=500", analytics.HandleRecords, S, S, "records"},
		{"/api/v1/analytics/records/export", "/api/v1/analytics/records/export", analytics.HandleRecordsExport, S, S, ""},
		{"/api/v1/analytics/sell-in-records", "/api/v1/analytics/sell-in-records?limit=1000", analytics.HandleSellInRecords, S, S, ""},
		{"/api/v1/analytics/sell-in-monthly", "/api/v1/analytics/sell-in-monthly", analytics.HandleSellInMonthly, S, S, ""},
		{"/api/v1/analytics/competitive-monthly", "/api/v1/analytics/competitive-monthly?year=2026", analytics.HandleCompetitiveMonthly, S, S, ""},
		{"/api/v1/analytics/competitive-unit-index", "/api/v1/analytics/competitive-unit-index?month=0", unitIndex.HandleIndex, S, S, "result.quality.branches"},
		{"/api/v1/analytics/competitive-unit-index/sku/{barcode}", "/api/v1/analytics/competitive-unit-index/sku/6223000232514", unitIndex.HandleSKU, S, S, "detail.branches"},
		{"/api/v1/analytics/sell-in-returns", "/api/v1/analytics/sell-in-returns", analytics.HandleSellInReturns, S, S, ""},
		{"/api/v1/analytics/targets", "/api/v1/analytics/targets", analytics.HandleTargets, S, S, ""},
		{"/api/v1/sellout/targets/{id}/breakdown", "/api/v1/sellout/targets/" + targetID + "/breakdown", analytics.HandleTargetBreakdown, S, S, ""},
		{"/api/v1/sellout/share-target/baseline", "/api/v1/sellout/share-target/baseline?year=2026", analytics.HandleShareTargetBaseline, S, S, ""},
		{"/api/v1/analytics/store-matrix", "/api/v1/analytics/store-matrix", analytics.HandleStoreMatrix, S, S, "stores"},
		{"/api/v1/analytics/store-matrix/matched-months", "/api/v1/analytics/store-matrix/matched-months?year=2026&comp_year=2025", analytics.HandleStoreMatrixMatchedMonths, S, S, ""},
		{"/api/v1/analytics/pricing-compliance", "/api/v1/analytics/pricing-compliance?limit=500", analytics.HandlePricingCompliance, S, S, "items"},
		{"/api/v1/analytics/cpfr", "/api/v1/analytics/cpfr", analytics.HandleCPFRDashboard, S, S, ""},
		{"/api/v1/analytics/aggregates", "/api/v1/analytics/aggregates", analytics.HandleGetAnalyticsAggregates, S, D, ""},
		{"/api/v1/data-quality/issues", "/api/v1/data-quality/issues", dq.HandleListIssues, D, D, ""},
		{"/api/v1/data-quality/summary", "/api/v1/data-quality/summary", dq.HandleSummary, D, D, ""},
		{"/api/v1/customers/registry", "/api/v1/customers/registry", registry.HandleList, D, D, ""},
		{"/api/v1/product-match/review", "/api/v1/product-match/review", productMatch.HandleListReview, D, D, ""},
		{"/api/v1/product-match/metrics", "/api/v1/product-match/metrics", productMatch.HandleMetrics, D, D, ""},
		{"/api/v1/sell-in/years", "/api/v1/sell-in/years", registry.HandleYears, S, S, ""},
		{"/api/v1/sell-out/months", "/api/v1/sell-out/months?year=2026", registry.HandleMonths, S, S, ""},
		{"/api/v1/sell-in/assist/suggestions", "/api/v1/sell-in/assist/suggestions", assist.HandleList, D, D, ""},
		{"/api/v1/sell-in/assist/metrics", "/api/v1/sell-in/assist/metrics", assist.HandleMetrics, D, D, ""},
		{"/api/v1/analytics/ask/capabilities", "/api/v1/analytics/ask/capabilities", qa.HandleCapabilities, S, S, ""},
		{"/api/v1/analytics/oos-chat/tools", "/api/v1/analytics/oos-chat/tools", qa.HandleOOSChatTools, S, S, ""},
		{"/api/v1/analytics/oos-chat/quota", "/api/v1/analytics/oos-chat/quota", qa.HandleOOSChatQuota, S, S, ""},
		{"/api/v1/analytics/oos-chat/reports", "/api/v1/analytics/oos-chat/reports", qa.HandleListSavedReports, D, D, ""},
		{"/api/v1/analytics/oos-chat/reports/{id}", "/api/v1/analytics/oos-chat/reports/r1", qa.HandleGetSavedReport, D, D, ""},
		{"/api/v1/analytics/oos-monitor", "/api/v1/analytics/oos-monitor", oos.HandleOOSMonitor, S, S, "alerts"},
		{"/api/v1/stores", "/api/v1/stores", store.HandleGetStores, S, S, "stores"},
		{"/api/v1/tenants", "/api/v1/tenants", store.HandleGetTenants, S, S, ""},
		{"/api/v1/batches", "/api/v1/batches", store.HandleGetBatches, S, D, ""},
		{"/api/v1/audit/logs", "/api/v1/audit/logs", audit.HandleGetAuditLogs, D, D, ""},
		{"/api/v1/trade-marketing/expenses", "/api/v1/trade-marketing/expenses", tm.HandleListExpenses, S, S, ""},
		{"/api/v1/trade-marketing/roi", "/api/v1/trade-marketing/roi?year=2026", tm.HandleGetROI, S, S, ""},
		{"/api/v1/competitors/custom-skus", "/api/v1/competitors/custom-skus", competitor.HandleListCustomSkus, S, S, ""},
		{"/api/v1/competitors/mappings", "/api/v1/competitors/mappings", competitor.HandleListCompetitorMappings, S, S, ""},
		{"/api/v1/competitors/pack-overrides", "/api/v1/competitors/pack-overrides", unitIndex.HandleListPackOverrides, S, S, ""},
		{"/api/v1/competitors/suggestions", "/api/v1/competitors/suggestions", suggestions.HandleListSuggestions, S, S, ""},
	}, authMW
}

// widenAttempt adds every query param / header a client could use to try to see more.
func widenAttempt(path string) string {
	u, _ := url.Parse(path)
	q := u.Query()
	q.Set("chain", "fathalla")
	q.Set("region", "الدلتا والبحيرة")
	q.Set("tenant_id", "tenant-pepsi")
	q.Set("tenant", "tenant-pepsi")
	u.RawQuery = q.Encode()
	return u.String()
}

func TestEveryGETRouteIsInTheScopeTable(t *testing.T) {
	src, err := os.ReadFile("../../cmd/server/main.go")
	if err != nil {
		t.Fatalf("read main.go: %v", err)
	}
	routes, _ := newScopeTestRoutes(t)
	inTable := map[string]bool{}
	for _, r := range routes {
		inTable[r.pattern] = true
	}
	re := regexp.MustCompile(`mux\.HandleFunc\("GET ([^"]+)"`)
	var missing []string
	for _, m := range re.FindAllStringSubmatch(string(src), -1) {
		if !inTable[m[1]] {
			missing = append(missing, m[1])
		}
	}
	sort.Strings(missing)
	if len(missing) > 0 {
		t.Fatalf("GET routes missing from the role-scope table (add them to newScopeTestRoutes): %v", missing)
	}
}

func TestScopedRolesOnEveryGETRoute(t *testing.T) {
	routes, authMW := newScopeTestRoutes(t)
	roles := []struct {
		name   string
		claims domain.UserClaims
		expect func(scopedRoute) routeExpect
	}{
		{"chain_kam", domain.UserClaims{UserID: "user-adeco-kam-carrefour", TenantID: scopeTestTenant, Email: "kam.carrefour@adeco-retail.com",
			Role: domain.RoleChainKAM, AssignedChain: scopeTestChain}, func(r scopedRoute) routeExpect { return r.kam }},
		{"field_supervisor", domain.UserClaims{UserID: "user-adeco-supervisor-alex", TenantID: scopeTestTenant, Email: "supervisor.alex@adeco-retail.com",
			Role: domain.RoleFieldSupervisor, AssignedRegion: scopeTestRegion}, func(r scopedRoute) routeExpect { return r.sup }},
	}
	for _, role := range roles {
		token, err := authMW.GenerateToken(role.claims, time.Hour)
		if err != nil {
			t.Fatal(err)
		}
		for _, rt := range routes {
			for _, widen := range []bool{false, true} {
				path := rt.path
				if widen {
					path = widenAttempt(path)
				}
				name := fmt.Sprintf("%s %s widen=%v", role.name, rt.pattern, widen)
				t.Run(name, func(t *testing.T) {
					rec := serveScoped(authMW, rt, path, token, widen)
					checkScopedResponse(t, rt, role.expect(rt), role.claims, rec)
				})
			}
		}
	}
}

func serveScoped(authMW *middleware.AuthMiddleware, rt scopedRoute, path, token string, widen bool) *httptest.ResponseRecorder {
	mux := http.NewServeMux()
	mux.HandleFunc("GET "+rt.pattern, rt.handler)
	req := httptest.NewRequest(http.MethodGet, path, nil)
	req.Header.Set("Authorization", "Bearer "+token)
	if widen {
		// Simulation headers are honoured only for super admins; they must not widen a scoped role.
		req.Header.Set("X-Simulated-Role", string(domain.RoleSuperAdmin))
		req.Header.Set("X-Assigned-Chain", "fathalla")
		req.Header.Set("X-Assigned-Region", "الدلتا والبحيرة")
		req.Header.Set("X-Tenant-ID", "tenant-pepsi")
	}
	rec := httptest.NewRecorder()
	authMW.Handler(mux).ServeHTTP(rec, req)
	return rec
}

func checkScopedResponse(t *testing.T, rt scopedRoute, expect routeExpect, claims domain.UserClaims, rec *httptest.ResponseRecorder) {
	t.Helper()
	if rec.Code >= 500 && rec.Code != http.StatusNotImplemented && rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("status %d: %s", rec.Code, truncateBody(rec.Body.String()))
	}
	switch expect {
	case expectPublic:
		return
	case expectDenied:
		if rec.Code != http.StatusForbidden && rec.Code != http.StatusUnauthorized {
			t.Fatalf("want 403, got %d: %s", rec.Code, truncateBody(rec.Body.String()))
		}
		return
	}
	if rec.Code != http.StatusOK {
		return
	}
	if strings.HasPrefix(rec.Header().Get("Content-Type"), "text/csv") {
		checkScopedCSV(t, claims, rec.Body.String())
		return
	}
	var body interface{}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		return
	}
	var leaks []string
	walkJSON(body, "", func(path, key string, v interface{}) {
		if costKeys[key] && !zeroJSON(v) {
			leaks = append(leaks, fmt.Sprintf("cost %s=%v", path, v))
		}
		if claims.AssignedChain != "" && chainKeys[key] {
			for _, c := range jsonStrings(v) {
				if c != "" && !sameChain(c, claims.AssignedChain) && domain.CanonicalChainKey(c) != "" {
					leaks = append(leaks, fmt.Sprintf("chain %s=%q", path, c))
				}
			}
		}
		if (key == "tenant_id" || key == "id") && strings.Contains(fmt.Sprint(v), "pepsi") {
			leaks = append(leaks, fmt.Sprintf("tenant %s=%v", path, v))
		}
	})
	if claims.AssignedRegion != "" && rt.regionRows != "" {
		memo := regionMemo{}
		for _, row := range jsonRows(body, rt.regionRows) {
			name, _ := row["store_name"].(string)
			if name == "" {
				name, _ = row["branch_name"].(string)
			}
			id, _ := row["store_id"].(string)
			if name == "" && id == "" {
				continue
			}
			if reg := memo.sellOut(id, name); reg != claims.AssignedRegion {
				leaks = append(leaks, fmt.Sprintf("region %s row %q/%q is in %q", rt.regionRows, id, name, reg))
			}
		}
	}
	if rt.pattern == "/api/v1/analytics/sell-in-records" && claims.AssignedRegion != "" {
		var resp struct {
			Records []domain.SellInRecord `json:"records"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &resp)
		for _, r := range resp.Records {
			if reg := bigquery.SellInRecordRegion(r); reg != claims.AssignedRegion {
				leaks = append(leaks, fmt.Sprintf("sell-in row %s/%s is in %q", r.CustomerBranchCode, r.CustomerName, reg))
			}
		}
	}
	if len(leaks) > 0 {
		if len(leaks) > 10 {
			leaks = append(leaks[:10], fmt.Sprintf("... %d more", len(leaks)-10))
		}
		t.Fatalf("scope leaks:\n  %s", strings.Join(leaks, "\n  "))
	}
}

// checkScopedCSV checks the Sell-Out export: chain is column 1, store id/name columns 2-3 and the
// cost columns 14-17 must stay blank for roles without cost access.
func checkScopedCSV(t *testing.T, claims domain.UserClaims, body string) {
	t.Helper()
	rows, err := csv.NewReader(strings.NewReader(strings.TrimPrefix(body, "\uFEFF"))).ReadAll()
	if err != nil {
		t.Fatalf("export is not CSV: %v", err)
	}
	if len(rows) < 2 {
		t.Fatalf("export has no data rows; the scope checks would pass vacuously")
	}
	memo := regionMemo{}
	var leaks []string
	for _, row := range rows[1:] {
		if claims.AssignedChain != "" && !sameChain(row[1], claims.AssignedChain) {
			leaks = append(leaks, fmt.Sprintf("chain %q", row[1]))
		}
		if claims.AssignedRegion != "" {
			if reg := memo.sellOut(row[2], row[3]); reg != claims.AssignedRegion {
				leaks = append(leaks, fmt.Sprintf("region row %q/%q is in %q", row[2], row[3], reg))
			}
		}
		if !canSeeCost(claims.Role) {
			for _, c := range row[14:18] {
				if c != "" {
					leaks = append(leaks, fmt.Sprintf("cost column %q in row %v", c, row[:4]))
					break
				}
			}
		}
	}
	if len(leaks) > 0 {
		if len(leaks) > 10 {
			leaks = append(leaks[:10], fmt.Sprintf("... %d more", len(leaks)-10))
		}
		t.Fatalf("scope leaks:\n  %s", strings.Join(leaks, "\n  "))
	}
}

func walkJSON(v interface{}, path string, visit func(path, key string, v interface{})) {
	switch x := v.(type) {
	case map[string]interface{}:
		for k, child := range x {
			p := path + "." + k
			visit(p, k, child)
			walkJSON(child, p, visit)
		}
	case []interface{}:
		for i, child := range x {
			walkJSON(child, fmt.Sprintf("%s[%d]", path, i), visit)
		}
	}
}

func zeroJSON(v interface{}) bool {
	switch x := v.(type) {
	case nil:
		return true
	case float64:
		return x == 0
	case bool:
		return !x
	case string:
		return x == ""
	}
	return false
}

func jsonStrings(v interface{}) []string {
	switch x := v.(type) {
	case string:
		return []string{x}
	case []interface{}:
		out := make([]string, 0, len(x))
		for _, e := range x {
			if s, ok := e.(string); ok {
				out = append(out, s)
			}
		}
		return out
	}
	return nil
}

func jsonRows(body interface{}, dotted string) []map[string]interface{} {
	cur := body
	for _, part := range strings.Split(dotted, ".") {
		m, ok := cur.(map[string]interface{})
		if !ok {
			return nil
		}
		cur = m[part]
	}
	arr, _ := cur.([]interface{})
	out := make([]map[string]interface{}, 0, len(arr))
	for _, e := range arr {
		if m, ok := e.(map[string]interface{}); ok {
			out = append(out, m)
		}
	}
	return out
}

func truncateBody(s string) string {
	if len(s) > 300 {
		return s[:300] + "..."
	}
	return s
}

// The table only proves something if the same routes show an unscoped cost role other chains and
// cost data; otherwise the leak checks above would pass vacuously.
func TestScopeTableSeesOtherChainsAndCostForVendorAdmin(t *testing.T) {
	routes, authMW := newScopeTestRoutes(t)
	token, _ := authMW.GenerateToken(domain.UserClaims{UserID: "user-adeco-admin", TenantID: scopeTestTenant, Role: domain.RoleVendorAdmin}, time.Hour)
	costSeen := map[string]bool{}
	otherChains := map[string]bool{}
	for _, rt := range routes {
		if rt.kam != expectScoped {
			continue
		}
		rec := serveScoped(authMW, rt, rt.path, token, false)
		if rec.Code != http.StatusOK {
			continue
		}
		var body interface{}
		if json.Unmarshal(rec.Body.Bytes(), &body) != nil {
			continue
		}
		walkJSON(body, "", func(path, key string, v interface{}) {
			if costKeys[key] && !zeroJSON(v) {
				costSeen[rt.pattern] = true
			}
			if chainKeys[key] {
				for _, c := range jsonStrings(v) {
					if k := domain.CanonicalChainKey(c); k != "" && !sameChain(c, scopeTestChain) {
						otherChains[k] = true
					}
				}
			}
		})
	}
	if len(otherChains) == 0 {
		t.Fatal("fixture must expose chains other than carrefour to vendor_admin")
	}
	for _, want := range []string{"/api/v1/product-master", "/api/v1/analytics/pricing-compliance"} {
		if !costSeen[want] {
			t.Errorf("fixture must expose cost fields on %s to vendor_admin (saw cost on %v)", want, costSeen)
		}
	}
}
