package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/security"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/mailer"
)

const (
	resetTestAdecoEmail = "admin@adeco-retail.com"
	resetTestNewPass    = "BrandNewPass1"
)

type capturedMail struct {
	to   string
	link string
	msg  mailer.Message
}

type fakeSender struct {
	mu   sync.Mutex
	sent []capturedMail
	fail bool
}

func (f *fakeSender) Configured() bool { return true }

func (f *fakeSender) Send(_ context.Context, msg mailer.Message) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.fail {
		return errors.New("smtp down")
	}
	f.sent = append(f.sent, capturedMail{to: msg.To, link: linkFromText(msg.TextBody), msg: msg})
	return nil
}

func (f *fakeSender) all() []capturedMail {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]capturedMail(nil), f.sent...)
}

func linkFromText(text string) string {
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "http") {
			return line
		}
	}
	return ""
}

func tokenFromLink(t *testing.T, link string) (token, portal string) {
	t.Helper()
	u, err := url.Parse(link)
	if err != nil {
		t.Fatalf("parse link %q: %v", link, err)
	}
	return u.Query().Get("token"), u.Query().Get("portal")
}

type resetEnv struct {
	fs     *firestore.Client
	authMW *middleware.AuthMiddleware
	h      *AuthHandler
	mail   *fakeSender
	clock  *time.Time
}

func newResetEnv(t *testing.T) *resetEnv {
	t.Helper()
	fs := firestore.NewClient("test-db", true)
	authMW := middleware.NewAuthMiddleware("test-secret-key-32-chars-long-123456", false).
		WithPasswordChangedLookup(func(userID string) (time.Time, bool) {
			u, err := fs.GetUserByID(context.Background(), userID)
			if err != nil || u == nil {
				return time.Time{}, false
			}
			return u.PasswordChangedAt, true
		})
	snd := &fakeSender{}
	clock := time.Date(2026, 12, 4, 10, 0, 0, 0, time.UTC)
	h := NewAuthHandler(fs, authMW).WithMailer(snd)
	h.runAsync = func(f func()) { f() }
	h.now = func() time.Time { return clock }
	return &resetEnv{fs: fs, authMW: authMW, h: h, mail: snd, clock: &clock}
}

func (e *resetEnv) advance(d time.Duration) { *e.clock = e.clock.Add(d) }

func (e *resetEnv) forgot(email, tenant, ip string) *httptest.ResponseRecorder {
	body, _ := json.Marshal(domain.ForgotPasswordRequest{Email: email, TenantID: tenant})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/forgot-password", bytes.NewReader(body))
	req.RemoteAddr = ip + ":4444"
	rec := httptest.NewRecorder()
	e.h.HandleForgotPassword(rec, req)
	return rec
}

func (e *resetEnv) reset(token, password string) *httptest.ResponseRecorder {
	body, _ := json.Marshal(domain.ResetPasswordRequest{Token: token, NewPassword: password})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/reset-password", bytes.NewReader(body))
	req.RemoteAddr = "198.51.100.7:5555"
	rec := httptest.NewRecorder()
	e.h.HandleResetPassword(rec, req)
	return rec
}

func (e *resetEnv) login(tenant, email, password string) *httptest.ResponseRecorder {
	body, _ := json.Marshal(domain.LoginRequest{TenantID: tenant, Email: email, Password: password})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/login", bytes.NewReader(body))
	rec := httptest.NewRecorder()
	e.h.HandleLogin(rec, req)
	return rec
}

func errCode(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	var out map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatalf("decode error body %q: %v", rec.Body.String(), err)
	}
	return out["code"]
}

func (e *resetEnv) requestLink(t *testing.T, email string) (token, portal string) {
	t.Helper()
	before := len(e.mail.all())
	if rec := e.forgot(email, "", "203.0.113.1"); rec.Code != http.StatusOK {
		t.Fatalf("forgot: %d %s", rec.Code, rec.Body.String())
	}
	sent := e.mail.all()
	if len(sent) != before+1 {
		t.Fatalf("expected 1 new email, got %d", len(sent)-before)
	}
	return tokenFromLink(t, sent[len(sent)-1].link)
}

