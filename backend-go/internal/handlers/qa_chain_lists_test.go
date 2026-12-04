package handlers

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

func TestChainListsHideQATestChainsForAdeco(t *testing.T) {
	fs := firestore.NewClient("test-db", true)
	ctx := context.Background()
	for _, c := range []domain.RetailChain{
		{TenantID: "tenant-adeco", Code: "qatest", DisplayName: "QA Test"},
		{TenantID: "tenant-adeco", Code: "kazyon_qa_list", DisplayName: "كازيون"},
		{TenantID: "tenant-pepsi", Code: "qatest", DisplayName: "QA Test"},
	} {
		c := c
		// The mock client persists chains under /tmp: tolerate a leftover and remove ours so later
		// tests in the package do not see them.
		if err := fs.CreateRetailChain(ctx, &c); err != nil && !errors.Is(err, firestore.ErrRetailChainExists) {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = fs.DeleteRetailChainByTenant(ctx, c.TenantID, c.Code) })
	}
	h := NewAdminHandler(fs).WithReferencedChains(func(string) []string { return []string{"qa_test", "zahran_qa_list"} })
	for _, path := range []string{"/admin/chains", "/admin/chains?include_referenced=1"} {
		w := httptest.NewRecorder()
		h.HandleListChains(w, chainReq(http.MethodGet, path, "", adminClaims(), "tenant-adeco"))
		body := w.Body.String()
		if w.Code != 200 || strings.Contains(body, "QA Test") || strings.Contains(body, `"qa_test"`) || !strings.Contains(body, "kazyon_qa_list") {
			t.Fatalf("%s: QA chains must be hidden, real ones kept: %d %s", path, w.Code, body)
		}
	}
	pepsi := &domain.UserClaims{UserID: "u-p", TenantID: "tenant-pepsi", Email: "admin@pepsi.test", Role: domain.RoleVendorAdmin}
	w := httptest.NewRecorder()
	h.HandleListChains(w, chainReq(http.MethodGet, "/admin/chains", "", pepsi, "tenant-pepsi"))
	if !strings.Contains(w.Body.String(), "QA Test") {
		t.Fatalf("other tenants keep their chains: %s", w.Body.String())
	}

	app := &blockingApplier{release: make(chan struct{})}
	defer close(app.release)
	lister := &stubKnownChains{chains: []domain.KnownChain{
		{Key: "qa test", Name: "qa test", DisplayName: "QA Test"},
		{Key: "fathalla", Name: "fathalla", DisplayName: "أسواق فتح الله"},
	}}
	mux := cdMux(NewChainDiscountHandler(fs, fs, app).WithKnownChains(lister))
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	rec, out := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chains", nil)
	rows, _ := out["chains"].([]interface{})
	if rec.Code != 200 || len(rows) != 1 || rows[0].(map[string]interface{})["key"] != "fathalla" {
		t.Fatalf("known chains must hide QA Test: %d %v", rec.Code, out)
	}
}
