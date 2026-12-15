// Package metrics emits the service's own measurements over DogStatsD, the
// path Datadog's serverless-init (Cloud Run) and the Agent both listen on
// (system-design.md §9.3). Nothing is emitted until Setup runs, so tests and
// tools that never call it send nothing; a send that fails is dropped, never
// an error for the work that measured it.
package metrics

import (
	"net"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/DataDog/datadog-go/v5/statsd"
)

// Metric names, one per measurement in system-design.md §9.3. Each is
// namespaced "apparule." on the wire.
const (
	// CaptureTimeToResult is the seconds from a capture entering processing to its result (SLO 9.1), tagged outcome.
	CaptureTimeToResult = "capture.time_to_result_seconds"
	// PaymentTimeToConfirm is the seconds from a checkout starting to the webhook that confirmed it was booked (SLO of #413), tagged outcome.
	PaymentTimeToConfirm = "payment.time_to_confirm_seconds"
	// PipelineBusy counts captures the sweep failed with pipeline_busy.
	PipelineBusy = "capture.pipeline_busy"
	// OutboxUnpublishedAge is the age in seconds of the oldest unpublished outbox row; 0 when none waits.
	OutboxUnpublishedAge = "outbox.unpublished_age_seconds"
	// ConsumerLag is the messages a consumer group has not committed, tagged lane and group.
	ConsumerLag = "consumer.lag"
	// MoneyUnresolved counts payment outcomes that need a human and are not resolved, tagged attention.
	MoneyUnresolved = "money.unresolved"
	// MoneyUnresolvedAge is the age in seconds of the oldest of them, tagged attention.
	MoneyUnresolvedAge = "money.unresolved_age_seconds"
	// Garment3DOpen counts garment 3D requests (posts and sketches) the tryon worker has not answered.
	Garment3DOpen = "garment3d.open"
	// Garment3DOpenAge is the seconds the oldest of them has waited since it was sent; 0 when none is open.
	Garment3DOpenAge = "garment3d.open_age_seconds"
)

// Sink is the slice of a DogStatsD client the service uses.
type Sink interface {
	Gauge(name string, value float64, tags []string, rate float64) error
	Count(name string, value int64, tags []string, rate float64) error
	Distribution(name string, value float64, tags []string, rate float64) error
	Flush() error
	Close() error
}

var (
	mu   sync.RWMutex
	sink Sink
)

// Setup starts the DogStatsD client for service and returns the function that
// flushes and closes it. The address is DD_DOGSTATSD_URL (host:port or
// unix:///path), else DD_AGENT_HOST with DD_DOGSTATSD_PORT, else 127.0.0.1:8125;
// DD_METRICS_ENABLED=false turns it off. A client that cannot start is a
// service without metrics, not a service that fails to start.
func Setup(service, env, version string) (stop func(), err error) {
	if strings.EqualFold(strings.TrimSpace(os.Getenv("DD_METRICS_ENABLED")), "false") {
		return func() {}, nil
	}
	tags := []string{"service:" + service}
	if env != "" {
		tags = append(tags, "env:"+env)
	}
	if version != "" {
		tags = append(tags, "version:"+version)
	}
	client, err := statsd.New(address(), statsd.WithNamespace("apparule."), statsd.WithTags(tags))
	if err != nil {
		return func() {}, err
	}
	SetSink(client)
	return func() {
		SetSink(nil)
		_ = client.Flush()
		_ = client.Close()
	}, nil
}

func address() string {
	if url := strings.TrimSpace(os.Getenv("DD_DOGSTATSD_URL")); url != "" {
		return url
	}
	host := strings.TrimSpace(os.Getenv("DD_AGENT_HOST"))
	if host == "" {
		host = "127.0.0.1"
	}
	port := strings.TrimSpace(os.Getenv("DD_DOGSTATSD_PORT"))
	if port == "" {
		port = "8125"
	}
	return net.JoinHostPort(host, port)
}

// SetSink replaces the sink; nil turns emitting off. Tests use it to read what was sent.
func SetSink(s Sink) {
	mu.Lock()
	sink = s
	mu.Unlock()
}

func current() Sink {
	mu.RLock()
	defer mu.RUnlock()
	return sink
}

// Gauge records a value that can go down as well as up.
func Gauge(name string, value float64, tags ...string) {
	if s := current(); s != nil {
		_ = s.Gauge(name, value, tags, 1)
	}
}

// Count adds n to a counter.
func Count(name string, n int64, tags ...string) {
	if s := current(); s != nil {
		_ = s.Count(name, n, tags, 1)
	}
}

// Observe records one value of a distribution (a latency).
func Observe(name string, value float64, tags ...string) {
	if s := current(); s != nil {
		_ = s.Distribution(name, value, tags, 1)
	}
}

// ObserveSince records the seconds from start to now.
func ObserveSince(name string, start time.Time, tags ...string) {
	Observe(name, time.Since(start).Seconds(), tags...)
}

// Flush sends what the client has buffered. Request-based CPU (S-14) stops
// once the response ends, so a request or job that emitted flushes before it answers.
func Flush() {
	if s := current(); s != nil {
		_ = s.Flush()
	}
}
