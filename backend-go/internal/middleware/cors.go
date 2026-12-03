package middleware

import (
	"log"
	"net/http"
	"strings"
)

const (
	corsAllowMethods  = "GET, POST, PUT, PATCH, DELETE, OPTIONS"
	corsAllowHeaders  = "Accept, Content-Type, Content-Length, Accept-Encoding, X-CSRF-Token, Authorization, X-Tenant-ID, X-Retail-Chain, X-AI-Tier, X-Period-Date, X-Simulated-Role, X-Assigned-Chain, X-Assigned-Region, X-Tashil-Async, If-None-Match"
	corsExposeHeaders = "Content-Length, Content-Disposition, Content-Type, X-Data-Quality-Version, ETag"
	corsMaxAge        = "86400"
)

// CORSAllowedOrigins are the production web app origins that may call the API from a browser.
var CORSAllowedOrigins = []string{
	"https://www.data.sw-point.com",
	"https://data.sw-point.com",
	"https://tashil-data-sharing.web.app",
}

type corsPolicy map[string]bool

func newCORSPolicy(extra []string) corsPolicy {
	p := corsPolicy{}
	for _, o := range append(append([]string{}, CORSAllowedOrigins...), extra...) {
		if o = strings.TrimRight(strings.TrimSpace(o), "/"); o != "" {
			p[strings.ToLower(o)] = true
		}
	}
	return p
}

func (p corsPolicy) allows(origin string) bool {
	return origin != "" && p[strings.ToLower(origin)]
}

// apply stamps the browser CORS policy onto h for origin. Call before every WriteHeader so error
// responses, panics, and handlers that clear headers stay readable from Flutter Web (otherwise the
// browser surfaces a CORS failure instead of the real status). Origins outside the allow-list get
// no Access-Control-Allow-Origin, so the browser refuses to expose the response.
func (p corsPolicy) apply(h http.Header, origin string) {
	addVaryOrigin(h)
	if !p.allows(origin) {
		return
	}
	h.Set("Access-Control-Allow-Origin", origin)
	h.Set("Access-Control-Allow-Methods", corsAllowMethods)
	h.Set("Access-Control-Allow-Headers", corsAllowHeaders)
	h.Set("Access-Control-Expose-Headers", corsExposeHeaders)
	h.Set("Access-Control-Max-Age", corsMaxAge)
}

// addVaryOrigin adds Origin to Vary once, keeping values other middleware set (ETag varies on
// Authorization).
func addVaryOrigin(h http.Header) {
	for _, v := range h.Values("Vary") {
		for _, part := range strings.Split(v, ",") {
			if strings.EqualFold(strings.TrimSpace(part), "Origin") {
				return
			}
		}
	}
	h.Add("Vary", "Origin")
}

// corsWriter re-applies CORS headers on every WriteHeader/Write so downstream middleware
// or handlers cannot drop Access-Control-Allow-Origin on 4xx/5xx paths.
type corsWriter struct {
	http.ResponseWriter
	policy      corsPolicy
	origin      string
	wroteHeader bool
}

func (c *corsWriter) applyOnce() {
	c.policy.apply(c.ResponseWriter.Header(), c.origin)
}

func (c *corsWriter) WriteHeader(code int) {
	c.applyOnce()
	c.wroteHeader = true
	c.ResponseWriter.WriteHeader(code)
}

func (c *corsWriter) Write(b []byte) (int, error) {
	if !c.wroteHeader {
		c.applyOnce()
		c.wroteHeader = true
	}
	return c.ResponseWriter.Write(b)
}

func (c *corsWriter) Flush() {
	if f, ok := c.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

// CORS handles Cross-Origin Resource Sharing for Flutter Web clients. Only CORSAllowedOrigins plus
// extraOrigins (e.g. a local dev server) are allowed. OPTIONS is answered here (no auth / data
// gate): 204 for an allowed origin, 403 otherwise. All other responses — including auth errors,
// 5xx, and recovered panics — keep Access-Control-Allow-Origin for allowed origins.
func CORS(next http.Handler, extraOrigins ...string) http.Handler {
	policy := newCORSPolicy(extraOrigins)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := strings.TrimSpace(r.Header.Get("Origin"))
		cw := &corsWriter{ResponseWriter: w, policy: policy, origin: origin}
		cw.applyOnce()

		if r.Method == http.MethodOptions {
			if origin != "" && !policy.allows(origin) {
				cw.WriteHeader(http.StatusForbidden)
				return
			}
			cw.WriteHeader(http.StatusNoContent)
			return
		}

		defer func() {
			if rec := recover(); rec != nil {
				log.Printf("[cors] panic recovered: %v", rec)
				if !cw.wroteHeader {
					cw.Header().Set("Content-Type", "application/json")
					cw.WriteHeader(http.StatusInternalServerError)
					_, _ = cw.Write([]byte(`{"error":"internal server error"}`))
				}
			}
		}()

		next.ServeHTTP(cw, r)
	})
}
