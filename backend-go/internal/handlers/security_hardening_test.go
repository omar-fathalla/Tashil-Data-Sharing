package handlers

import (
	"bytes"
	"context"
	"encoding/csv"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

func withTestClaims(r *http.Request, c *domain.UserClaims) *http.Request {
	return r.WithContext(context.WithValue(r.Context(), middleware.UserClaimsContextKey, c))
}

var testSuperClaims = &domain.UserClaims{UserID: "user-super-admin", TenantID: "system", Email: "admin@tashil.com", Role: domain.RoleSuperAdmin}

func TestCreateTenantRejectsBadSlugsAndShortPasswords(t *testing.T) {
	h := NewAdminHandler(firestore.NewClient("", true))
	cases := []struct {
		name string
		req  domain.CreateTenantRequest
	}{
		{"uppercase/space", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "Bad Slug"}},
		{"too short", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "ab"}},
		{"too long", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: strings.Repeat("a", 33)}},
		{"underscore", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "acme_co"}},
		{"reserved page slug", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "pricing"}},
		{"reserved admin", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "admin"}},
		{"reserved api", domain.CreateTenantRequest{DisplayName: "X", AdminEmail: "a@x.com", Slug: "api"}},
		{"derived reserved", domain.CreateTenantRequest{DisplayName: "Portal", AdminEmail: "a@x.com"}},
		{"short password", domain.CreateTenantRequest{DisplayName: "Acme", AdminEmail: "a@acme.com", Slug: "acme", AdminPassword: "1234567"}},
	}
	for _, tc := range cases {
		body, _ := json.Marshal(tc.req)
		rec := httptest.NewRecorder()
		h.HandleCreateTenant(rec, withTestClaims(httptest.NewRequest(http.MethodPost, "/api/v1/admin/tenants", bytes.NewReader(body)), testSuperClaims))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s: want 400, got %d %s", tc.name, rec.Code, rec.Body.String())
		}
	}

	body, _ := json.Marshal(domain.CreateTenantRequest{DisplayName: "Acme", AdminEmail: "a@acme.com", Slug: "acme-eg", AdminPassword: "12345678"})
	rec := httptest.NewRecorder()
	h.WithPublicBaseURL("https://example.test/")
	h.HandleCreateTenant(rec, withTestClaims(httptest.NewRequest(http.MethodPost, "/api/v1/admin/tenants", bytes.NewReader(body)), testSuperClaims))
	if rec.Code != http.StatusCreated {
		t.Fatalf("valid tenant: want 201, got %d %s", rec.Code, rec.Body.String())
	}
	var resp domain.CreateTenantResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &resp)
	if resp.PortalURL != "https://example.test/portal/acme-eg" || resp.Tenant.PortalURL != resp.PortalURL {
		t.Errorf("portal URL must come from PUBLIC_BASE_URL, got %q / %q", resp.PortalURL, resp.Tenant.PortalURL)
	}
}

func TestResetTenantPasswordRequiresEightCharacters(t *testing.T) {
	h := NewAdminHandler(firestore.NewClient("", true))
	do := func(pw string) int {
		body, _ := json.Marshal(domain.AdminResetPasswordRequest{NewPassword: pw})
		req := httptest.NewRequest(http.MethodPost, "/api/v1/admin/tenants/adeco/reset-password", bytes.NewReader(body))
		req.SetPathValue("id", "adeco")
		rec := httptest.NewRecorder()
		h.HandleResetTenantPassword(rec, withTestClaims(req, testSuperClaims))
		return rec.Code
	}
	if code := do("short"); code != http.StatusBadRequest {
		t.Fatalf("short password: want 400, got %d", code)
	}
	if code := do("long-enough-1"); code != http.StatusOK {
		t.Fatalf("valid password: want 200, got %d", code)
	}
	if code := do(""); code != http.StatusOK {
		t.Fatalf("generated password: want 200, got %d", code)
	}
}

