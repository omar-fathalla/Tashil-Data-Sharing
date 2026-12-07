package middleware

import (
	"bytes"
	"compress/gzip"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func bigJSON() string {
	return `{"rows":[` + strings.TrimSuffix(strings.Repeat(`{"chain":"fathalla","revenue":12345.67},`, 200), ",") + `]}`
}

func gzJSONHandler(body string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, body)
	})
}

func gunzip(t *testing.T, b []byte) string {
	t.Helper()
	zr, err := gzip.NewReader(bytes.NewReader(b))
	if err != nil {
		t.Fatalf("not gzip: %v", err)
	}
	out, err := io.ReadAll(zr)
	if err != nil {
		t.Fatal(err)
	}
	return string(out)
}

func do(h http.Handler, method, ae string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, "/api/v1/x", nil)
	if ae != "" {
		req.Header.Set("Accept-Encoding", ae)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func TestGzipCompressesLargeJSON(t *testing.T) {
	body := bigJSON()
	rec := do(Gzip(gzJSONHandler(body)), http.MethodGet, "gzip, deflate")
	if rec.Header().Get("Content-Encoding") != "gzip" {
		t.Fatalf("headers=%v", rec.Header())
	}
	if !strings.Contains(rec.Header().Get("Vary"), "Accept-Encoding") {
		t.Fatal("Vary: Accept-Encoding missing")
	}
	if rec.Body.Len() >= len(body)/2 {
		t.Fatalf("not smaller: %d vs %d", rec.Body.Len(), len(body))
	}
	if got := gunzip(t, rec.Body.Bytes()); got != body {
		t.Fatal("round trip mismatch")
	}
}

func TestGzipSkips(t *testing.T) {
	small := `{"ok":true}`
	cases := []struct {
		name, ae, body string
		h              http.Handler
	}{
		{"small body", "gzip", small, gzJSONHandler(small)},
		{"no accept-encoding", "", bigJSON(), gzJSONHandler(bigJSON())},
		{"gzip refused with q=0", "gzip;q=0, deflate", bigJSON(), gzJSONHandler(bigJSON())},
		{"identity only", "identity", bigJSON(), gzJSONHandler(bigJSON())},
		{"non-json", "gzip", strings.Repeat("a,b,c\n", 1000), http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "text/csv")
			_, _ = io.WriteString(w, strings.Repeat("a,b,c\n", 1000))
		})},
		{"attachment", "gzip", bigJSON(), http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.Header().Set("Content-Disposition", `attachment; filename="x.json"`)
			_, _ = io.WriteString(w, bigJSON())
		})},
		{"already encoded", "gzip", bigJSON(), http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.Header().Set("Content-Encoding", "br")
			_, _ = io.WriteString(w, bigJSON())
		})},
	}
	for _, c := range cases {
		rec := do(Gzip(c.h), http.MethodGet, c.ae)
		if enc := rec.Header().Get("Content-Encoding"); enc == "gzip" {
			t.Errorf("%s: must not be gzipped", c.name)
		}
		if rec.Body.String() != c.body {
			t.Errorf("%s: body altered", c.name)
		}
	}
}

func TestGzipHEADAndNotModified(t *testing.T) {
	if rec := do(Gzip(gzJSONHandler(bigJSON())), http.MethodHead, "gzip"); rec.Header().Get("Content-Encoding") != "" {
		t.Fatal("HEAD must not be compressed")
	}
	h := Gzip(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusNotModified)
	}))
	rec := do(h, http.MethodGet, "gzip")
	if rec.Code != http.StatusNotModified || rec.Header().Get("Content-Encoding") != "" || rec.Body.Len() != 0 {
		t.Fatalf("304 mangled: %d %v", rec.Code, rec.Header())
	}
}

func TestGzipKeepsErrorStatusAndCORS(t *testing.T) {
	body := `{"error":"` + strings.Repeat("x", 2000) + `"}`
	inner := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusBadRequest)
		_, _ = io.WriteString(w, body)
	})
	h := CORS(Gzip(inner))
	req := httptest.NewRequest(http.MethodGet, "/api/v1/x", nil)
	req.Header.Set("Origin", "https://www.data.sw-point.com")
	req.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest || rec.Header().Get("Content-Encoding") != "gzip" {
		t.Fatalf("code=%d headers=%v", rec.Code, rec.Header())
	}
	if rec.Header().Get("Access-Control-Allow-Origin") != "https://www.data.sw-point.com" {
		t.Fatalf("CORS lost: %v", rec.Header())
	}
	if !strings.Contains(rec.Header().Get("Access-Control-Expose-Headers"), "ETag") {
		t.Fatal("expose headers lost")
	}
	if gunzip(t, rec.Body.Bytes()) != body {
		t.Fatal("body mismatch")
	}
}

