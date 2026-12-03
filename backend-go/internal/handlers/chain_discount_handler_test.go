package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

type recordingApplier struct {
	mu       sync.Mutex
	tenant   string
	profiles []domain.ChainDiscountProfile
	calls    int
}

func (a *recordingApplier) SetChainDiscountProfiles(tenantID string, p []domain.ChainDiscountProfile) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.tenant, a.profiles, a.calls = tenantID, p, a.calls+1
}

func (a *recordingApplier) snapshot() (string, []domain.ChainDiscountProfile, int) {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.tenant, append([]domain.ChainDiscountProfile(nil), a.profiles...), a.calls
}

func waitApplied(t *testing.T, h *ChainDiscountHandler) {
	t.Helper()
	if !h.waitApplyIdle(2 * time.Second) {
		t.Fatal("background applier did not finish")
	}
}

func cdMux(h *ChainDiscountHandler) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v1/product-master/chain-discounts", h.HandleGet)
	mux.HandleFunc("PUT /api/v1/product-master/chain-discounts", h.HandlePut)
	mux.HandleFunc("GET /api/v1/product-master/chains", h.HandleListChains)
	return mux
}

func TestChainDiscountProfilesCRUDAuditAndTenantIsolation(t *testing.T) {
	fs := firestore.NewClient("", true)
	app := &recordingApplier{}
	h := NewChainDiscountHandler(fs, fs, app)
	mux := cdMux(h)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	other := &domain.UserClaims{UserID: "u2", Email: "x@pepsi.test", TenantID: "tenant-pepsi", Role: domain.RoleAdmin}
	kam := &domain.UserClaims{UserID: "u3", Email: "kam@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleChainKAM, AssignedChain: "fathalla"}

	// Empty by default, with the 10% / 0% defaults reported.
	rec, out := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chain-discounts", nil)
	if rec.Code != 200 || len(out["profiles"].([]interface{})) != 0 || out["default_invoice_discount_pct"].(float64) != 10 || out["default_additional_discount_pct"].(float64) != 0 || out["default_vat_rate_pct"].(float64) != 14 {
		t.Fatalf("unexpected empty GET: %d %v", rec.Code, out)
	}

	// Add two.
	body := map[string]interface{}{"profiles": []map[string]interface{}{
		{"chain": "Kazyon", "invoice_discount_pct": 12, "additional_discount_pct": 2},
		{"chain": "fathalla", "invoice_discount_pct": 10, "additional_discount_pct": 0},
	}}
	rec, out = tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", body)
	if rec.Code != 200 || len(out["profiles"].([]interface{})) != 2 {
		t.Fatalf("PUT failed: %d %v", rec.Code, out)
	}
	waitApplied(t, h)
	if _, ps, calls := app.snapshot(); calls == 0 || len(ps) != 2 {
		t.Fatalf("profiles must be applied to CPFR cost")
	}

	// Edit one, delete the other.
	body = map[string]interface{}{"profiles": []map[string]interface{}{{"chain": "kazyon", "invoice_discount_pct": 15, "additional_discount_pct": 2}}}
	rec, out = tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", body)
	ps := out["profiles"].([]interface{})
	if rec.Code != 200 || len(ps) != 1 || ps[0].(map[string]interface{})["invoice_discount_pct"].(float64) != 15 {
		t.Fatalf("edit/delete failed: %d %v", rec.Code, out)
	}

	// Validation.
	for _, bad := range []interface{}{
		[]map[string]interface{}{{"chain": "", "invoice_discount_pct": 5}},
		[]map[string]interface{}{{"chain": "a", "invoice_discount_pct": 100}},
		[]map[string]interface{}{{"chain": "a", "additional_discount_pct": -1}},
		[]map[string]interface{}{{"chain": "a"}, {"chain": " A "}},
	} {
		if rec, _ := tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", map[string]interface{}{"profiles": bad}); rec.Code != 400 {
			t.Fatalf("expected 400 for %v, got %d", bad, rec.Code)
		}
	}

	// RBAC: per-chain discounts are cost data, so a KAM can neither read nor write; no claims -> 401.
	if rec, _ := tmDo(t, mux, kam, "GET", "/api/v1/product-master/chain-discounts", nil); rec.Code != 403 {
		t.Fatalf("KAM read must be 403, got %d", rec.Code)
	}
	if rec, _ := tmDo(t, mux, kam, "PUT", "/api/v1/product-master/chain-discounts", body); rec.Code != 403 {
		t.Fatalf("KAM write must be 403, got %d", rec.Code)
	}
	if rec, _ := tmDo(t, mux, nil, "GET", "/api/v1/product-master/chain-discounts", nil); rec.Code != 401 {
		t.Fatalf("no claims must be 401, got %d", rec.Code)
	}

	// Tenant isolation.
	_, out = tmDo(t, mux, other, "GET", "/api/v1/product-master/chain-discounts", nil)
	if len(out["profiles"].([]interface{})) != 0 {
		t.Fatalf("other tenant must not see adeco profiles: %v", out)
	}

	// Audit log entries.
	logs, _ := fs.GetAuditLogs(context.Background(), "tenant-adeco", "chain_discounts_update", 10)
	if len(logs) < 2 {
		t.Fatalf("expected audit entries, got %d", len(logs))
	}
	joined := ""
	for _, l := range logs {
		joined += l.Details + "\n"
	}
	if !strings.Contains(joined, "added Kazyon") || !strings.Contains(joined, "deleted fathalla") || !strings.Contains(joined, "updated kazyon invoice 12.00%→15.00%") {
		t.Fatalf("audit details missing changes:\n%s", joined)
	}
}

