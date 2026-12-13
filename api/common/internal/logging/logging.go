// Package logging builds the service's stdout logger and starts its Datadog tracer.
package logging

import (
	"io"
	"log/slog"
	"os"
	"strings"

	"github.com/DataDog/dd-trace-go/v2/ddtrace/tracer"
	"github.com/cuesoftinc/observability/go/ddlog"
	"github.com/cuesoftinc/observability/go/env"
	obslog "github.com/cuesoftinc/observability/go/logging"
	"github.com/cuesoftinc/observability/go/obs"
)

// Datadog service names: one per Cloud Run service, since common's image also runs the live provider.
const (
	ServiceCommon       = "apparule-api-common"
	ServiceLiveProvider = "apparule-api-live-provider"
)

// New returns a logger emitting the shared OTel record, one JSON line led by Cloud Logging's severity,
// filtered at level (LOG_LEVEL; info when unset) and correlated to the active span.
func New(w io.Writer, level, service string) *slog.Logger {
	return obs.NewLogger(obslog.HandlerOptions{
		Level:   ParseLevel(level),
		Service: service,
		Env:     Env(),
		Version: Version(),
		Writer:  w,
	})
}

// ParseLevel reads debug, info, warn or error; anything else is info.
func ParseLevel(level string) slog.Level {
	switch strings.ToLower(strings.TrimSpace(level)) {
	case "debug":
		return slog.LevelDebug
	case "warn", "warning":
		return slog.LevelWarn
	case "error":
		return slog.LevelError
	default:
		return slog.LevelInfo
	}
}

// Env is development, staging or production: DD_ENV, then APP_ENV, then the GCP project; development when none says.
func Env() string {
	explicit := strings.TrimSpace(os.Getenv("DD_ENV"))
	if explicit == "" {
		explicit = strings.TrimSpace(os.Getenv("APP_ENV"))
	}
	return env.Resolve(env.Input{
		Explicit:  explicit,
		ProjectID: firstSet("GOOGLE_CLOUD_PROJECT", "GCP_PROJECT_ID", "GCLOUD_PROJECT"),
	})
}

// Version is the release CI stamps as DD_VERSION; empty when unset.
func Version() string { return strings.TrimSpace(os.Getenv("DD_VERSION")) }

// Commit is the commit CI stamps as DD_GIT_COMMIT_SHA; empty when unset.
func Commit() string { return strings.TrimSpace(os.Getenv("DD_GIT_COMMIT_SHA")) }

func firstSet(names ...string) string {
	for _, name := range names {
		if v := strings.TrimSpace(os.Getenv(name)); v != "" {
			return v
		}
	}
	return ""
}

// Setup makes the contract logger the process default, routes the tracer's own messages through it,
// starts the Datadog tracer for service and returns the function that flushes it.
// A tracer that fails to start is a warning: the service runs untraced.
func Setup(service string) (log *slog.Logger, stop func()) {
	log = New(os.Stdout, os.Getenv("LOG_LEVEL"), service)
	slog.SetDefault(log)
	tracer.UseLogger(ddlog.New(log))
	if err := obs.Init(obs.Options{Service: service, Env: Env(), Version: Version()}); err != nil {
		log.Warn("datadog tracer init failed", "event", "dd.tracer_init_failed", "error", err)
	}
	return log, obs.Stop
}
