package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestTracesFlushAfterTheHandlerAndBeforeTheResponseEnds(t *testing.T) {
	var order []string
	h := flushTracesBeforeResponse(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		order = append(order, "handler")
		w.WriteHeader(http.StatusNoContent)
	}), func() { order = append(order, "flush") })
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/api/v1/posts", nil))
	if len(order) != 2 || order[0] != "handler" || order[1] != "flush" {
		t.Fatalf("order = %v, want handler then flush", order)
	}
}

func TestProbesAreNotFlushed(t *testing.T) {
	flushed := 0
	h := flushTracesBeforeResponse(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}), func() { flushed++ })
	for _, path := range []string{"/health", "/ready", "/version"} {
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, path, nil))
	}
	if flushed != 0 {
		t.Fatalf("flushed %d times for probes, want 0", flushed)
	}
}