func TestForgotPasswordGenericResponseNoEnumeration(t *testing.T) {
	e := newResetEnv(t)

	known := e.forgot(resetTestAdecoEmail, "adeco", "203.0.113.10")
	unknown := e.forgot("nobody@example.invalid", "adeco", "203.0.113.11")

	if known.Code != http.StatusOK || unknown.Code != http.StatusOK {
		t.Fatalf("expected 200/200, got %d/%d", known.Code, unknown.Code)
	}
	if known.Body.String() != unknown.Body.String() {
		t.Fatalf("responses differ:\nknown=%s\nunknown=%s", known.Body.String(), unknown.Body.String())
	}
	var resp domain.ForgotPasswordResponse
	if err := json.Unmarshal(known.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if resp.Message != forgotPasswordAckMessage {
		t.Fatalf("unexpected message %q", resp.Message)
	}
	sent := e.mail.all()
	if len(sent) != 1 || sent[0].to != resetTestAdecoEmail {
		t.Fatalf("only the registered email should receive mail, got %+v", sent)
	}
	token, _ := tokenFromLink(t, sent[0].link)
	if token == "" || strings.Contains(known.Body.String(), token) || strings.Contains(known.Body.String(), "token") {
		t.Fatalf("response must never contain the token: %s", known.Body.String())
	}
}

func TestForgotPasswordInputValidation(t *testing.T) {
	e := newResetEnv(t)
	if rec := e.forgot("", "", "203.0.113.20"); rec.Code != http.StatusBadRequest {
		t.Fatalf("empty email: want 400, got %d", rec.Code)
	}
	if rec := e.forgot("not-an-email", "", "203.0.113.20"); rec.Code != http.StatusBadRequest {
		t.Fatalf("malformed email: want 400, got %d", rec.Code)
	}
	if rec := e.forgot("a@b.com\r\nBcc: evil@x.com", "", "203.0.113.20"); rec.Code != http.StatusBadRequest {
		t.Fatalf("header injection: want 400, got %d", rec.Code)
	}
	req := httptest.NewRequest(http.MethodGet, "/api/v1/auth/forgot-password", nil)
	rec := httptest.NewRecorder()
	e.h.HandleForgotPassword(rec, req)
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET: want 405, got %d", rec.Code)
	}
	if len(e.mail.all()) != 0 {
		t.Fatalf("no mail expected")
	}
}

func TestForgotPasswordEmailContentAndLink(t *testing.T) {
	e := newResetEnv(t)
	token, portal := e.requestLink(t, strings.ToUpper(resetTestAdecoEmail))
	m := e.mail.all()[0]

	if portal != "adeco" {
		t.Fatalf("portal = %q, want adeco", portal)
	}
	if !strings.HasPrefix(m.link, config.DefaultPublicBaseURL+"/reset-password?token=") {
		t.Fatalf("link = %q", m.link)
	}
	if len(token) < 40 {
		t.Fatalf("token too short: %d", len(token))
	}
	if m.msg.Subject != mailer.ResetSubject {
		t.Fatalf("subject = %q", m.msg.Subject)
	}
	for _, want := range []string{`dir="rtl"`, "تسهيل", "Tashil", "30", "تجاهل هذه الرسالة", "ignore this email", "reset-password?token="} {
		if !strings.Contains(m.msg.HTMLBody, want) {
			t.Errorf("html body missing %q", want)
		}
	}
	for _, want := range []string{"30 دقيقة", "30 minutes", "تجاهل هذه الرسالة", "ignore this email"} {
		if !strings.Contains(m.msg.TextBody, want) {
			t.Errorf("text body missing %q", want)
		}
	}
}

func TestForgotPasswordCustomBaseURL(t *testing.T) {
	e := newResetEnv(t)
	e.h.WithPublicBaseURL("https://staging.example.test/")
	e.requestLink(t, resetTestAdecoEmail)
	if link := e.mail.all()[0].link; !strings.HasPrefix(link, "https://staging.example.test/reset-password?token=") {
		t.Fatalf("link = %q", link)
	}
}

