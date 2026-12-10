package middleware

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func TestRequestLineLevelFollowsTheStatus(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	cases := []struct {
		method string
		status int
		want   string
	}{
		{http.MethodGet, http.StatusOK, "INFO"},
		{http.MethodPost, http.StatusNoContent, "INFO"},
		{http.MethodGet, http.StatusFound, "INFO"},
		{http.MethodOptions, http.StatusNoContent, "DEBUG"},
		{http.MethodOptions, http.StatusForbidden, "WARN"},
		{http.MethodGet, http.StatusUnauthorized, "WARN"},
		{http.MethodGet, http.StatusNotFound, "WARN"},
		{http.MethodPost, http.StatusInternalServerError, "ERROR"},
		{http.MethodGet, http.StatusBadGateway, "ERROR"},
	}
	for _, c := range cases {
		var out bytes.Buffer
		slog.SetDefault(slog.New(slog.NewJSONHandler(&out, &slog.HandlerOptions{Level: slog.LevelDebug})))
		h := Logger(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(c.status) }))
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(c.method, "/api/v1/things", nil))
		var line struct {
			Level  string `json:"level"`
			Msg    string `json:"msg"`
			Status int    `json:"status"`
		}
		if err := json.Unmarshal(out.Bytes(), &line); err != nil {
			t.Fatalf("%s %d: request line is not one JSON record: %v", c.method, c.status, err)
		}
		if line.Msg != "request" || line.Status != c.status || line.Level != c.want {
			t.Fatalf("%s %d: got level %s msg %q status %d, want level %s", c.method, c.status, line.Level, line.Msg, line.Status, c.want)
		}
	}
}

func TestHealthChecksWriteNoRequestLine(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	var out bytes.Buffer
	slog.SetDefault(slog.New(slog.NewJSONHandler(&out, &slog.HandlerOptions{Level: slog.LevelDebug})))
	h := Logger(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusServiceUnavailable) }))
	for _, path := range []string{"/health", "/ready"} {
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, path, nil))
	}
	if out.Len() != 0 {
		t.Fatalf("health checks wrote request lines: %q", out.String())
	}
}

// A signed-in request logs its account id and never the email; an anonymous
// one has no account_id field.
func TestRequestLineLogsTheAccountIDNeverTheEmail(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	signedIn := Logger(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = WithPrincipal(r.Context(), &repository.Principal{AccountID: "acc-123", Email: "ada@example.com"})
		w.WriteHeader(http.StatusOK)
	}))
	anonymous := Logger(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) }))
	for _, c := range []struct {
		name    string
		h       http.Handler
		account string
	}{{"signed in", signedIn, "acc-123"}, {"anonymous", anonymous, ""}} {
		var out bytes.Buffer
		slog.SetDefault(slog.New(slog.NewJSONHandler(&out, nil)))
		c.h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/api/v1/things", nil))
		var line map[string]any
		if err := json.Unmarshal(out.Bytes(), &line); err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		got, has := line["account_id"]
		if c.account == "" && has || c.account != "" && got != c.account {
			t.Errorf("%s: account_id %v (present %v), want %q", c.name, got, has, c.account)
		}
		if strings.Contains(out.String(), "ada@example.com") {
			t.Errorf("%s: request line carries the email: %s", c.name, out.String())
		}
	}
}
