package middleware

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

const testOrigin = "https://www.data.sw-point.com"

func originReq(method, target string) *http.Request {
	req := httptest.NewRequest(method, target, nil)
	req.Header.Set("Origin", testOrigin)
	return req
}

func assertCORS(t *testing.T, h http.Header) {
	t.Helper()
	if got := h.Get("Access-Control-Allow-Origin"); got != testOrigin {
		t.Fatalf("Allow-Origin: got %q want %q", got, testOrigin)
	}
	if !strings.Contains(strings.Join(h.Values("Vary"), ","), "Origin") {
		t.Fatalf("Vary must include Origin: %q", h.Values("Vary"))
	}
	if !strings.Contains(h.Get("Access-Control-Allow-Methods"), "OPTIONS") {
		t.Fatalf("Allow-Methods missing OPTIONS: %q", h.Get("Access-Control-Allow-Methods"))
	}
	for _, want := range []string{"Authorization", "X-Tenant-ID", "Content-Type", "X-Tashil-Async"} {
		if !strings.Contains(h.Get("Access-Control-Allow-Headers"), want) {
			t.Fatalf("Allow-Headers missing %s: %q", want, h.Get("Access-Control-Allow-Headers"))
		}
	}
	if h.Get("Access-Control-Max-Age") == "" {
		t.Fatal("Max-Age missing")
	}
}

func TestCORSOptionsPreflight(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Fatal("OPTIONS must not reach next handler")
	}))
	req := httptest.NewRequest(http.MethodOptions, "/api/v1/customers/registry/approve", nil)
	req.Header.Set("Origin", "https://www.data.sw-point.com")
	req.Header.Set("Access-Control-Request-Method", "POST")
	req.Header.Set("Access-Control-Request-Headers", "authorization,content-type,x-tenant-id")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusNoContent {
		t.Fatalf("code=%d want 204", rr.Code)
	}
	assertCORS(t, rr.Header())
}

func TestCORSErrorResponseKeepsAllowOrigin(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, `{"error":"unauthorized: valid JWT bearer token required"}`, http.StatusUnauthorized)
	}))
	req := httptest.NewRequest(http.MethodGet, "/api/v1/data-quality/summary", nil)
	req.Header.Set("Origin", "https://www.data.sw-point.com")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("code=%d want 401", rr.Code)
	}
	assertCORS(t, rr.Header())
}

func TestCORSHandlerClearingHeadersStillExposesOrigin(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Simulate a buggy/partial handler that wipes response headers before writing.
		for k := range w.Header() {
			w.Header().Del(k)
		}
		w.WriteHeader(http.StatusServiceUnavailable)
		_, _ = w.Write([]byte(`{"status":"loading"}`))
	}))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, originReq(http.MethodGet, "/api/v1/data-quality/summary"))
	if rr.Code != http.StatusServiceUnavailable {
		t.Fatalf("code=%d want 503", rr.Code)
	}
	assertCORS(t, rr.Header())
}

func TestCORSPanicRecoveredWithCORS(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		panic("boom")
	}))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, originReq(http.MethodPost, "/api/v1/customers/registry/approve"))
	if rr.Code != http.StatusInternalServerError {
		t.Fatalf("code=%d want 500", rr.Code)
	}
	assertCORS(t, rr.Header())
	if !strings.Contains(rr.Body.String(), "internal server error") {
		t.Fatalf("body=%q", rr.Body.String())
	}
}

func TestCORSSuccessPassthrough(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("X-Data-Quality-Version", "1")
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, originReq(http.MethodGet, "/api/v1/data-quality/summary"))
	if rr.Code != http.StatusOK {
		t.Fatalf("code=%d", rr.Code)
	}
	assertCORS(t, rr.Header())
	if rr.Header().Get("X-Data-Quality-Version") != "1" {
		t.Fatal("custom response header dropped")
	}
	if !strings.Contains(rr.Header().Get("Access-Control-Expose-Headers"), "X-Data-Quality-Version") {
		t.Fatal("Expose-Headers missing X-Data-Quality-Version")
	}
}

func TestCORSAllowListEchoesEachProductionOrigin(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusOK) }))
	for _, origin := range []string{"https://www.data.sw-point.com", "https://data.sw-point.com", "https://tashil-data-sharing.web.app"} {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
		req.Header.Set("Origin", origin)
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if got := rr.Header().Get("Access-Control-Allow-Origin"); got != origin {
			t.Fatalf("origin %s: Allow-Origin=%q", origin, got)
		}
	}
}

func TestCORSRejectsUnknownOrigins(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusOK) }))
	for _, origin := range []string{"https://evil.example", "http://www.data.sw-point.com", "https://data.sw-point.com.evil.example", "null"} {
		req := httptest.NewRequest(http.MethodOptions, "/api/v1/analytics/records", nil)
		req.Header.Set("Origin", origin)
		req.Header.Set("Access-Control-Request-Method", "GET")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusForbidden || rr.Header().Get("Access-Control-Allow-Origin") != "" {
			t.Fatalf("preflight from %s: code=%d Allow-Origin=%q", origin, rr.Code, rr.Header().Get("Access-Control-Allow-Origin"))
		}
		get := httptest.NewRequest(http.MethodGet, "/api/v1/analytics/records", nil)
		get.Header.Set("Origin", origin)
		rr = httptest.NewRecorder()
		h.ServeHTTP(rr, get)
		if rr.Header().Get("Access-Control-Allow-Origin") != "" {
			t.Fatalf("GET from %s must not get Allow-Origin, got %q", origin, rr.Header().Get("Access-Control-Allow-Origin"))
		}
	}
}

func TestCORSExtraOriginsAndVaryPreserved(t *testing.T) {
	h := CORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Vary", "Authorization")
		w.WriteHeader(http.StatusOK)
	}), "http://localhost:3000/")
	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	req.Header.Set("Origin", "http://localhost:3000")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Header().Get("Access-Control-Allow-Origin") != "http://localhost:3000" {
		t.Fatalf("extra origin not allowed: %q", rr.Header().Get("Access-Control-Allow-Origin"))
	}
	vary := strings.Join(rr.Header().Values("Vary"), ",")
	if !strings.Contains(vary, "Authorization") || !strings.Contains(vary, "Origin") {
		t.Fatalf("Vary must keep Authorization and add Origin: %q", vary)
	}
}