func TestResetPasswordFullFlowAndSessionRevocation(t *testing.T) {
	e := newResetEnv(t)

	// A session issued before the reset (e.g. a 30-day remember-me token).
	loginRec := e.login("adeco", resetTestAdecoEmail, testAdecoAdminPassword)
	if loginRec.Code != http.StatusOK {
		t.Fatalf("seed login: %d %s", loginRec.Code, loginRec.Body.String())
	}
	var lr domain.LoginResponse
	_ = json.Unmarshal(loginRec.Body.Bytes(), &lr)
	oldToken := lr.Token

	me := e.authMW.Handler(http.HandlerFunc(e.h.HandleMe))
	callMe := func(tok string) int {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
		req.Header.Set("Authorization", "Bearer "+tok)
		rec := httptest.NewRecorder()
		me.ServeHTTP(rec, req)
		return rec.Code
	}
	if got := callMe(oldToken); got != http.StatusOK {
		t.Fatalf("old token should work before reset, got %d", got)
	}

	token, _ := e.requestLink(t, resetTestAdecoEmail)
	e.advance(time.Minute)
	rec := e.reset(token, resetTestNewPass)
	if rec.Code != http.StatusOK {
		t.Fatalf("reset: %d %s", rec.Code, rec.Body.String())
	}
	var rr domain.ResetPasswordResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &rr)
	if rr.Portal != "adeco" || rr.Message == "" {
		t.Fatalf("unexpected reset response %+v", rr)
	}

	if e.login("adeco", resetTestAdecoEmail, resetTestNewPass).Code != http.StatusOK {
		t.Fatalf("login with the new password should succeed")
	}
	if e.login("adeco", resetTestAdecoEmail, testAdecoAdminPassword).Code == http.StatusOK {
		t.Fatalf("old password must stop working")
	}
	if got := callMe(oldToken); got != http.StatusUnauthorized {
		t.Fatalf("pre-reset session must be revoked, got %d", got)
	}

	user, _ := e.fs.GetUserByEmail(context.Background(), "adeco", resetTestAdecoEmail)
	if !strings.HasPrefix(user.PasswordHash, "$2") {
		t.Fatalf("password must be stored as bcrypt, got %q", user.PasswordHash)
	}
	if !security.CheckPassword(resetTestNewPass, user.PasswordHash) {
		t.Fatalf("stored hash does not verify")
	}

	logs, _ := e.fs.GetAuditLogs(context.Background(), "adeco", "PASSWORD_RESET", 10)
	if len(logs) != 1 || logs[0].UserEmail != resetTestAdecoEmail {
		t.Fatalf("expected one PASSWORD_RESET audit entry, got %+v", logs)
	}
	if strings.Contains(logs[0].Details, token) {
		t.Fatalf("audit entry must not contain the token")
	}
}

func TestResetPasswordTokenIsSingleUse(t *testing.T) {
	e := newResetEnv(t)
	token, _ := e.requestLink(t, resetTestAdecoEmail)

	if rec := e.reset(token, resetTestNewPass); rec.Code != http.StatusOK {
		t.Fatalf("first use: %d %s", rec.Code, rec.Body.String())
	}
	rec := e.reset(token, "AnotherPass22")
	if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeInvalid {
		t.Fatalf("second use: want 400/%s, got %d %s", resetCodeInvalid, rec.Code, rec.Body.String())
	}
	if e.login("adeco", resetTestAdecoEmail, "AnotherPass22").Code == http.StatusOK {
		t.Fatalf("second use must not change the password")
	}
}

func TestResetPasswordTokenExpiresAfter30Minutes(t *testing.T) {
	e := newResetEnv(t)
	token, _ := e.requestLink(t, resetTestAdecoEmail)

	e.advance(PasswordResetTTL - time.Second)
	// Wrong-policy attempt must not burn the token either.
	if rec := e.reset(token, "short1"); rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeWeak {
		t.Fatalf("weak password: %d %s", rec.Code, rec.Body.String())
	}

	e.advance(2 * time.Second)
	rec := e.reset(token, resetTestNewPass)
	if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeExpired {
		t.Fatalf("after 30 min: want 400/%s, got %d %s", resetCodeExpired, rec.Code, rec.Body.String())
	}
	if e.login("adeco", resetTestAdecoEmail, resetTestNewPass).Code == http.StatusOK {
		t.Fatalf("expired token must not change the password")
	}
}

