package router

import (
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// readCache is how a cached read is kept (N280): its kind, which names the
// key, and how long an entry lives. The TTLs are short because other people's
// like and comment counts are not invalidated one by one; every write that can
// change who sees what drops the whole cache (middleware.InvalidateReadCache).
type readCache struct {
	kind string
	ttl  time.Duration
}

// cachedReads are the reads the Valkey cache fronts. The feed is cached inside
// the service instead (service.Feed), because its sponsored cards must be
// picked and counted on every request.
var cachedReads = map[string]readCache{
	"GET /api/v1/explore":                   {"explore", 45 * time.Second},
	"GET /api/v1/posts/{id}":                {"post", 60 * time.Second},
	"GET /api/v1/profiles/{username}":       {"profile", 60 * time.Second},
	"GET /api/v1/profiles/{username}/posts": {"profile_posts", 60 * time.Second},
	"GET /api/v1/public/index":              {"public_index", 300 * time.Second},
}

// uncachedPublicReads are the reads open without signing in that the cache does
// not front, each with the reason. A new public read must be added to
// cachedReads or here (TestEveryPublicReadIsCachedOrExempt).
var uncachedPublicReads = map[string]string{
	"GET /api/v1/posts/{id}/comments":      "a live, paged thread: new comments show at once and it is not one of the hot reads",
	"GET /api/v1/fashion-weeks":            "low traffic event listing",
	"GET /api/v1/fashion-weeks/{slug}":     "low traffic event page",
	"GET /api/v1/events/{id}":              "ticket stock and RSVP counts must be live",
	"GET /api/v1/events/{id}/ticket-tiers": "ticket stock must be live",
}

// withReadCache wraps each cached read in the cache decorator. A pattern that
// is not a route is a mistake the build catches at start.
func withReadCache(h *handler.Handlers, routes map[string]http.HandlerFunc) {
	for pattern, c := range cachedReads {
		next, ok := routes[pattern]
		if !ok {
			panic("router: cached read " + pattern + " is not a route")
		}
		routes[pattern] = h.CachedRead(c.kind, c.ttl, next)
	}
}