func TestUpdateMeChangesNameOnly(t *testing.T) {
	fs := firestore.NewClient("", true)
	h := NewAuthHandler(fs, middleware.NewAuthMiddleware("secret", false))
	user, err := fs.GetUserByEmail(context.Background(), "adeco", "kam.carrefour@adeco-retail.com")
	if err != nil {
		t.Fatal(err)
	}
	claims := &domain.UserClaims{UserID: user.UserID, TenantID: user.TenantID, Email: user.Email, Role: user.Role, AssignedChain: user.AssignedChain}
	put := func(body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPut, "/api/v1/me", strings.NewReader(body))
		req = req.WithContext(context.WithValue(req.Context(), middleware.VerifiedClaimsContextKey, claims))
		rec := httptest.NewRecorder()
		h.HandleUpdateMe(rec, req)
		return rec
	}
	if rec := put(`{"full_name":" "}`); rec.Code != http.StatusBadRequest {
		t.Fatalf("blank name: want 400, got %d", rec.Code)
	}
	rec := put(`{"full_name":"  سارة   حسني  ", "email":"evil@x.com", "role":"super_admin", "assigned_chain":"fathalla"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("want 200, got %d %s", rec.Code, rec.Body.String())
	}
	got, _ := fs.GetUserByID(context.Background(), user.UserID)
	if got.FullName != "سارة حسني" {
		t.Errorf("name not saved/normalized: %q", got.FullName)
	}
	if got.Email != user.Email || got.Role != user.Role || got.AssignedChain != user.AssignedChain {
		t.Errorf("PUT /me must not change email/role/chain: %+v", got)
	}
	noClaims := httptest.NewRecorder()
	h.HandleUpdateMe(noClaims, httptest.NewRequest(http.MethodPut, "/api/v1/me", strings.NewReader(`{"full_name":"x y"}`)))
	if noClaims.Code != http.StatusUnauthorized {
		t.Fatalf("no claims: want 401, got %d", noClaims.Code)
	}
}

func TestPasswordChangeRevokesOlderTokens(t *testing.T) {
	fs := firestore.NewClient("", true)
	authMW := middleware.NewAuthMiddleware("secret", false).WithPasswordChangedLookup(func(id string) (time.Time, bool) {
		u, err := fs.GetUserByID(context.Background(), id)
		if err != nil {
			return time.Time{}, false
		}
		return u.PasswordChangedAt, true
	})
	h := NewAuthHandler(fs, authMW)
	user, err := fs.GetUserByEmail(context.Background(), "adeco", "nsm@adeco-retail.com")
	if err != nil {
		t.Fatal(err)
	}
	oldToken, _ := authMW.GenerateToken(tokenClaimsFor(user), time.Hour)

	protected := authMW.Handler(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/v1/auth/change-password" {
			h.HandleChangePassword(w, r)
			return
		}
		w.WriteHeader(http.StatusOK)
	}))
	call := func(method, path, token, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		protected.ServeHTTP(rec, req)
		return rec
	}
	if rec := call(http.MethodGet, "/api/v1/me", oldToken, ""); rec.Code != http.StatusOK {
		t.Fatalf("token before any change must work, got %d", rec.Code)
	}

	rec := call(http.MethodPost, "/api/v1/auth/change-password", oldToken,
		`{"old_password":"`+testAdecoRolePassword+`","new_password":"brand-new-pass-1"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("change password: %d %s", rec.Code, rec.Body.String())
	}
	var resp domain.ChangePasswordResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &resp)
	if resp.Token == "" {
		t.Fatal("change password must return a fresh token")
	}
	if rec := call(http.MethodGet, "/api/v1/me", oldToken, ""); rec.Code != http.StatusUnauthorized {
		t.Fatalf("token issued before the change must be rejected, got %d", rec.Code)
	}
	if rec := call(http.MethodGet, "/api/v1/me", resp.Token, ""); rec.Code != http.StatusOK {
		t.Fatalf("fresh token must work, got %d", rec.Code)
	}

	// An admin reset also revokes the fresh token.
	time.Sleep(2 * time.Millisecond)
	if err := fs.UpdateUserPassword(context.Background(), user.UserID, "x"); err != nil {
		t.Fatal(err)
	}
	if rec := call(http.MethodGet, "/api/v1/me", resp.Token, ""); rec.Code != http.StatusUnauthorized {
		t.Fatalf("token must be rejected after a reset, got %d", rec.Code)
	}
}

func TestAuditLogsReadRestrictedAndClientEntriesTagged(t *testing.T) {
	fs := firestore.NewClient("", true)
	h := NewAuditHandler(fs)
	for role, want := range map[domain.UserRole]int{
		domain.RoleSuperAdmin:           http.StatusOK,
		domain.RoleVendorAdmin:          http.StatusOK,
		domain.RoleNationalSalesManager: http.StatusForbidden,
		domain.RoleExecutive:            http.StatusForbidden,
		domain.RoleChainKAM:             http.StatusForbidden,
		domain.RoleFieldSupervisor:      http.StatusForbidden,
		domain.RoleAnalyst:              http.StatusForbidden,
	} {
		rec := httptest.NewRecorder()
		h.HandleGetAuditLogs(rec, withTestClaims(httptest.NewRequest(http.MethodGet, "/api/v1/audit/logs", nil),
			&domain.UserClaims{UserID: "u", TenantID: "tenant-adeco", Role: role}))
		if rec.Code != want {
			t.Errorf("%s: want %d, got %d", role, want, rec.Code)
		}
	}

	// A super admin simulating vendor_admin is still judged by the token's role, and a KAM cannot
	// read by simulating anything (headers are only honoured for super admins).
	req := httptest.NewRequest(http.MethodGet, "/api/v1/audit/logs", nil)
	ctx := context.WithValue(req.Context(), middleware.UserClaimsContextKey, &domain.UserClaims{UserID: "k", TenantID: "tenant-adeco", Role: domain.RoleVendorAdmin})
	ctx = context.WithValue(ctx, middleware.VerifiedClaimsContextKey, &domain.UserClaims{UserID: "k", TenantID: "tenant-adeco", Role: domain.RoleChainKAM})
	rec := httptest.NewRecorder()
	h.HandleGetAuditLogs(rec, req.WithContext(ctx))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("verified KAM must be refused regardless of effective role, got %d", rec.Code)
	}

	rec = httptest.NewRecorder()
	h.HandleCreateAuditLog(rec, withTestClaims(httptest.NewRequest(http.MethodPost, "/api/v1/audit/logs", strings.NewReader(`{"action":"EXPORT_EXCEL","source":"server"}`)),
		&domain.UserClaims{UserID: "u", TenantID: "tenant-adeco", Role: domain.RoleChainKAM, Email: "k@x.com"}))
	if rec.Code != http.StatusCreated {
		t.Fatalf("create: %d", rec.Code)
	}
	var entry domain.AuditLogEntry
	_ = json.Unmarshal(rec.Body.Bytes(), &entry)
	if entry.Source != domain.AuditSourceClient {
		t.Fatalf("client-posted entry must have source=client, got %q", entry.Source)
	}
}

