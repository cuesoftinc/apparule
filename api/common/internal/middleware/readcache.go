package middleware

import (
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
)

// Invalidation is what a successful write does to the read cache (N280).
type Invalidation int

const (
	// KeepsCache: the write cannot change the feed, explore, a profile or a post.
	KeepsCache Invalidation = iota
	// DropsViewer: only the signed-in writer's own view changes at once (their like, save, Not interested);
	// other people's counts catch up on the entry's TTL.
	DropsViewer
	// DropsContent: anything else drops every cached read, so a deleted post, an edited profile, a follow, a
	// block, a moderation decision or a withdrawn consent is gone from the next read for everyone.
	DropsContent
)

// keepsCache are the first path segments of writes that cannot change a cached read. Anything not listed
// drops the content generation, so a new write route is safe until someone proves it can be exempt.
var keepsCache = map[string]bool{
	"auth": true, "ads": true, "conversations": true, "events": true, "event-invites": true, "ticket-tiers": true,
	"bookings": true, "notifications": true, "sessions": true, "client-copy": true,
	"client-consent": true, "wholesale-orders": true, "wholesale-inquiries": true, "sample-requests": true,
	"instance-requests": true, "realtime": true,
}

// keepsCacheUnderMe are the /me/ writes that cannot change a cached read: devices, captures and the body vault.
var keepsCacheUnderMe = map[string]bool{"devices": true, "sessions": true, "body": true}

// viewerActions are the last segments of /posts/{id}/<action> and /comments/{id}/<action> that change only the writer's view.
var viewerActions = map[string]bool{"like": true, "save": true, "not-interested": true, "share": true, "views": true, "comments": true}

// InvalidationFor classifies a write by method and path under /api/v1/.
func InvalidationFor(method, path string) Invalidation {
	switch method {
	case http.MethodGet, http.MethodHead, http.MethodOptions:
		return KeepsCache
	}
	rest := strings.TrimPrefix(path, "/api/v1/")
	parts := strings.Split(strings.Trim(rest, "/"), "/")
	switch {
	case parts[0] == "events" && len(parts) > 2 && parts[2] == "tickets":
		return DropsContent // a ticket can unlock a ticket-only replay for its buyer
	case keepsCache[parts[0]]:
		return KeepsCache
	case parts[0] == "me" && len(parts) > 1 && keepsCacheUnderMe[parts[1]]:
		return KeepsCache
	case (parts[0] == "posts" || parts[0] == "comments") && len(parts) == 3 && viewerActions[parts[2]]:
		return DropsViewer
	}
	return DropsContent
}

// InvalidateReadCache drops what a write made stale before its response starts,
// so the writer's next read is never served from before the write. It sits
// inside authentication: the viewer drop needs the principal.
func InvalidateReadCache(cache *readcache.Cache) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		if cache == nil {
			return next
		}
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			what := InvalidationFor(r.Method, r.URL.Path)
			if what == KeepsCache {
				next.ServeHTTP(w, r)
				return
			}
			dw := &dropWriter{ResponseWriter: w, drop: func() {
				switch what {
				case DropsContent:
					cache.BumpContent(r.Context())
				case DropsViewer:
					if p := PrincipalFrom(r.Context()); p != nil {
						cache.BumpViewer(r.Context(), p.AccountID)
					}
				}
			}}
			next.ServeHTTP(dw, r)
			dw.commit(http.StatusOK) // a handler that wrote nothing answered 200
		})
	}
}

// dropWriter runs drop once, ahead of the first byte of a response that is not an error.
type dropWriter struct {
	http.ResponseWriter
	drop func()
	done bool
}

func (d *dropWriter) commit(code int) {
	if !d.done {
		d.done = true
		if code < http.StatusBadRequest {
			d.drop()
		}
	}
}

func (d *dropWriter) WriteHeader(code int) {
	d.commit(code)
	d.ResponseWriter.WriteHeader(code)
}

func (d *dropWriter) Write(b []byte) (int, error) {
	d.commit(http.StatusOK)
	return d.ResponseWriter.Write(b)
}

func (d *dropWriter) Flush() {
	d.commit(http.StatusOK)
	if f, ok := d.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (d *dropWriter) Unwrap() http.ResponseWriter { return d.ResponseWriter }
