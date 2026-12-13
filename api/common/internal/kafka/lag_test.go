package kafka

import (
	"context"
	"slices"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
)

// gaugeSink keeps the gauges sent through the metrics package.
type gaugeSink struct {
	metrics.Sink
	values []float64
	tags   [][]string
}

func (g *gaugeSink) Gauge(name string, v float64, tags []string, _ float64) error {
	if name == metrics.ConsumerLag {
		g.values, g.tags = append(g.values, v), append(g.tags, tags)
	}
	return nil
}

func TestADrainReportsTheLagItLastReadPerLane(t *testing.T) {
	sink := &gaugeSink{}
	metrics.SetSink(sink)
	t.Cleanup(func() { metrics.SetSink(nil) })

	r := &recorder{}
	var c *Consumer
	c = drainConsumer(t, r, &queue{}, func(context.Context) (bool, error) {
		c.lastLag.Store(0)
		c.lagKnown.Store(true)
		return true, nil
	})
	c.group = "apparule-common"
	if ok, err := c.Drain(context.Background(), time.Minute); err != nil || !ok {
		t.Fatalf("Drain = %v, %v", ok, err)
	}
	want := []string{"lane:" + TopicResults, "group:apparule-common"}
	if len(sink.values) != 1 || sink.values[0] != 0 || !slices.Equal(sink.tags[0], want) {
		t.Fatalf("lag gauges %v %v; want one 0 tagged %v", sink.values, sink.tags, want)
	}
}

func TestABehindDrainReportsTheLagThatRemained(t *testing.T) {
	sink := &gaugeSink{}
	metrics.SetSink(sink)
	t.Cleanup(func() { metrics.SetSink(nil) })

	r := &recorder{}
	var c *Consumer
	c = drainConsumer(t, r, &queue{}, func(context.Context) (bool, error) {
		c.lastLag.Store(12)
		c.lagKnown.Store(true)
		return false, nil
	})
	if ok, _ := c.Drain(context.Background(), 50*time.Millisecond); ok {
		t.Fatal("Drain reported caught up while behind")
	}
	if len(sink.values) != 1 || sink.values[0] != 12 {
		t.Fatalf("lag gauges %v; want one 12", sink.values)
	}
}

func TestNoLagIsReportedBeforeAnyCheckReadOne(t *testing.T) {
	sink := &gaugeSink{}
	metrics.SetSink(sink)
	t.Cleanup(func() { metrics.SetSink(nil) })
	c := testConsumer(t, &recorder{}, 0)
	c.reportLag()
	if len(sink.values) != 0 {
		t.Fatalf("emitted %v with no lag read", sink.values)
	}
}