func TestArchiveDownloadRequiresIngestRole(t *testing.T) {
	h := &UploadHandler{}
	for role, want := range map[domain.UserRole]int{
		domain.RoleChainKAM:             http.StatusForbidden,
		domain.RoleFieldSupervisor:      http.StatusForbidden,
		domain.RoleNationalSalesManager: http.StatusForbidden,
		domain.RoleExecutive:            http.StatusForbidden,
		domain.RoleAnalyst:              http.StatusForbidden,
	} {
		rec := httptest.NewRecorder()
		h.HandleDownloadArchivedFile(rec, withTestClaims(httptest.NewRequest(http.MethodGet, "/api/v1/ingest/archive/download?id=x", nil),
			&domain.UserClaims{UserID: "u", TenantID: "tenant-adeco", Role: role}))
		if rec.Code != want {
			t.Errorf("%s: want %d, got %d", role, want, rec.Code)
		}
	}
}

func TestLoadDefaultExcelIgnoresClientPath(t *testing.T) {
	prev := DefaultAdcoWorkbookPath
	DefaultAdcoWorkbookPath = t.TempDir() + "/missing.xlsx"
	t.Cleanup(func() { DefaultAdcoWorkbookPath = prev })
	h := &UploadHandler{}
	body := `{"path":"/etc/passwd","chain":"fathalla"}`
	rec := httptest.NewRecorder()
	h.HandleLoadLocalExcel(rec, withTestClaims(httptest.NewRequest(http.MethodPost, "/api/v1/ingest/load-default-excel", strings.NewReader(body)),
		&domain.UserClaims{UserID: "u", TenantID: "tenant-adeco", Role: domain.RoleVendorAdmin}))
	// The bundled workbook is absent in tests, so the handler must report it missing rather than read
	// (or echo) the client path.
	if rec.Code != http.StatusNotFound {
		t.Fatalf("want 404 for the missing seed workbook, got %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), "passwd") || strings.Contains(rec.Body.String(), "/etc") {
		t.Fatalf("response must not mention the client path: %s", rec.Body.String())
	}
}

func TestRecordsExportBlanksCostForNonCostRoles(t *testing.T) {
	handler, bqClient := setupTestAnalyticsHandler()
	tenantID := "tenant-records-export-cost-test"
	if err := bqClient.InsertSellOutFacts(context.Background(), []domain.SellOutFact{{
		RecordID: "x1", TenantID: tenantID, RetailerChain: "fathalla", StoreID: "fat_001", StoreName: "فرع 1",
		ItemCode: "A1", SKUName: "صنف أ", QuantitySold: 10, NetRevenue: 1200, TransactionDate: "2026-10-31",
		FactoryUnitCost: 90, TotalFactoryCost: 900, RetailerGrossProfit: 300, RetailerMarginPct: 25,
	}}); err != nil {
		t.Fatal(err)
	}
	costColumns := func(role domain.UserRole) []string {
		rec := httptest.NewRecorder()
		handler.HandleRecordsExport(rec, authenticatedRequestAs(http.MethodGet, "/api/v1/analytics/records/export", tenantID, role))
		if rec.Code != http.StatusOK {
			t.Fatalf("%s: status %d: %s", role, rec.Code, rec.Body.String())
		}
		rows, err := csv.NewReader(strings.NewReader(strings.TrimPrefix(rec.Body.String(), "\uFEFF"))).ReadAll()
		if err != nil || len(rows) != 2 {
			t.Fatalf("%s: rows=%v err=%v", role, rows, err)
		}
		return rows[1][14:18]
	}
	if cols := costColumns(domain.RoleVendorAdmin); cols[0] == "" || cols[1] == "" {
		t.Fatalf("vendor_admin must see cost columns, got %q", cols)
	}
	for _, role := range []domain.UserRole{domain.RoleAnalyst, domain.RoleSalesUser} {
		if cols := costColumns(role); strings.Join(cols, "") != "" {
			t.Fatalf("%s must not see cost columns, got %q", role, cols)
		}
	}
}
