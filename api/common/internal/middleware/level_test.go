package middleware

import (
	"log/slog"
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
