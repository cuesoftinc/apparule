package middleware

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRequestLevel(t *testing.T) {
	cases := []struct {
		method, route string
		status        int
		want          slog.Level
	}{
		{"GET", "", 404, slog.LevelInfo},
		{"GET", "GET /api/v1/orders/{id}", 404, slog.LevelWarn},
		{"POST", "POST /webhooks/payments", 401, slog.LevelWarn},
		{"GET", "", 500, slog.LevelError},
		{"OPTIONS", "", 204, slog.LevelDebug},
		{"GET", "GET /x", 200, slog.LevelInfo},
	}
	for _, c := range cases {
		if got := requestLevel(c.method, c.status, c.route); got != c.want {
			t.Errorf("%s %q %d: %v want %v", c.method, c.route, c.status, got, c.want)
		}
	}
}

func TestOnlyAnUnmatchedNotFoundIsDemotedToInfo(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	mux := http.NewServeMux()
	mux.Handle("GET /api/v1/orders/{id}", Route(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNotFound) })))
	h := Logger(mux)
	for path, want := range map[string]string{"/api/v1/orders/42": "WARN", "/.env": "INFO"} {
		var out bytes.Buffer
		slog.SetDefault(slog.New(slog.NewJSONHandler(&out, &slog.HandlerOptions{Level: slog.LevelDebug})))
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, path, nil))
		var line struct{ Level, Route string }
		if err := json.Unmarshal(out.Bytes(), &line); err != nil {
			t.Fatal(err)
		}
		if line.Level != want {
			t.Errorf("404 on %s (route %q): level %s want %s", path, line.Route, line.Level, want)
		}
	}
}