// blockingApplier stands in for the analytics client while a long request holds its write lock.
type blockingApplier struct{ release chan struct{} }

func (a *blockingApplier) SetChainDiscountProfiles(string, []domain.ChainDiscountProfile) {
	<-a.release
}

func TestChainDiscountGetDoesNotWaitOnApplier(t *testing.T) {
	fs := firestore.NewClient("", true)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	if err := fs.SaveChainDiscountProfiles(context.Background(), &domain.ChainDiscountProfiles{
		TenantID: "tenant-adeco",
		Profiles: []domain.ChainDiscountProfile{{Chain: "kazyon", InvoiceDiscountPct: 12}},
	}); err != nil {
		t.Fatal(err)
	}
	app := &blockingApplier{release: make(chan struct{})}
	defer close(app.release)
	mux := cdMux(NewChainDiscountHandler(fs, fs, app))

	done := make(chan map[string]interface{}, 1)
	go func() {
		rec, out := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chain-discounts", nil)
		if rec.Code != 200 {
			t.Errorf("GET: %d %v", rec.Code, out)
		}
		done <- out
	}()
	select {
	case out := <-done:
		if ps, _ := out["profiles"].([]interface{}); len(ps) != 1 {
			t.Fatalf("GET profiles: %v", out)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("GET blocked on the applier (analytics write lock)")
	}
}

type slowChainRepo struct {
	firestore.ChainDiscountRepository
}

func (slowChainRepo) GetChainDiscountProfiles(ctx context.Context, _ string) (*domain.ChainDiscountProfiles, error) {
	<-ctx.Done()
	return nil, ctx.Err()
}

func TestChainDiscountGetTimesOutWithGatewayTimeout(t *testing.T) {
	prev := chainDiscountGetTimeout
	chainDiscountGetTimeout = 50 * time.Millisecond
	defer func() { chainDiscountGetTimeout = prev }()

	mux := cdMux(NewChainDiscountHandler(slowChainRepo{}, nil, nil))
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	start := time.Now()
	rec, _ := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chain-discounts", nil)
	if rec.Code != http.StatusGatewayTimeout {
		t.Fatalf("slow store must yield 504, got %d", rec.Code)
	}
	if time.Since(start) > time.Second {
		t.Fatalf("GET took %v; must be bounded by chainDiscountGetTimeout", time.Since(start))
	}
}

func TestChainDiscountVATRateRoundTripValidationAndAudit(t *testing.T) {
	fs := firestore.NewClient("", true)
	app := &recordingApplier{}
	h := NewChainDiscountHandler(fs, fs, app)
	mux := cdMux(h)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}

	put := func(profiles []map[string]interface{}) (int, map[string]interface{}) {
		rec, out := tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", map[string]interface{}{"profiles": profiles})
		return rec.Code, out
	}
	code, out := put([]map[string]interface{}{
		{"chain": "fathalla", "invoice_discount_pct": 10, "additional_discount_pct": 20, "vat_rate_pct": 5},
		{"chain": "kazyon", "invoice_discount_pct": 10, "additional_discount_pct": 0}, // VAT not set -> default
		{"chain": "zero", "invoice_discount_pct": 10, "additional_discount_pct": 0, "vat_rate_pct": 0},
	})
	if code != 200 {
		t.Fatalf("PUT: %d %v", code, out)
	}
	byChain := map[string]map[string]interface{}{}
	for _, p := range out["profiles"].([]interface{}) {
		m := p.(map[string]interface{})
		byChain[m["chain"].(string)] = m
	}
	if byChain["fathalla"]["vat_rate_pct"].(float64) != 5 {
		t.Fatalf("VAT not stored: %v", byChain["fathalla"])
	}
	if _, set := byChain["kazyon"]["vat_rate_pct"]; set {
		t.Fatalf("unset VAT must stay unset (default applies): %v", byChain["kazyon"])
	}
	if v, set := byChain["zero"]["vat_rate_pct"]; !set || v.(float64) != 0 {
		t.Fatalf("an explicit 0%% VAT must be kept: %v", byChain["zero"])
	}
	waitApplied(t, h)
	if _, ps, _ := app.snapshot(); len(ps) != 3 || ps[0].VATRatePct == nil {
		t.Fatalf("applier must receive VAT: %+v", ps)
	}

	// Reload (GET) keeps it.
	_, out = tmDo(t, mux, admin, "GET", "/api/v1/product-master/chain-discounts", nil)
	if len(out["profiles"].([]interface{})) != 3 {
		t.Fatalf("GET: %v", out)
	}

	// Changing only the VAT is a change (audited, applied).
	_, _, before := app.snapshot()
	code, _ = put([]map[string]interface{}{{"chain": "fathalla", "invoice_discount_pct": 10, "additional_discount_pct": 20, "vat_rate_pct": 14}})
	waitApplied(t, h)
	if _, _, calls := app.snapshot(); code != 200 || calls != before+1 {
		t.Fatalf("VAT-only change must apply: %d", code)
	}
	logs, _ := fs.GetAuditLogs(context.Background(), "tenant-adeco", "chain_discounts_update", 10)
	joined := ""
	for _, l := range logs {
		joined += l.Details + "\n"
	}
	if !strings.Contains(joined, "vat 5.00%→14.00%") || !strings.Contains(joined, "vat=5.00%") {
		t.Fatalf("audit must record VAT:\n%s", joined)
	}

	for _, bad := range []float64{-1, 100.5} {
		if code, _ := put([]map[string]interface{}{{"chain": "a", "vat_rate_pct": bad}}); code != 400 {
			t.Fatalf("vat_rate_pct %v must be rejected, got %d", bad, code)
		}
	}
	// Any value in range is accepted ("editable to any number").
	if code, _ := put([]map[string]interface{}{{"chain": "a", "invoice_discount_pct": 10, "vat_rate_pct": 22.5}}); code != 200 {
		t.Fatalf("22.5%% VAT must be accepted, got %d", code)
	}
}

