package middleware

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// The request line never carries a credential from the path: a parent's
// approval link, a device's push token or a signed ad serve id is logged as
// its route template, and an unmatched path logs a long segment as "*".
func TestRequestLineLogsTheRouteTemplateNotASecretInThePath(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	const secret = "pc1.c2VjcmV0LXRva2VuLXRoYXQtYXBwcm92ZXMtYS1jaGlsZA.ZXhwaXJ5LXNpZ25hdHVyZQ"
	inner := http.NewServeMux()
	for _, p := range []string{
		"GET /api/v1/parent-consent/{token}", "POST /api/v1/parent-consent/{token}",
		"DELETE /api/v1/me/devices/{token}", "GET /api/v1/ads/serves/{serve_id}/why", "GET /api/v1/posts/{id}",
	} {
		inner.Handle(p, Route(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) })))
	}
	outer := http.NewServeMux()
	// As the router does: the /api/v1/ subtree goes through its own handler
	// (auth) before the inner mux matches the route.
	outer.Handle("/api/v1/", Route(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		inner.ServeHTTP(w, r.WithContext(r.Context()))
	})))
	h := Logger(outer)
	cases := []struct{ method, path, route, logged string }{
		{"GET", "/api/v1/parent-consent/" + secret, "GET /api/v1/parent-consent/{token}", "/api/v1/parent-consent/{token}"},
		{"POST", "/api/v1/parent-consent/" + secret, "POST /api/v1/parent-consent/{token}", "/api/v1/parent-consent/{token}"},
		{"DELETE", "/api/v1/me/devices/" + secret, "DELETE /api/v1/me/devices/{token}", "/api/v1/me/devices/{token}"},
		{"GET", "/api/v1/ads/serves/" + secret + "/why", "GET /api/v1/ads/serves/{serve_id}/why", "/api/v1/ads/serves/{serve_id}/why"},
		{"GET", "/api/v1/posts/p1", "GET /api/v1/posts/{id}", "/api/v1/posts/p1"},
		{"GET", "/api/v1/parent-consent/" + secret + "/extra", "", "/api/v1/parent-consent/*/extra"},
	}
	for _, c := range cases {
		var out bytes.Buffer
		slog.SetDefault(slog.New(slog.NewJSONHandler(&out, nil)))
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(c.method, c.path, nil))
		var line struct {
			Route string `json:"route"`
			Path  string `json:"path"`
		}
		if err := json.Unmarshal(out.Bytes(), &line); err != nil {
			t.Fatalf("%s %s: %v %q", c.method, c.path, err, out.String())
		}
		if strings.Contains(out.String(), secret) {
			t.Errorf("%s %s logged the secret: %s", c.method, c.route, out.String())
		}
		if line.Route != c.route || line.Path != c.logged {
			t.Errorf("%s %s: route %q path %q, want %q %q", c.method, c.path, line.Route, line.Path, c.route, c.logged)
		}
	}
}
