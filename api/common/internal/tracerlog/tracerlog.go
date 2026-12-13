// Package tracerlog routes dd-trace-go's own messages through the contract logger from process start.
// Import it blank from cmd/server; its init must run before the tracer start Orchestrion adds to package main's init.
package tracerlog

import (
	"os"

	"github.com/DataDog/dd-trace-go/v2/ddtrace/tracer"
	"github.com/cuesoftinc/observability/go/ddlog"

	"github.com/cuesoftinc/apparule/api/common/internal/logging"
)

func init() { Install() }

// Install sets the tracer logger from the variables the process starts with; Setup sets it again once main runs.
func Install() {
	tracer.UseLogger(ddlog.New(logging.New(os.Stdout, os.Getenv("LOG_LEVEL"), logging.ServiceCommon)))
}