func TestResetPasswordWithinTTLSucceeds(t *testing.T) {
	e := newResetEnv(t)
	token, _ := e.requestLink(t, resetTestAdecoEmail)
	e.advance(PasswordResetTTL - time.Second)
	if rec := e.reset(token, resetTestNewPass); rec.Code != http.StatusOK {
		t.Fatalf("29m59s: %d %s", rec.Code, rec.Body.String())
	}
}

func TestResetPasswordUnknownOrMalformedToken(t *testing.T) {
	e := newResetEnv(t)
	for _, tok := range []string{"definitely-not-a-token", strings.Repeat("a", 43), "' OR 1=1 --"} {
		rec := e.reset(tok, resetTestNewPass)
		if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeInvalid {
			t.Fatalf("token %q: want 400/%s, got %d %s", tok, resetCodeInvalid, rec.Code, rec.Body.String())
		}
	}
	rec := e.reset("", resetTestNewPass)
	if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeMissing {
		t.Fatalf("missing token: %d %s", rec.Code, rec.Body.String())
	}
}

func TestResetPasswordPolicyDoesNotBurnToken(t *testing.T) {
	e := newResetEnv(t)
	token, _ := e.requestLink(t, resetTestAdecoEmail)

	for _, weak := range []string{"short1", "onlyletters", "12345678", strings.Repeat("a1", 40)} {
		rec := e.reset(token, weak)
		if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeWeak {
			t.Fatalf("password %q: want 400/%s, got %d %s", weak, resetCodeWeak, rec.Code, rec.Body.String())
		}
	}
	if rec := e.reset(token, resetTestNewPass); rec.Code != http.StatusOK {
		t.Fatalf("token should still be valid after weak attempts: %d %s", rec.Code, rec.Body.String())
	}
}

func TestNewResetRequestInvalidatesOlderToken(t *testing.T) {
	e := newResetEnv(t)
	first, _ := e.requestLink(t, resetTestAdecoEmail)
	second, _ := e.requestLink(t, resetTestAdecoEmail)
	if first == second {
		t.Fatalf("each request must mint a fresh token")
	}
	rec := e.reset(first, resetTestNewPass)
	if rec.Code != http.StatusBadRequest || errCode(t, rec) != resetCodeInvalid {
		t.Fatalf("older token must be invalid, got %d %s", rec.Code, rec.Body.String())
	}
	if rec := e.reset(second, resetTestNewPass); rec.Code != http.StatusOK {
		t.Fatalf("newest token must work: %d %s", rec.Code, rec.Body.String())
	}
}

func TestTokenIsStoredHashedOnly(t *testing.T) {
	e := newResetEnv(t)
	token, _ := e.requestLink(t, resetTestAdecoEmail)

	// The raw token is not a key in the store; only its SHA-256 is.
	if _, err := e.fs.ConsumePasswordResetToken(context.Background(), token, e.h.now()); !errors.Is(err, firestore.ErrResetTokenInvalid) {
		t.Fatalf("raw token must not be a lookup key, got %v", err)
	}
	rec, err := e.fs.ConsumePasswordResetToken(context.Background(), security.HashResetToken(token), e.h.now())
	if err != nil {
		t.Fatalf("hash lookup failed: %v", err)
	}
	if rec.UserID != "user-adeco-admin-01" || rec.PortalSlug != "adeco" || rec.TokenHash == token {
		t.Fatalf("unexpected record %+v", rec)
	}
	if got := rec.ExpiresAt.Sub(rec.CreatedAt); got != 30*time.Minute {
		t.Fatalf("expiry window = %v, want 30m", got)
	}
}