type stubKnownChains struct {
	tenant string
	chains []domain.KnownChain
	wait   <-chan struct{}
}

func (s *stubKnownChains) KnownChainsWithData(ctx context.Context, tenantID string) ([]domain.KnownChain, error) {
	s.tenant = tenantID
	if s.wait != nil {
		select {
		case <-s.wait:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	return s.chains, nil
}

func TestListKnownChainsIsReadOnlyAndTenantScoped(t *testing.T) {
	fs := firestore.NewClient("", true)
	app := &blockingApplier{release: make(chan struct{})}
	defer close(app.release)
	lister := &stubKnownChains{chains: []domain.KnownChain{{
		Key: "fathalla", Name: "fathalla", DisplayName: "أسواق فتح الله (Fathalla Market)",
		RowCount: 4, SellInRows: 2, SellOutRows: 2, LastDataDate: "2026-05-01",
	}}}
	h := NewChainDiscountHandler(fs, fs, app).WithKnownChains(lister)
	mux := cdMux(h)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}

	done := make(chan struct{})
	var rec *httptest.ResponseRecorder
	var out map[string]interface{}
	go func() {
		rec, out = tmDo(t, mux, admin, "GET", "/api/v1/product-master/chains", nil)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("GET /chains blocked on the applier (analytics write lock)")
	}
	if rec.Code != 200 {
		t.Fatalf("GET chains: %d %v", rec.Code, out)
	}
	if lister.tenant != "tenant-adeco" {
		t.Fatalf("tenant: %s", lister.tenant)
	}
	rows, _ := out["chains"].([]interface{})
	if len(rows) != 1 {
		t.Fatalf("chains: %v", out)
	}
	row := rows[0].(map[string]interface{})
	if row["key"] != "fathalla" || row["name"] != "fathalla" {
		t.Fatalf("saved key must be the normalized match key: %v", row)
	}
	if row["display_name"] != "أسواق فتح الله (Fathalla Market)" || row["row_count"].(float64) != 4 || row["last_data_date"] != "2026-05-01" {
		t.Fatalf("payload: %v", row)
	}

	if rec, _ := tmDo(t, mux, nil, "GET", "/api/v1/product-master/chains", nil); rec.Code != 401 {
		t.Fatalf("no claims: %d", rec.Code)
	}
	other := &domain.UserClaims{UserID: "u2", Email: "x@pepsi.test", TenantID: "tenant-pepsi", Role: domain.RoleAdmin}
	tmDo(t, mux, other, "GET", "/api/v1/product-master/chains", nil)
	if lister.tenant != "tenant-pepsi" {
		t.Fatalf("other tenant was not scoped: %s", lister.tenant)
	}
}

func TestListKnownChainsTimesOutWithGatewayTimeout(t *testing.T) {
	prev := knownChainsGetTimeout
	knownChainsGetTimeout = 40 * time.Millisecond
	defer func() { knownChainsGetTimeout = prev }()

	lister := &stubKnownChains{wait: make(chan struct{})}
	mux := cdMux(NewChainDiscountHandler(firestore.NewClient("", true), nil, nil).WithKnownChains(lister))
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	start := time.Now()
	rec, _ := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chains", nil)
	if rec.Code != http.StatusGatewayTimeout {
		t.Fatalf("slow lister must yield 504, got %d %s", rec.Code, rec.Body.String())
	}
	if time.Since(start) > time.Second {
		t.Fatalf("GET took %v; must be bounded by knownChainsGetTimeout", time.Since(start))
	}
}

// gatedApplier blocks every apply until released and records what it was given.
type gatedApplier struct {
	mu      sync.Mutex
	started chan struct{}
	release chan struct{}
	applied [][]domain.ChainDiscountProfile
}

func newGatedApplier() *gatedApplier {
	return &gatedApplier{started: make(chan struct{}, 16), release: make(chan struct{})}
}

func (a *gatedApplier) SetChainDiscountProfiles(_ string, p []domain.ChainDiscountProfile) {
	a.started <- struct{}{}
	<-a.release
	a.mu.Lock()
	a.applied = append(a.applied, p)
	a.mu.Unlock()
}

func TestChainDiscountPutReturnsWhileApplierBlockedAndCoalescesSaves(t *testing.T) {
	// Contract for the live «false timeout» bug: PUT must answer as soon as Firestore
	// has the list, even while Sell-In re-enrichment is still running. The client then
	// shows success (not «انتهت مهلة حفظ») and re-reads if its own budget expires.
	fs := firestore.NewClient("", true)
	app := newGatedApplier()
	h := NewChainDiscountHandler(fs, fs, app)
	mux := cdMux(h)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}

	put := func(invoice float64) {
		t.Helper()
		done := make(chan int, 1)
		start := time.Now()
		go func() {
			rec, _ := tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", map[string]interface{}{
				"profiles": []map[string]interface{}{{"chain": "kazyon", "invoice_discount_pct": invoice}},
			})
			done <- rec.Code
		}()
		select {
		case code := <-done:
			if code != 200 {
				t.Fatalf("PUT: %d", code)
			}
			if d := time.Since(start); d > 500*time.Millisecond {
				t.Fatalf("PUT took %v while applier was blocked — must return after Firestore only", d)
			}
		case <-time.After(2 * time.Second):
			t.Fatal("PUT blocked on the applier (analytics write lock)")
		}
	}

	put(11)
	select {
	case <-app.started:
	case <-time.After(2 * time.Second):
		t.Fatal("background applier never started")
	}
	// The worker is stuck in the first apply: later saves must still return at once and coalesce.
	put(12)
	put(13)
	put(14)

	// The saved list is readable immediately, independent of the applier.
	_, out := tmDo(t, mux, admin, "GET", "/api/v1/product-master/chain-discounts", nil)
	if ps, _ := out["profiles"].([]interface{}); len(ps) != 1 || ps[0].(map[string]interface{})["invoice_discount_pct"].(float64) != 14 {
		t.Fatalf("GET must show the latest saved list: %v", out)
	}

	close(app.release)
	waitApplied(t, h)
	app.mu.Lock()
	defer app.mu.Unlock()
	if len(app.applied) != 2 {
		t.Fatalf("expected the in-flight apply plus one coalesced apply, got %d", len(app.applied))
	}
	if first := app.applied[0][0].InvoiceDiscountPct; first != 11 {
		t.Fatalf("first apply: %v", first)
	}
	if last := app.applied[1][0].InvoiceDiscountPct; last != 14 {
		t.Fatalf("latest list must win, got %v", last)
	}
}

type panickyApplier struct{ calls chan struct{} }

func (a panickyApplier) SetChainDiscountProfiles(string, []domain.ChainDiscountProfile) {
	a.calls <- struct{}{}
	panic("boom")
}

func TestChainDiscountApplierPanicDoesNotKillWorker(t *testing.T) {
	fs := firestore.NewClient("", true)
	app := panickyApplier{calls: make(chan struct{}, 4)}
	h := NewChainDiscountHandler(fs, fs, app)
	mux := cdMux(h)
	admin := &domain.UserClaims{UserID: "u1", Email: "admin@adeco.test", TenantID: "tenant-adeco", Role: domain.RoleAdmin}
	for i := 0; i < 2; i++ {
		rec, _ := tmDo(t, mux, admin, "PUT", "/api/v1/product-master/chain-discounts", map[string]interface{}{
			"profiles": []map[string]interface{}{{"chain": "kazyon", "invoice_discount_pct": float64(10 + i)}},
		})
		if rec.Code != 200 {
			t.Fatalf("PUT: %d", rec.Code)
		}
		waitApplied(t, h)
	}
	if len(app.calls) != 2 {
		t.Fatalf("worker must keep applying after a panic, calls=%d", len(app.calls))
	}
}
