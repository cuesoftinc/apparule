package metrics

import (
	"slices"
	"sync"
	"testing"
	"time"
)

type sent struct {
	kind  string
	name  string
	value float64
	tags  []string
}

type fakeSink struct {
	mu      sync.Mutex
	sent    []sent
	flushes int
}

func (f *fakeSink) add(kind, name string, v float64, tags []string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, sent{kind, name, v, tags})
	return nil
}
func (f *fakeSink) Gauge(n string, v float64, t []string, _ float64) error {
	return f.add("gauge", n, v, t)
}
func (f *fakeSink) Count(n string, v int64, t []string, _ float64) error {
	return f.add("count", n, float64(v), t)
}
func (f *fakeSink) Distribution(n string, v float64, t []string, _ float64) error {
	return f.add("distribution", n, v, t)
}
func (f *fakeSink) Flush() error { f.flushes++; return nil }
func (f *fakeSink) Close() error { return nil }

func TestNothingIsSentUntilASinkIsSet(t *testing.T) {
	SetSink(nil)
	Gauge(ConsumerLag, 3, "lane:results")
	Count(PipelineBusy, 1)
	Observe(CaptureTimeToResult, 2.5)
	Flush()
}

func TestEachKindReachesTheSinkWithItsTags(t *testing.T) {
	f := &fakeSink{}
	SetSink(f)
	t.Cleanup(func() { SetSink(nil) })
	Gauge(ConsumerLag, 7, "lane:cuelabs.results", "group:apparule-common")
	Count(PipelineBusy, 2)
	Observe(CaptureTimeToResult, 4.2, "outcome:pending_save")
	ObserveSince(CaptureTimeToResult, time.Now().Add(-3*time.Second), "outcome:failed_qc")
	Flush()
	if len(f.sent) != 4 || f.flushes != 1 {
		t.Fatalf("sent %d, flushes %d; want 4 and 1", len(f.sent), f.flushes)
	}
	want := []sent{
		{"gauge", ConsumerLag, 7, []string{"lane:cuelabs.results", "group:apparule-common"}},
		{"count", PipelineBusy, 2, nil},
		{"distribution", CaptureTimeToResult, 4.2, []string{"outcome:pending_save"}},
	}
	for i, w := range want {
		g := f.sent[i]
		if g.kind != w.kind || g.name != w.name || g.value != w.value || !slices.Equal(g.tags, w.tags) {
			t.Errorf("sent[%d] = %+v, want %+v", i, g, w)
		}
	}
	if got := f.sent[3].value; got < 3 || got > 4 {
		t.Errorf("ObserveSince recorded %v seconds, want about 3", got)
	}
}

func TestAddressFollowsTheDatadogVariables(t *testing.T) {
	for _, c := range []struct{ url, host, port, want string }{
		{"", "", "", "127.0.0.1:8125"},
		{"", "10.0.0.4", "", "10.0.0.4:8125"},
		{"", "agent", "9125", "agent:9125"},
		{"unix:///var/run/datadog/dsd.socket", "agent", "9125", "unix:///var/run/datadog/dsd.socket"},
	} {
		t.Setenv("DD_DOGSTATSD_URL", c.url)
		t.Setenv("DD_AGENT_HOST", c.host)
		t.Setenv("DD_DOGSTATSD_PORT", c.port)
		if got := address(); got != c.want {
			t.Errorf("address(%q, %q, %q) = %q, want %q", c.url, c.host, c.port, got, c.want)
		}
	}
}

func TestSetupCanBeTurnedOff(t *testing.T) {
	SetSink(nil)
	t.Setenv("DD_METRICS_ENABLED", "false")
	stop, err := Setup("apparule-api-common", "staging", "1.0.0")
	if err != nil {
		t.Fatal(err)
	}
	defer stop()
	if current() != nil {
		t.Fatal("a sink was set although DD_METRICS_ENABLED=false")
	}
}

func TestSetupStartsAClientAndStopRemovesIt(t *testing.T) {
	SetSink(nil)
	t.Setenv("DD_METRICS_ENABLED", "")
	t.Setenv("DD_DOGSTATSD_URL", "127.0.0.1:18125")
	stop, err := Setup("apparule-api-common", "staging", "1.0.0")
	if err != nil {
		t.Fatal(err)
	}
	if current() == nil {
		t.Fatal("Setup set no sink")
	}
	Gauge(OutboxUnpublishedAge, 0)
	stop()
	if current() != nil {
		t.Fatal("stop left the sink set")
	}
}
