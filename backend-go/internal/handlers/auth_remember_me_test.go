package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

const rememberMeTestSecret = "test-secret-key-32-chars-long-123456"

func loginTokenFor(t *testing.T, handler *AuthHandler, rememberMe bool) string {
	t.Helper()
	body, _ := json.Marshal(domain.LoginRequest{
		TenantID:   "adeco",
		Email:      "admin@adeco-retail.com",
		Password:   testAdecoAdminPassword,
		RememberMe: rememberMe,
	})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/login", bytes.NewReader(body))
	rec := httptest.NewRecorder()
	handler.HandleLogin(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("login (remember_me=%v): expected 200, got %d: %s", rememberMe, rec.Code, rec.Body.String())
	}
	var resp domain.LoginResponse
	if err := json.NewDecoder(rec.Body).Decode(&resp); err != nil {
		t.Fatalf("decode login response: %v", err)
	}
	return resp.Token
}

func tokenLifetime(t *testing.T, tokenStr string) time.Duration {
	t.Helper()
	claims := &middleware.CustomClaims{}
	if _, err := jwt.ParseWithClaims(tokenStr, claims, func(*jwt.Token) (interface{}, error) {
		return []byte(rememberMeTestSecret), nil
	}); err != nil {
		t.Fatalf("parse token: %v", err)
	}
	if claims.ExpiresAt == nil || claims.IssuedAt == nil {
		t.Fatalf("token missing exp/iat: %#v", claims.RegisteredClaims)
	}
	return claims.ExpiresAt.Sub(claims.IssuedAt.Time)
}

func TestLoginTokenLifetimeFollowsRememberMe(t *testing.T) {
	fsClient := firestore.NewClient("test-db", true)
	authMW := middleware.NewAuthMiddleware(rememberMeTestSecret, false)
	handler := NewAuthHandler(fsClient, authMW)

	if got := tokenLifetime(t, loginTokenFor(t, handler, false)); got != authTokenTTL {
		t.Fatalf("without remember_me: lifetime = %v, want %v", got, authTokenTTL)
	}

	remembered := loginTokenFor(t, handler, true)
	if got := tokenLifetime(t, remembered); got != authRememberMeTokenTTL {
		t.Fatalf("with remember_me: lifetime = %v, want %v", got, authRememberMeTokenTTL)
	}

	// The long-lived token must pass the same boot probe the web app runs on reload.
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v1/me", handler.HandleMe)
	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	req.Header.Set("Authorization", "Bearer "+remembered)
	rec := httptest.NewRecorder()
	authMW.Handler(mux).ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("/api/v1/me with remember-me token: expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
}

func TestLoginRequestRememberMeJSON(t *testing.T) {
	var req domain.LoginRequest
	if err := json.Unmarshal([]byte(`{"tenant_id":"adeco","email":"a@b.c","password":"x","remember_me":true}`), &req); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	if !req.RememberMe {
		t.Fatal("remember_me:true must decode to RememberMe=true")
	}
	var legacy domain.LoginRequest
	if err := json.Unmarshal([]byte(`{"tenant_id":"adeco","email":"a@b.c","password":"x"}`), &legacy); err != nil {
		t.Fatalf("unmarshal legacy: %v", err)
	}
	if legacy.RememberMe {
		t.Fatal("clients that omit remember_me must keep the 24h session")
	}
}

func TestLoginTokenTTL(t *testing.T) {
	if loginTokenTTL(false) != 24*time.Hour {
		t.Fatalf("loginTokenTTL(false) = %v", loginTokenTTL(false))
	}
	if loginTokenTTL(true) != 30*24*time.Hour {
		t.Fatalf("loginTokenTTL(true) = %v", loginTokenTTL(true))
	}
}
