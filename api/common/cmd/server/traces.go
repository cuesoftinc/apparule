package main

import (
	"net/http"

	"github.com/DataDog/dd-trace-go/v2/ddtrace/tracer"

	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
)

// flushTracesBeforeResponse sends the finished spans while the instance still has CPU (S-14): net/http ends
// the response only after the handler returns, and CPU is throttled once it ends. The span of the request being
// answered closes in the tracer's own wrapper, outside this one, and ships with the next flush.
func flushTracesBeforeResponse(next http.Handler, flush func()) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		next.ServeHTTP(w, r)
		switch r.URL.Path {
		case "/health", "/ready", "/version":
			return
		}
		flush()
	})
}

// flushTracer is the production flush: the finished spans, then the metrics the request or settle emitted.
func flushTracer() {
	tracer.Flush()
	metrics.Flush()
}