func TestGzipPreflightUntouched(t *testing.T) {
	h := CORS(Gzip(gzJSONHandler(bigJSON())))
	req := httptest.NewRequest(http.MethodOptions, "/api/v1/x", nil)
	req.Header.Set("Origin", "https://www.data.sw-point.com")
	req.Header.Set("Access-Control-Request-Method", "GET")
	req.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Header().Get("Access-Control-Allow-Origin") == "" || rec.Header().Get("Content-Encoding") != "" {
		t.Fatalf("preflight: %d %v", rec.Code, rec.Header())
	}
}

func TestGzipWithETagKeepsRevalidation(t *testing.T) {
	h := Gzip(ETag(gzJSONHandler(bigJSON())))
	first := do(h, http.MethodGet, "gzip")
	tag := first.Header().Get("ETag")
	if tag == "" || first.Header().Get("Content-Encoding") != "gzip" {
		t.Fatalf("headers=%v", first.Header())
	}
	req := httptest.NewRequest(http.MethodGet, "/api/v1/x", nil)
	req.Header.Set("Accept-Encoding", "gzip")
	req.Header.Set("If-None-Match", tag) // browsers echo the (weak) tag they were given
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusNotModified || rec.Body.Len() != 0 || rec.Header().Get("Content-Encoding") != "" {
		t.Fatalf("expected clean 304, got %d %v", rec.Code, rec.Header())
	}
}

type flushRecorder struct {
	*httptest.ResponseRecorder
	flushes int
}

func (f *flushRecorder) Flush() { f.flushes++; f.ResponseRecorder.Flush() }

func TestGzipStreamingFlush(t *testing.T) {
	// Flush before the size is known: streams uncompressed, each chunk delivered at once.
	h := Gzip(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"a":1}`+"\n")
		w.(http.Flusher).Flush()
		_, _ = io.WriteString(w, `{"a":2}`+"\n")
		w.(http.Flusher).Flush()
	}))
	req := httptest.NewRequest(http.MethodGet, "/api/v1/x", nil)
	req.Header.Set("Accept-Encoding", "gzip")
	rec := &flushRecorder{ResponseRecorder: httptest.NewRecorder()}
	h.ServeHTTP(rec, req)
	if rec.flushes != 2 || rec.Body.String() != "{\"a\":1}\n{\"a\":2}\n" || rec.Header().Get("Content-Encoding") != "" {
		t.Fatalf("flushes=%d body=%q hdr=%v", rec.flushes, rec.Body.String(), rec.Header())
	}

	// Flush after a large write: the gzip stream is flushed and still decodes.
	big := bigJSON()
	h = Gzip(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, big)
		w.(http.Flusher).Flush()
		_, _ = io.WriteString(w, "\n")
	}))
	rec = &flushRecorder{ResponseRecorder: httptest.NewRecorder()}
	h.ServeHTTP(rec, req)
	if rec.Header().Get("Content-Encoding") != "gzip" || rec.flushes != 1 {
		t.Fatalf("flushes=%d hdr=%v", rec.flushes, rec.Header())
	}
	if gunzip(t, rec.Body.Bytes()) != big+"\n" {
		t.Fatal("streamed gzip body mismatch")
	}
}

func TestAcceptsGzip(t *testing.T) {
	for ae, want := range map[string]bool{
		"gzip": true, "GZIP": true, "br, gzip;q=0.5": true, "*": true, "*;q=0": false,
		"gzip;q=0": false, "identity": false, "": false, "*, gzip;q=0": false, "deflate": false,
	} {
		h := http.Header{}
		if ae != "" {
			h.Set("Accept-Encoding", ae)
		}
		if got := acceptsGzip(h); got != want {
			t.Errorf("%q: got %v want %v", ae, got, want)
		}
	}
}
