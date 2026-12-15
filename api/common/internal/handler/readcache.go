package handler

import (
	"bytes"
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
)

// CachedRead decorates a read handler with the Valkey read cache (N280). The
// answer is kept per viewer (a reader who is not signed in shares one key), and
// only a 200 is kept. A reader who is not signed in is still counted against
// the public-read limit before a cached answer is served. The router wraps
// every public read in it, and router.TestEveryPublicReadIsCachedOrExempt
// fails the build for one that skips it.
func (h *Handlers) CachedRead(kind string, ttl time.Duration, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		cache := h.ReadCache()
		if cache == nil || r.Method != http.MethodGet {
			next(w, r)
			return
		}
		viewer := ""
		if p := principal(r); p != nil {
			viewer = p.AccountID
		}
		// Everything the answer can depend on besides the viewer: the path, the query, and the capability headers.
		params := r.URL.EscapedPath() + "?" + r.URL.Query().Encode() + "|" +
			r.Header.Get(capability.StoreHeader) + "|" + r.Header.Get(capability.HandlesHeader)
		look := cache.Get(r.Context(), kind, viewer, params)
		if look.Hit {
			if viewer == "" {
				if err := h.S.TakePublicRead(r.Context(), h.anonymousSource(r)); err != nil {
					fail(w, r, err)
					return
				}
				w.Header().Set("Cache-Control", "no-store")
			}
			w.Header().Set("Content-Type", "application/json")
			w.Header().Set("X-Read-Cache", "hit")
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write(look.Body)
			return
		}
		state := "miss"
		if !look.Usable() {
			state = "bypass"
		}
		w.Header().Set("X-Read-Cache", state)
		rec := &recorder{ResponseWriter: w}
		next(rec, r)
		if rec.status == http.StatusOK && look.Usable() && !rec.over {
			cache.Put(r.Context(), look, ttl, rec.body.Bytes())
		}
	}
}

// recorder passes a response through and keeps its body for the cache.
type recorder struct {
	http.ResponseWriter
	status int
	body   bytes.Buffer
	over   bool
}

func (c *recorder) WriteHeader(code int) {
	if c.status == 0 {
		c.status = code
	}
	c.ResponseWriter.WriteHeader(code)
}

func (c *recorder) Write(b []byte) (int, error) {
	if c.status == 0 {
		c.status = http.StatusOK
	}
	if c.body.Len()+len(b) > maxCachedBody {
		c.over = true
	} else {
		c.body.Write(b)
	}
	return c.ResponseWriter.Write(b)
}

func (c *recorder) Flush() {
	if f, ok := c.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (c *recorder) Unwrap() http.ResponseWriter { return c.ResponseWriter }

const maxCachedBody = 512 << 10

// ReadCache is the Valkey read cache; nil where Valkey is off.
func (h *Handlers) ReadCache() *readcache.Cache {
	if h.S == nil {
		return nil
	}
	return h.S.ReadCache
}
