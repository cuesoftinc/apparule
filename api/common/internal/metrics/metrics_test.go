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
