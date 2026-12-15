package router

import (
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
)

var wildcard = regexp.MustCompile(`\{[a-z_]+(\.\.\.)?\}`)

// publicReads are the GET routes the session middleware lets through without a session.
func publicReads(t *testing.T) map[string]bool {
	t.Helper()
	out := map[string]bool{}
	for pattern := range apiRoutes(&handler.Handlers{}) {
		method, path, _ := strings.Cut(pattern, " ")
		if method != http.MethodGet {
			continue
		}
		r := httptest.NewRequest(method, wildcard.ReplaceAllString(path, "x"), nil)
		if middleware.AnonymousRead(r) {
			out[pattern] = true
		}
	}
	return out
}

// A read anyone may call is hot by nature, so a new one must go through the Valkey read cache or say why not.
func TestEveryPublicReadIsCachedOrExempt(t *testing.T) {
	public := publicReads(t)
	if len(public) < 5 {
		t.Fatalf("found only %d public reads: the check is not looking", len(public))
	}
	for pattern := range public {
		_, cached := cachedReads[pattern]
		_, exempt := uncachedPublicReads[pattern]
		switch {
		case cached && exempt:
			t.Errorf("%s is both cached and exempt", pattern)
		case !cached && !exempt:
			t.Errorf("%s is readable without signing in but is neither in cachedReads nor in uncachedPublicReads (router/readcache.go): wrap it in the read cache, or say why not", pattern)
		}
	}
	for pattern, why := range uncachedPublicReads {
		if !public[pattern] {
			t.Errorf("%s is listed as an uncached public read but is not one any more", pattern)
		}
		if strings.TrimSpace(why) == "" {
			t.Errorf("%s has no reason", pattern)
		}
	}
}

func TestCachedReadsAreRoutes(t *testing.T) {
	routes := apiRoutes(&handler.Handlers{}) // panics on a cached pattern that is not a route
	for pattern := range cachedReads {
		if !strings.HasPrefix(pattern, "GET ") || routes[pattern] == nil {
			t.Errorf("%s is not a GET route", pattern)
		}
	}
}
