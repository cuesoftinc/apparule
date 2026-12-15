package liveprovider

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// scriptedSampler answers the gateway's asks for a window of live frame checks.
type scriptedSampler struct {
	mu      sync.Mutex
	answers []func() (SampleResult, error)
	calls   []string
	closed  func() bool
}

func (s *scriptedSampler) Sample(_ context.Context, streamID, manifest string) (SampleResult, error) {
	s.mu.Lock()
	s.calls = append(s.calls, streamID+" "+manifest)
	if len(s.answers) == 0 {
		s.mu.Unlock()
		return SampleResult{}, nil // a quiet window
	}
	a := s.answers[0]
	if len(s.answers) > 1 {
		s.answers = s.answers[1:]
	}
	s.mu.Unlock()
	return a()
}

func (s *scriptedSampler) count() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.calls)
}

func samplingGateway(t *testing.T, be *Fake, sm Sampler) (*Gateway, *fakeOut) {
	t.Helper()
	blobs, out := &memBlobs{}, &fakeOut{}
	base := time.Date(2026, 12, 15, 12, 0, 0, 0, time.UTC)
	var elapsed atomic.Int64
	g := NewGateway(GatewayConfig{RecordingWait: time.Second, Poll: time.Millisecond, Sampler: sm, SamplePause: time.Millisecond, SampleSilence: time.Minute,
		Now: func() time.Time { return base.Add(time.Duration(elapsed.Load())) }}, be, blobs, out)
	g.sleep = func(time.Duration) { elapsed.Add(int64(30 * time.Second)); time.Sleep(time.Millisecond) } // a failing ask costs the time it took
	return g, out
}

func waitFor(t *testing.T, what string, ok func() bool) {
	t.Helper()
	for i := 0; i < 400; i++ {
		if ok() {
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatalf("timed out waiting for %s", what)
}

// docs/flows/trust-safety.md §5: a stream whose encoder is sending is sampled, an unsafe frame closes the
// channel and only then is `cut` announced, with the decision that cut it.
func TestAnUnsafeFrameClosesTheChannelThenAnnouncesTheCut(t *testing.T) {
	be := NewFake()
	closedBeforeCut := false
	g, out := samplingGateway(t, be, nil)
	sm := &scriptedSampler{}
	sm.answers = []func() (SampleResult, error){
		func() (SampleResult, error) { return SampleResult{}, nil },
		func() (SampleResult, error) {
			return SampleResult{Cut: "unsafe_frame", DecisionID: "00000000-0000-4000-8000-000000000002"}, nil
		},
	}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if sm.count() != 0 {
		t.Fatal("a channel nobody sends to was sampled")
	}
	out.onEmit = func(m StateMessage) {
		if m.State == "cut" {
			closedBeforeCut = be.Channels["fake-1"].Closed
		}
	}
	if err := g.Connected(context.Background(), "fake-1"); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "the cut", func() bool { return strings.Contains(strings.Join(out.states(), ","), "cut") })
	g.WaitSampling()
	if !closedBeforeCut {
		t.Fatal("the cut was announced before the channel was closed")
	}
	if got := strings.Join(out.states(), ","); got != "channel_ready,ingest_connected,cut,recording_ready" {
		t.Fatalf("states %s", got)
	}
	cut := out.sent[2].msg
	contract, _ := kafka.LoadContract()
	raw, _ := json.Marshal(cut)
	if err := contract.Validate(kafka.EventLiveState, raw); err != nil {
		t.Fatalf("the cut breaks the contract: %v", err)
	}
	if cut.Reason != "unsafe_frame" || cut.FrameDecisionID != "00000000-0000-4000-8000-000000000002" {
		t.Fatalf("cut %+v", cut)
	}
	if want := "https://fake.example/fake-1/manifest/video.m3u8"; sm.calls[0] != streamID+" "+want {
		t.Fatalf("the sampler watched %q", sm.calls[0])
	}
	// The stream is over: a late end changes nothing and no further window is asked.
	n := sm.count()
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	time.Sleep(20 * time.Millisecond)
	if sm.count() != n || len(out.sent) != 4 {
		t.Fatalf("after the cut: %d asks, states %v", sm.count(), out.states())
	}
}

func TestOneSamplerRunsPerStreamHoweverOftenTheEncoderConnects(t *testing.T) {
	be := NewFake()
	g, out := samplingGateway(t, be, nil)
	release := make(chan struct{})
	sm := &scriptedSampler{answers: []func() (SampleResult, error){func() (SampleResult, error) { <-release; return SampleResult{Cut: "unsafe_frame"}, nil }}}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	for i := 0; i < 3; i++ {
		_ = g.Connected(context.Background(), "fake-1")
	}
	waitFor(t, "the first ask", func() bool { return sm.count() == 1 })
	time.Sleep(20 * time.Millisecond)
	if sm.count() != 1 {
		t.Fatalf("%d samplers for one stream", sm.count())
	}
	close(release)
	g.WaitSampling()
	_ = out
}

// A media service that cannot be reached for 60 seconds leaves the stream unwatched: it is cut (D73, fails closed).
func TestAMediaServiceSilentForSixtySecondsCutsTheStream(t *testing.T) {
	be := NewFake()
	g, out := samplingGateway(t, be, nil)
	g.cfg.Sampler = &scriptedSampler{answers: []func() (SampleResult, error){func() (SampleResult, error) { return SampleResult{}, errors.New("media down") }}}
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	_ = g.Connected(context.Background(), "fake-1")
	waitFor(t, "the cut", func() bool { return strings.Contains(strings.Join(out.states(), ","), "cut") })
	g.WaitSampling()
	var cut StateMessage
	for _, s := range out.sent {
		if s.msg.State == "cut" {
			cut = s.msg
		}
	}
	if cut.Reason != "moderation_unreachable" || cut.FrameDecisionID != "" || !be.Channels["fake-1"].Closed {
		t.Fatalf("cut %+v closed=%v", cut, be.Channels["fake-1"].Closed)
	}
}

func TestAStreamThatEndsIsNotSampledAgainAndNoSamplerMeansNoSampling(t *testing.T) {
	be := NewFake()
	g, out := samplingGateway(t, be, nil)
	sm := &scriptedSampler{}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	_ = g.Connected(context.Background(), "fake-1")
	waitFor(t, "a window", func() bool { return sm.count() >= 1 })
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	g.WaitSampling()
	n := sm.count()
	time.Sleep(20 * time.Millisecond)
	if sm.count() != n {
		t.Fatal("an ended stream is still sampled")
	}
	// With no sampler configured (local runs) nothing starts.
	g2, _ := samplingGateway(t, NewFake(), nil)
	ask(t, g2, Request{StreamID: streamID, Action: "create"})
	_ = g2.Connected(context.Background(), "fake-1")
	g2.WaitSampling()
	_ = out
}