func TestForgotPasswordRateLimitPerIP(t *testing.T) {
	e := newResetEnv(t)
	for i := 0; i < authForgotIPMaxAttempts; i++ {
		rec := e.forgot(fmt.Sprintf("user%d@example.invalid", i), "", "203.0.113.50")
		if rec.Code != http.StatusOK {
			t.Fatalf("attempt %d: want 200, got %d", i+1, rec.Code)
		}
	}
	rec := e.forgot("another@example.invalid", "", "203.0.113.50")
	if rec.Code != http.StatusTooManyRequests || !strings.Contains(rec.Body.String(), authForgotRateLimitMsg) {
		t.Fatalf("want 429 after the IP limit, got %d %s", rec.Code, rec.Body.String())
	}
	if rec := e.forgot("another@example.invalid", "", "203.0.113.51"); rec.Code != http.StatusOK {
		t.Fatalf("a different IP is unaffected, got %d", rec.Code)
	}
}

func TestForgotPasswordRateLimitPerEmail(t *testing.T) {
	e := newResetEnv(t)
	for i := 0; i < authForgotEmailMaxAttempts; i++ {
		rec := e.forgot(resetTestAdecoEmail, "", fmt.Sprintf("203.0.113.%d", 60+i))
		if rec.Code != http.StatusOK {
			t.Fatalf("attempt %d: want 200, got %d", i+1, rec.Code)
		}
	}
	rec := e.forgot(strings.ToUpper(resetTestAdecoEmail), "", "203.0.113.99")
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("want 429 after the per-email limit (case-insensitive), got %d", rec.Code)
	}
	if got := len(e.mail.all()); got != authForgotEmailMaxAttempts {
		t.Fatalf("emails sent = %d, want %d", got, authForgotEmailMaxAttempts)
	}
	// An unknown email is limited the same way, so the limit leaks nothing.
	for i := 0; i < authForgotEmailMaxAttempts; i++ {
		e.forgot("ghost@example.invalid", "", fmt.Sprintf("203.0.114.%d", i))
	}
	if rec := e.forgot("ghost@example.invalid", "", "203.0.114.200"); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("unknown email must be limited identically, got %d", rec.Code)
	}
}

func TestForgotPasswordSkipsInactiveUsers(t *testing.T) {
	e := newResetEnv(t)
	u, _ := e.fs.GetUserByEmail(context.Background(), "adeco", resetTestAdecoEmail)
	u.Active = false
	if err := e.fs.SaveUser(context.Background(), u); err != nil {
		t.Fatal(err)
	}
	rec := e.forgot(resetTestAdecoEmail, "adeco", "203.0.113.70")
	if rec.Code != http.StatusOK || len(e.mail.all()) != 0 {
		t.Fatalf("inactive account: want generic 200 and no mail, got %d / %d mails", rec.Code, len(e.mail.all()))
	}
}

func TestForgotPasswordSameEmailInTwoCompanies(t *testing.T) {
	e := newResetEnv(t)
	dup := domain.TenantUser{
		UserID: "user-unilever-dup", TenantID: "unilever", Email: resetTestAdecoEmail,
		FullName: "Dup", Role: domain.RoleVendorAdmin, Active: true,
	}
	if err := e.fs.SaveUser(context.Background(), &dup); err != nil {
		t.Fatal(err)
	}

	e.forgot(resetTestAdecoEmail, "", "203.0.113.80")
	if got := len(e.mail.all()); got != 2 {
		t.Fatalf("without a hint every account gets its own link, got %d mails", got)
	}
	portals := map[string]bool{}
	for _, m := range e.mail.all() {
		_, p := tokenFromLink(t, m.link)
		portals[p] = true
	}
	if !portals["adeco"] || !portals["unilever"] {
		t.Fatalf("portals = %v", portals)
	}

	e.forgot(resetTestAdecoEmail, "unilever", "203.0.113.81")
	if got := len(e.mail.all()); got != 3 {
		t.Fatalf("portal hint narrows to one account, got %d mails total", got)
	}
	if _, p := tokenFromLink(t, e.mail.all()[2].link); p != "unilever" {
		t.Fatalf("hinted portal = %q", p)
	}
}

