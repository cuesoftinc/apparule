// Package middleware: request id, structured logs, panic recovery, the CORS
// contract (engineering.md §CORS), and auth with the principal (§2).
package middleware

import (
	"context"
	"log/slog"
	"net/http"
	"runtime/debug"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
)

type ctxKey int

const requestIDKey ctxKey = iota

func Chain(h http.Handler, mws ...func(http.Handler) http.Handler) http.Handler {
	for i := len(mws) - 1; i >= 0; i-- {
		h = mws[i](h)
	}
	return h
}

func RequestID(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id := r.Header.Get("X-Request-Id")
		if id == "" || len(id) > 64 {
			id = uuid.NewString()
		}
		w.Header().Set("X-Request-Id", id)
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), requestIDKey, id)))
	})
}

type statusWriter struct {
	http.ResponseWriter
	status int
}

func (s *statusWriter) WriteHeader(code int) {
	s.status = code
	s.ResponseWriter.WriteHeader(code)
}

// Logger writes one line per request: ids and timings only, never bodies,
// query strings or a credential in the path (the never-log list,
// engineering.md §5). A signed-in request adds its account id, never the email. The route is the matched template (Route); the path
// fills it in without the secret values.
func Logger(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		sw := &statusWriter{ResponseWriter: w, status: http.StatusOK}
		ctx, rt := withRoute(r.Context())
		next.ServeHTTP(sw, r.WithContext(ctx))
		if r.URL.Path == "/health" || r.URL.Path == "/ready" {
			return
		}
		matched := r
		if rt.r != nil {
			matched = rt.r
		}
		route, path := RouteOf(matched)
		attrs := []any{"method", r.Method, "route", route, "path", path, "status", sw.status,
			"ms", time.Since(start).Milliseconds(), "request_id", r.Context().Value(requestIDKey)}
		if rt.account != "" {
			attrs = append(attrs, "account_id", rt.account)
		}
		slog.Log(r.Context(), requestLevel(r.Method, sw.status, route), "request", attrs...)
	})
}

// requestLevel: a 5xx is an error, a 4xx a warning, a CORS preflight debug and any other request info;
// a 404 on no route is a scanner probe and info.
func requestLevel(method string, status int, route string) slog.Level {
	switch {
	case status == http.StatusNotFound && route == "":
		return slog.LevelInfo
	case status >= http.StatusInternalServerError:
		return slog.LevelError
	case status >= http.StatusBadRequest:
		return slog.LevelWarn
	case method == http.MethodOptions:
		return slog.LevelDebug
	default:
		return slog.LevelInfo
	}
}

func Recover(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if v := recover(); v != nil {
				slog.Error("panic", "value", v, "stack", string(debug.Stack()))
				w.Header().Set("Content-Type", "application/json")
				w.WriteHeader(http.StatusInternalServerError)
				_, _ = w.Write([]byte(`{"error":{"code":"internal","message":"Something went wrong","details":{}}}`))
			}
		}()
		next.ServeHTTP(w, r)
	})
}

// CORS echoes the Origin only when allowlisted; credentials allowed for the session cookie.
func CORS(origins []string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			origin := r.Header.Get("Origin")
			w.Header().Add("Vary", "Origin")
			if origin != "" && slices.Contains(origins, origin) {
				h := w.Header()
				h.Set("Access-Control-Allow-Origin", origin)
				h.Set("Access-Control-Allow-Credentials", "true")
				h.Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
				h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key")
				h.Set("Access-Control-Expose-Headers", "Retry-After, X-Request-Id")
				h.Set("Access-Control-Max-Age", "600")
			}
			if r.Method == http.MethodOptions && r.Header.Get("Access-Control-Request-Method") != "" {
				w.WriteHeader(http.StatusNoContent)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

func bearer(r *http.Request) string {
	token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok {
		return ""
	}
	return strings.TrimSpace(token)
}

// Language carries the language the request's Accept-Language header asks for to the services (i18n.FromContext); a
// request that names none of the five interface languages carries none.
func Language(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if lang := i18n.FromAcceptLanguage(r.Header.Get("Accept-Language")); lang != "" {
			r = r.WithContext(i18n.WithLanguage(r.Context(), lang))
		}
		next.ServeHTTP(w, r)
	})
}
