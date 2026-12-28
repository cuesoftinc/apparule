package router

import (
	"context"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestReadyReportsTheCacheAndStaysReadyWithoutIt(t *testing.T) {
	m := miniredis.RunT(t)
	host, port, _ := net.SplitHostPort(m.Addr())
	limiter := ratelimit.New(config.Redis{Host: host, Port: port})
	t.Cleanup(func() { _ = limiter.Close() })
	ask := func(l *ratelimit.Limiter) string {
		h := New(&handler.Handlers{S: &service.Services{Limiter: l}}, nil, func(next http.Handler) http.Handler { return next }, nil,
			func(context.Context) error { return nil }, &handler.Jobs{}, nil)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/ready", nil))
		if rec.Code != http.StatusOK {
			t.Fatalf("ready = %d; want 200", rec.Code)
		}
		return strings.TrimSpace(rec.Body.String())
	}
	if got := ask(limiter); got != `{"cache":"up","status":"ready"}` {
		t.Fatalf("with the cache up: %s", got)
	}
	m.Close()
	if got := ask(limiter); got != `{"cache":"down","status":"ready"}` {
		t.Fatalf("with the cache down: %s", got)
	}
	if got := ask(nil); got != `{"status":"ready"}` {
		t.Fatalf("with no cache configured: %s", got)
	}
}
