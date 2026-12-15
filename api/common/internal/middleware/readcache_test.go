package middleware

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func TestInvalidationFor(t *testing.T) {
	for _, c := range []struct {
		method, path string
		want         Invalidation
	}{
		{"GET", "/api/v1/posts/1", KeepsCache},
		{"POST", "/api/v1/posts", DropsContent},
		{"PATCH", "/api/v1/posts/1", DropsContent},
		{"DELETE", "/api/v1/posts/1", DropsContent},
		{"PATCH", "/api/v1/me", DropsContent},
		{"POST", "/api/v1/me/deletion", DropsContent},
		{"POST", "/api/v1/follows/ada", DropsContent},
		{"POST", "/api/v1/blocks/1", DropsContent},
		{"POST", "/api/v1/posts/1/repost", DropsContent},
		{"POST", "/api/v1/consent", DropsContent},
		{"POST", "/api/v1/moderation/reports/1/action", DropsContent},
		{"POST", "/api/v1/staff/anything", DropsContent},
		{"POST", "/api/v1/requests/1/review", DropsContent},
		{"POST", "/api/v1/posts/1/like", DropsViewer},
		{"DELETE", "/api/v1/posts/1/save", DropsViewer},
		{"POST", "/api/v1/posts/1/not-interested", DropsViewer},
		{"POST", "/api/v1/posts/1/comments", DropsViewer},
		{"POST", "/api/v1/comments/1/like", DropsViewer},
		{"POST", "/api/v1/events/1/tickets/checkout", DropsContent},
		{"POST", "/api/v1/ticket-orders/1/verify-payment", DropsContent},
		{"POST", "/webhooks/payments", DropsContent},
		{"POST", "/api/v1/auth/logout", KeepsCache},
		{"POST", "/api/v1/conversations/1/messages", KeepsCache},
		{"POST", "/api/v1/me/devices", KeepsCache},
		{"POST", "/api/v1/me/sessions", KeepsCache},
		{"POST", "/api/v1/a-route-nobody-classified", DropsContent}, // unknown writes drop the cache
	} {
		if got := InvalidationFor(c.method, c.path); got != c.want {
			t.Errorf("%s %s = %d, want %d", c.method, c.path, got, c.want)
		}
	}
}

func TestInvalidateReadCacheDropsBeforeTheResponseAndOnlyOnSuccess(t *testing.T) {
	mr := miniredis.RunT(t)
	cache := readcache.New(redis.NewClient(&redis.Options{Addr: mr.Addr()}), "t")
	ctx := context.Background()
	warm := func() { cache.Put(ctx, cache.Get(ctx, "post", "ada", "p"), 0, []byte("x")) }
	hit := func() bool { return cache.Get(ctx, "post", "ada", "p").Hit }

	var gen *int
	handler := InvalidateReadCache(cache)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(*gen)
	}))
	serve := func(method, path string, status int) {
		gen = &status
		r := httptest.NewRequest(method, path, nil).WithContext(WithPrincipal(ctx, &repository.Principal{AccountID: "ada"}))
		handler.ServeHTTP(httptest.NewRecorder(), r)
	}

	warm()
	serve("PATCH", "/api/v1/posts/1", 500)
	serve("PATCH", "/api/v1/posts/1", 422)
	serve("GET", "/api/v1/posts/1", 200)
	serve("POST", "/api/v1/me/devices", 204)
	if !hit() {
		t.Fatal("a failed write, a read, or an exempt write dropped the cache")
	}
	serve("POST", "/api/v1/posts/1/like", 204)
	if hit() {
		t.Fatal("the viewer's own like kept their cached read")
	}
	warm()
	serve("DELETE", "/api/v1/posts/1", 204)
	if hit() {
		t.Fatal("a delete kept the cached read")
	}
}
