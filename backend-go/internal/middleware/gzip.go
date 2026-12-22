package middleware

import (
	"bytes"
	"compress/gzip"
	"net/http"
	"strconv"
	"strings"
	"sync"
)

// gzipMinBytes is the smallest JSON body worth compressing; smaller bodies are sent as they are.
const gzipMinBytes = 1024

const gzipLevel = 5

var gzipWriters = sync.Pool{New: func() any {
	zw, _ := gzip.NewWriterLevel(nil, gzipLevel)
	return zw
}}

// Gzip compresses JSON responses of at least 1 KB for clients that send Accept-Encoding: gzip.
//
// Place it outside ETag (the ETag is hashed over the uncompressed body, then the body is
// compressed) and inside CORS (CORS headers are applied by the wrapped writer on WriteHeader).
// It leaves alone: non-JSON bodies, file downloads (Content-Disposition), responses that already
// have a Content-Encoding, HEAD, 1xx/204/304, range responses, and handlers that Flush before the
// size is known (those stream uncompressed, unchanged from today).
func Gzip(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodHead || r.Method == http.MethodOptions || !acceptsGzip(r.Header) {
			next.ServeHTTP(w, r)
			return
		}
		gw := &gzipResponseWriter{ResponseWriter: w}
		defer gw.finish()
		next.ServeHTTP(gw, r)
	})
}

type gzipMode int

const (
	gzipUndecided gzipMode = iota
	gzipPassthrough
	gzipCompress
)

type gzipResponseWriter struct {
	http.ResponseWriter
	mode        gzipMode
	status      int
	wroteHeader bool
	buf         bytes.Buffer
	zw          *gzip.Writer
}

func (g *gzipResponseWriter) Unwrap() http.ResponseWriter { return g.ResponseWriter }

func (g *gzipResponseWriter) WriteHeader(code int) {
	if g.wroteHeader {
		return
	}
	g.wroteHeader = true
	g.status = code
	if !g.eligible(code) {
		g.passthrough()
		return
	}
	if cl := g.Header().Get("Content-Length"); cl != "" {
		if n, err := strconv.Atoi(cl); err != nil || n < gzipMinBytes {
			g.passthrough()
			return
		}
	}
	// The status is sent once the size is known (first Write past the threshold, Flush or finish).
}

func (g *gzipResponseWriter) eligible(code int) bool {
	if code < 200 || code == http.StatusNoContent || code == http.StatusNotModified || code == http.StatusPartialContent {
		return false
	}
	h := g.Header()
	if h.Get("Content-Encoding") != "" || h.Get("Content-Range") != "" || h.Get("Content-Disposition") != "" {
		return false
	}
	return isJSON(h.Get("Content-Type"))
}

func (g *gzipResponseWriter) Write(b []byte) (int, error) {
	if !g.wroteHeader {
		if g.Header().Get("Content-Type") == "" {
			g.Header().Set("Content-Type", http.DetectContentType(b))
		}
		g.WriteHeader(http.StatusOK)
	}
	switch g.mode {
	case gzipPassthrough:
		return g.ResponseWriter.Write(b)
	case gzipCompress:
		return g.zw.Write(b)
	}
	if g.buf.Len()+len(b) < gzipMinBytes {
		return g.buf.Write(b)
	}
	g.startCompress()
	if g.buf.Len() > 0 {
		if _, err := g.zw.Write(g.buf.Bytes()); err != nil {
			return 0, err
		}
		g.buf.Reset()
	}
	return g.zw.Write(b)
}

func (g *gzipResponseWriter) startCompress() {
	h := g.Header()
	h.Del("Content-Length")
	h.Set("Content-Encoding", "gzip")
	addVary(h, "Accept-Encoding")
	if tag := h.Get("ETag"); tag != "" && !strings.HasPrefix(tag, "W/") {
		h.Set("ETag", "W/"+tag) // the representation differs byte-for-byte from the uncompressed one
	}
	g.ResponseWriter.WriteHeader(g.status)
	zw := gzipWriters.Get().(*gzip.Writer)
	zw.Reset(g.ResponseWriter)
	g.zw = zw
	g.mode = gzipCompress
}

func (g *gzipResponseWriter) passthrough() {
	if isJSON(g.Header().Get("Content-Type")) {
		addVary(g.Header(), "Accept-Encoding")
	}
	g.ResponseWriter.WriteHeader(g.status)
	if g.buf.Len() > 0 {
		_, _ = g.ResponseWriter.Write(g.buf.Bytes())
		g.buf.Reset()
	}
	g.mode = gzipPassthrough
}

// Flush keeps streaming handlers working: an undecided response is sent as it is (uncompressed),
// a compressed one is flushed through the gzip stream.
func (g *gzipResponseWriter) Flush() {
	if !g.wroteHeader {
		g.WriteHeader(http.StatusOK)
	}
	if g.mode == gzipUndecided {
		g.passthrough()
	}
	if g.mode == gzipCompress {
		_ = g.zw.Flush()
	}
	if f, ok := g.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (g *gzipResponseWriter) finish() {
	switch g.mode {
	case gzipUndecided:
		if !g.wroteHeader {
			return // handler wrote nothing; net/http sends the implicit 200
		}
		g.passthrough()
	case gzipCompress:
		_ = g.zw.Close()
		g.zw.Reset(nil)
		gzipWriters.Put(g.zw)
		g.zw = nil
	}
}

func addVary(h http.Header, token string) {
	for _, v := range h.Values("Vary") {
		for _, part := range strings.Split(v, ",") {
			if strings.EqualFold(strings.TrimSpace(part), token) {
				return
			}
		}
	}
	h.Add("Vary", token)
}

// acceptsGzip reports whether Accept-Encoding allows gzip (q > 0, or "*" with q > 0 and no
// explicit gzip entry).
func acceptsGzip(h http.Header) bool {
	explicit, star := -1.0, -1.0
	for _, v := range h.Values("Accept-Encoding") {
		for _, part := range strings.Split(v, ",") {
			name, q := parseEncoding(part)
			switch name {
			case "gzip", "x-gzip":
				explicit = q
			case "*":
				star = q
			}
		}
	}
	if explicit >= 0 {
		return explicit > 0
	}
	return star > 0
}

func parseEncoding(part string) (string, float64) {
	fields := strings.Split(part, ";")
	name := strings.ToLower(strings.TrimSpace(fields[0]))
	q := 1.0
	for _, p := range fields[1:] {
		p = strings.TrimSpace(p)
		if len(p) > 2 && (p[0] == 'q' || p[0] == 'Q') && p[1] == '=' {
			if f, err := strconv.ParseFloat(strings.TrimSpace(p[2:]), 64); err == nil {
				q = f
			}
		}
	}
	return name, q
}