func TestSuperAdminForgotAndResetPersistsAndRevokes(t *testing.T) {
	e := newResetEnv(t)

	// Super Admin logs in with the env-provided credentials.
	loginRec := e.login("system", testSuperAdminEmail, testSuperAdminPassword)
	if loginRec.Code != http.StatusOK {
		t.Fatalf("super admin seed login: %d %s", loginRec.Code, loginRec.Body.String())
	}
	var lr domain.LoginResponse
	_ = json.Unmarshal(loginRec.Body.Bytes(), &lr)

	token, portal := e.requestLink(t, testSuperAdminEmail)
	if portal != "admin" {
		t.Fatalf("super admin portal = %q, want admin", portal)
	}
	if got := e.mail.all()[0].to; got != testSuperAdminEmail {
		t.Fatalf("mail sent to %q", got)
	}

	rec := e.reset(token, "SuperNewPass9")
	if rec.Code != http.StatusOK {
		t.Fatalf("reset: %d %s", rec.Code, rec.Body.String())
	}
	var rr domain.ResetPasswordResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &rr)
	if rr.Portal != "admin" {
		t.Fatalf("reset portal = %q", rr.Portal)
	}
	if e.login("system", testSuperAdminEmail, "SuperNewPass9").Code != http.StatusOK {
		t.Fatalf("super admin must log in with the new password")
	}
	if e.login("system", testSuperAdminEmail, testSuperAdminPassword).Code == http.StatusOK {
		t.Fatalf("env-digest password must stop working after a self-service reset")
	}

	me := e.authMW.Handler(http.HandlerFunc(e.h.HandleMe))
	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	req.Header.Set("Authorization", "Bearer "+lr.Token)
	out := httptest.NewRecorder()
	me.ServeHTTP(out, req)
	if out.Code != http.StatusUnauthorized {
		t.Fatalf("pre-reset super admin session must be revoked, got %d", out.Code)
	}
}

func TestForgotPasswordWithoutSMTPLogsOnlyAndLeaksNothing(t *testing.T) {
	fs := firestore.NewClient("test-db", true)
	authMW := middleware.NewAuthMiddleware("test-secret-key-32-chars-long-123456", false)
	h := NewAuthHandler(fs, authMW) // default sender: log-only
	h.runAsync = func(f func()) { f() }

	var buf bytes.Buffer
	log.SetOutput(&buf)
	t.Cleanup(func() { log.SetOutput(os.Stderr) })

	body, _ := json.Marshal(domain.ForgotPasswordRequest{Email: resetTestAdecoEmail})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/forgot-password", bytes.NewReader(body))
	rec := httptest.NewRecorder()
	h.HandleForgotPassword(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("unconfigured SMTP must still answer 200, got %d", rec.Code)
	}
	logs := buf.String()
	if !strings.Contains(logs, "password reset requested") || !strings.Contains(logs, "was NOT sent") {
		t.Fatalf("expected a log line saying a reset was requested but not sent, got:\n%s", logs)
	}
	for _, secret := range []string{resetTestAdecoEmail, "reset-password", "token=", "http"} {
		if strings.Contains(logs, secret) {
			t.Fatalf("log output must not contain %q:\n%s", secret, logs)
		}
	}
	if _, err := fs.ConsumePasswordResetToken(context.Background(), "x", time.Now()); err == nil {
		t.Fatalf("no token should exist")
	}
}

func TestForgotPasswordMailFailureStillGeneric(t *testing.T) {
	e := newResetEnv(t)
	e.mail.fail = true
	known := e.forgot(resetTestAdecoEmail, "", "203.0.113.90")
	unknown := e.forgot("nobody@example.invalid", "", "203.0.113.91")
	if known.Code != http.StatusOK || known.Body.String() != unknown.Body.String() {
		t.Fatalf("delivery failure must not change the response: %d %s", known.Code, known.Body.String())
	}
}

func TestResetPasswordRateLimitPerIP(t *testing.T) {
	e := newResetEnv(t)
	for i := 0; i < authResetMaxAttempts; i++ {
		if rec := e.reset(fmt.Sprintf("bad-%d", i), resetTestNewPass); rec.Code != http.StatusBadRequest {
			t.Fatalf("attempt %d: %d", i+1, rec.Code)
		}
	}
	if rec := e.reset("bad-final", resetTestNewPass); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("want 429, got %d", rec.Code)
	}
}
