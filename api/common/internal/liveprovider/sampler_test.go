package liveprovider

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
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
	answers []func(ctx context.Context) (SampleResult, error)
	calls   []string
	asked   []time.Duration // the window each ask was for
	limits  []time.Duration // how long each ask was given before its context ended
}

// quiet is a window in which frames were judged and all were fine.
func quiet(context.Context) (SampleResult, error) { return SampleResult{Judged: 3}, nil }

func (s *scriptedSampler) Sample(ctx context.Context, streamID, manifest string, window time.Duration) (SampleResult, error) {
	s.mu.Lock()
	s.calls = append(s.calls, streamID+" "+manifest)
	s.asked = append(s.asked, window)
	if dl, ok := ctx.Deadline(); ok {
		s.limits = append(s.limits, time.Until(dl))
	}
	if len(s.answers) == 0 {
		s.mu.Unlock()
		return quiet(ctx)
	}
	a := s.answers[0]
	if len(s.answers) > 1 {
		s.answers = s.answers[1:]
	}
	s.mu.Unlock()
	return a(ctx)
}

func (s *scriptedSampler) count() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.calls)
}

func samplingGateway(t *testing.T, be Backend, sm Sampler) (*Gateway, *fakeOut, *atomic.Int64) {
	t.Helper()
	return samplingGatewayOn(t, &memBlobs{}, be, sm)
}

func samplingGatewayOn(t *testing.T, blobs Blobs, be Backend, sm Sampler) (*Gateway, *fakeOut, *atomic.Int64) {
	t.Helper()
	out := &fakeOut{}
	base := time.Date(2026, 12, 15, 12, 0, 0, 0, time.UTC)
	elapsed := &atomic.Int64{}
	g := NewGateway(GatewayConfig{RecordingWait: time.Second, Poll: time.Millisecond, Sampler: sm, SamplePause: time.Millisecond, SampleSilence: time.Minute,
		Now: func() time.Time { return base.Add(time.Duration(elapsed.Load())) }}, be, blobs, out)
	g.sleep = func(time.Duration) { elapsed.Add(int64(30 * time.Second)); time.Sleep(time.Millisecond) } // a failing ask costs the time it took
	return g, out, elapsed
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
	g, out, _ := samplingGateway(t, be, nil)
	sm := &scriptedSampler{}
	sm.answers = []func(context.Context) (SampleResult, error){
		quiet,
		func(context.Context) (SampleResult, error) {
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
	g, out, _ := samplingGateway(t, be, nil)
	release := make(chan struct{})
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){func(context.Context) (SampleResult, error) { <-release; return SampleResult{Cut: "unsafe_frame"}, nil }}}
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
	g, out, _ := samplingGateway(t, be, nil)
	g.cfg.Sampler = &scriptedSampler{answers: []func(context.Context) (SampleResult, error){func(context.Context) (SampleResult, error) { return SampleResult{}, errors.New("media down") }}}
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

// cutReason is the reason of the cut the stream was announced with ("" when none).
func cutReason(out *fakeOut) string {
	for _, s := range out.sent {
		if s.msg.State == "cut" {
			return s.msg.Reason
		}
	}
	return ""
}

// The silence cut is our outage only when something in the silent stretch was ours: a gate that gave no verdict makes it
// moderation_unreachable even after windows of unreadable pictures, and a stretch of unreadable pictures alone does not.
func TestASilentStretchIsOursOnlyWhenTheGateFailedInIt(t *testing.T) {
	grab := func(context.Context) (SampleResult, error) { return SampleResult{GrabFailures: 5}, nil }
	gate := func(context.Context) (SampleResult, error) {
		return SampleResult{GrabFailures: 2, GateFailures: 3}, nil
	}
	for name, tc := range map[string]struct {
		answers []func(context.Context) (SampleResult, error)
		want    string
	}{
		"unreadable picture only":       {[]func(context.Context) (SampleResult, error){grab}, "frame_unreadable"},
		"gate failures in the window":   {[]func(context.Context) (SampleResult, error){gate}, "moderation_unreachable"},
		"gate failure after unreadable": {[]func(context.Context) (SampleResult, error){grab, gate, grab}, "moderation_unreachable"},
		"media unreachable":             {[]func(context.Context) (SampleResult, error){func(context.Context) (SampleResult, error) { return SampleResult{}, errors.New("media 503") }}, "moderation_unreachable"},
		"old failure then a judged window then unreadable": {[]func(context.Context) (SampleResult, error){
			gate, quiet, grab}, "frame_unreadable"},
	} {
		t.Run(name, func(t *testing.T) {
			be := NewFake()
			g, out, _ := samplingGateway(t, be, nil)
			g.cfg.Sampler = &scriptedSampler{answers: tc.answers}
			ask(t, g, Request{StreamID: streamID, Action: "create"})
			_ = g.Connected(context.Background(), "fake-1")
			waitFor(t, "the cut", func() bool { return strings.Contains(strings.Join(out.states(), ","), "cut") })
			g.WaitSampling()
			if r := cutReason(out); r != tc.want {
				t.Fatalf("cut as %q, want %q", r, tc.want)
			}
		})
	}
}

func TestAStreamThatEndsIsNotSampledAgainAndNoSamplerMeansNoSampling(t *testing.T) {
	be := NewFake()
	g, out, _ := samplingGateway(t, be, nil)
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
	g2, _, _ := samplingGateway(t, NewFake(), nil)
	ask(t, g2, Request{StreamID: streamID, Action: "create"})
	_ = g2.Connected(context.Background(), "fake-1")
	g2.WaitSampling()
	_ = out
}

// A window in which not one frame was judged (the playback address cannot be read) is not a clean window: asks that judge
// nothing for SampleSilence cut the stream the way a media service that does not answer does.
func TestWindowsThatJudgeNothingCutTheStreamAfterSixtySeconds(t *testing.T) {
	be := NewFake()
	g, out, _ := samplingGateway(t, be, nil)
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){
		quiet, // one good window first
		func(context.Context) (SampleResult, error) { return SampleResult{Judged: 0}, nil },
	}}
	g.cfg.Sampler = sm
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
	if cut.Reason != "frame_unreadable" || !be.Channels["fake-1"].Closed {
		t.Fatalf("windows that only failed to grab a picture are the host's, cut as %+v closed=%v", cut, be.Channels["fake-1"].Closed)
	}
	if n := sm.count(); n < 3 {
		t.Fatalf("cut after %d asks: one empty window must not cut a stream that was fine a window ago", n)
	}
}

// failingClose is a backend whose channel will not close for the first few asks.
type failingClose struct {
	*Fake
	mu    sync.Mutex
	fails int
	tries int
}

func (f *failingClose) Close(ctx context.Context, channel string) error {
	f.mu.Lock()
	f.tries++
	n := f.tries
	f.mu.Unlock()
	if n <= f.fails {
		return errors.New("provider unavailable")
	}
	return f.Fake.Close(ctx, channel)
}

func (f *failingClose) attempts() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.tries
}

// A cut that cannot close the channel is not forgotten: the stream stays under enforcement, nothing is announced while it
// still airs, and the close is retried until it works.
func TestACutWhoseCloseFailsIsRetriedUntilTheChannelIsClosed(t *testing.T) {
	be := &failingClose{Fake: NewFake(), fails: 3}
	g, out, _ := samplingGateway(t, be, nil)
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){
		func(context.Context) (SampleResult, error) {
			return SampleResult{Cut: "unsafe_frame", DecisionID: "00000000-0000-4000-8000-000000000009"}, nil
		},
	}}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	_ = g.Connected(context.Background(), "fake-1")
	waitFor(t, "the cut", func() bool { return strings.Contains(strings.Join(out.states(), ","), "cut") })
	g.WaitSampling()
	if be.attempts() != 4 || !be.Channels["fake-1"].Closed {
		t.Fatalf("close tried %d times, closed=%v", be.attempts(), be.Channels["fake-1"].Closed)
	}
	var cuts []StateMessage
	for _, s := range out.sent {
		if s.msg.State == "cut" {
			cuts = append(cuts, s.msg)
		}
	}
	if len(cuts) != 1 || cuts[0].Reason != "unsafe_frame" || cuts[0].FrameDecisionID != "00000000-0000-4000-8000-000000000009" {
		t.Fatalf("cuts %+v: one announcement, with the decision that caused it, after the channel closed", cuts)
	}
	if p, _ := g.loadCut(context.Background(), streamID); p.Reason != "" {
		t.Fatalf("the cut is still pending: %+v", p)
	}
}

// With no sampler running (a restart, a stream whose encoder dropped) Poll carries a pending cut out too, once its backoff is over.
func TestPollRetriesAPendingCutWithBackoff(t *testing.T) {
	be := &failingClose{Fake: NewFake(), fails: 2}
	g, out, elapsed := samplingGateway(t, be, nil)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	g.cut(context.Background(), streamID, "unsafe_frame", "")
	if be.attempts() != 1 || strings.Contains(strings.Join(out.states(), ","), "cut") {
		t.Fatalf("after one failed close: %d tries, states %v", be.attempts(), out.states())
	}
	if err := g.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	if be.attempts() != 1 {
		t.Fatal("Poll asked again before the backoff was over")
	}
	for i := 0; i < 4 && !strings.Contains(strings.Join(out.states(), ","), "cut"); i++ {
		elapsed.Add(int64(2 * time.Minute))
		if err := g.Poll(context.Background()); err != nil {
			t.Fatal(err)
		}
	}
	if !strings.Contains(strings.Join(out.states(), ","), "cut") || !be.Channels["fake-1"].Closed || be.attempts() != 3 {
		t.Fatalf("states %v tries %d", out.states(), be.attempts())
	}
}

// A media service that never answers is cut at the end of the window and its margin, not after a client's 10-minute timeout:
// the ask is given the window and a small margin, and silence is counted from when it began.
func TestAHungAskIsCutOnTime(t *testing.T) {
	be := NewFake()
	g, out, elapsed := samplingGateway(t, be, nil)
	g.cfg.SampleWindow, g.cfg.SampleMargin = 20*time.Millisecond, 20*time.Millisecond
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){
		func(ctx context.Context) (SampleResult, error) {
			<-ctx.Done()
			elapsed.Add(int64(70 * time.Second)) // what the hang cost on the gateway's clock: more than the silence allows
			return SampleResult{}, ctx.Err()
		},
	}}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	_ = g.Connected(context.Background(), "fake-1")
	waitFor(t, "the cut", func() bool { return strings.Contains(strings.Join(out.states(), ","), "cut") })
	g.WaitSampling()
	if n := sm.count(); n != 1 {
		t.Fatalf("%d asks: the cut waits for no second hung ask", n)
	}
	if len(sm.limits) != 1 || sm.limits[0] > 40*time.Millisecond || sm.asked[0] != 20*time.Millisecond {
		t.Fatalf("the ask was given %v for a window of %v", sm.limits, sm.asked)
	}
	if !be.Channels["fake-1"].Closed {
		t.Fatal("the channel still airs")
	}
}

// The sampling set lives in memory: a restarted provider picks every connected stream up again from storage, whether it
// polls the encoder or a webhook reports it.
func TestARestartResumesSamplingForConnectedStreams(t *testing.T) {
	be := NewFake()
	blobs := &memBlobs{}
	before, _, _ := samplingGatewayOn(t, blobs, be, nil)
	ask(t, before, Request{StreamID: streamID, Action: "create"})
	_ = before.Connected(context.Background(), "fake-1") // persisted as connected; no sampler was running

	after, _, _ := samplingGatewayOn(t, blobs, be, nil)
	sm := &scriptedSampler{}
	after.cfg.Sampler = sm
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { after.Run(ctx, time.Hour, nil); close(done) }()
	waitFor(t, "sampling after the restart", func() bool { return sm.count() >= 1 })
	cancel()
	<-done
	after.WaitSampling()

	// Where a webhook reports the encoder (RecordingsOnly) Poll still starts it, and a stream whose encoder is gone is not.
	third, _, _ := samplingGatewayOn(t, blobs, be, nil)
	third.cfg.RecordingsOnly = true
	sm3 := &scriptedSampler{}
	third.cfg.Sampler = sm3
	if err := third.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "sampling from Poll", func() bool { return sm3.count() >= 1 })
	_ = third.Lost(context.Background(), "fake-1")
	third.WaitSampling()
}

// flakyBlobs cannot be read while down is set.
type flakyBlobs struct {
	*memBlobs
	down atomic.Bool
}

func (f *flakyBlobs) Get(ctx context.Context, key string) ([]byte, error) {
	if f.down.Load() {
		return nil, errors.New("storage unavailable")
	}
	return f.memBlobs.Get(ctx, key)
}

// Storage that cannot be read is not a stream that does not exist: the loop keeps going (it counts as silence) and asks
// again when storage is back.
func TestAnUnreadableStreamRecordDoesNotStopTheSampler(t *testing.T) {
	be := NewFake()
	blobs := &flakyBlobs{memBlobs: &memBlobs{}}
	g, _, _ := samplingGatewayOn(t, blobs, be, nil)
	g.cfg.SampleSilence = 24 * time.Hour // a short outage: the cut for a long one is the silence rule above
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){quiet}}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	_ = g.Connected(context.Background(), "fake-1")
	waitFor(t, "a first window", func() bool { return sm.count() >= 1 })
	blobs.down.Store(true)
	time.Sleep(50 * time.Millisecond)
	g.mu.Lock()
	alive := g.sampling[streamID]
	g.mu.Unlock()
	if !alive {
		t.Fatal("the sampler gave up when its record could not be read")
	}
	n := sm.count()
	blobs.down.Store(false)
	waitFor(t, "asks after storage came back", func() bool { return sm.count() > n })
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	g.WaitSampling()
}

// A provider that sleeps between requests is driven by Sweep: each call samples one window of every connected stream, no
// loop runs in between, and what counts toward the silence cut survives from one call to the next.
func TestASweepSamplesEachConnectedStreamAndKeepsSilenceBetweenCalls(t *testing.T) {
	be := NewFake()
	g, out, elapsed := samplingGateway(t, be, nil)
	g.cfg.SweepOnly = true
	sm := &scriptedSampler{answers: []func(context.Context) (SampleResult, error){
		func(context.Context) (SampleResult, error) { return SampleResult{Judged: 0}, nil },
	}}
	g.cfg.Sampler = sm
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Live = true // what the backend reports, as Poll reads it
	_ = g.Connected(context.Background(), "fake-1")
	g.WaitSampling()
	if sm.count() != 0 {
		t.Fatal("a sweep-only provider ran a loop of its own")
	}
	res, err := g.Sweep(context.Background())
	if err != nil || res.Sampled != 1 || sm.count() != 1 {
		t.Fatalf("first sweep %+v %v asks %d", res, err, sm.count())
	}
	if strings.Contains(strings.Join(out.states(), ","), "cut") {
		t.Fatal("one empty window cut the stream")
	}
	elapsed.Add(int64(75 * time.Second)) // the next minute's request
	if _, err := g.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(strings.Join(out.states(), ","), "cut") || !be.Channels["fake-1"].Closed {
		t.Fatalf("two empty windows in a row did not cut: %v", out.states())
	}
	if res, _ := g.Sweep(context.Background()); res.Sampled != 0 {
		t.Fatalf("a cut stream was sampled again: %+v", res)
	}
}

func TestASweepWithNoSamplerDoesNothing(t *testing.T) {
	g, out, _ := samplingGateway(t, NewFake(), nil)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	res, err := g.Sweep(context.Background())
	if err != nil || res.Sampled != 0 || strings.Contains(strings.Join(out.states(), ","), "cut") {
		t.Fatalf("%+v %v %v", res, err, out.states())
	}
}

// A sampler that panics does not take the process down, and what it did not judge counts toward the silence cut.
func TestASamplerThatPanicsIsAFailedWindowAndTheStreamIsCutInTime(t *testing.T) {
	be := NewFake()
	g, out, elapsed := samplingGateway(t, be, nil)
	g.cfg.SweepOnly = true
	g.cfg.Sampler = &scriptedSampler{answers: []func(context.Context) (SampleResult, error){
		func(context.Context) (SampleResult, error) { panic("decoder blew up") },
	}}
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Live = true
	_ = g.Connected(context.Background(), "fake-1")
	if res, err := g.Sweep(context.Background()); err != nil || res.Sampled != 1 {
		t.Fatalf("first sweep %+v %v", res, err)
	}
	if strings.Contains(strings.Join(out.states(), ","), "cut") {
		t.Fatal("one failed window cut the stream")
	}
	if p := g.loadSilence(context.Background(), streamID); p.Since.IsZero() || !p.Platform {
		t.Fatalf("the failed window was not recorded as platform-side silence: %+v", p)
	}
	elapsed.Add(int64(75 * time.Second))
	_, _ = g.Sweep(context.Background())
	if !strings.Contains(strings.Join(out.states(), ","), "cut") || !be.Channels["fake-1"].Closed {
		t.Fatalf("a sampler that keeps panicking never cut the stream: %v", out.states())
	}
	if r := cutReason(out); r != "moderation_unreachable" {
		t.Fatalf("a sampler panic is ours, cut as %q", r)
	}
}

// MediaSampler carries the failure counts that say whose fault a silent window was; an answer that does not say counts as ours.
func TestMediaSamplerReadsWhoseFaultASilentWindowWas(t *testing.T) {
	for body, want := range map[string]SampleResult{
		`{"cut":null,"judged":0,"grab_failures":4,"gate_failures":0}`: {GrabFailures: 4},
		`{"cut":null,"judged":0,"grab_failures":1,"gate_failures":2}`: {GrabFailures: 1, GateFailures: 2},
		`{"cut":"frame_unreadable","judged":0}`:                       {Cut: "frame_unreadable", GateFailures: 1},
	} {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte(body)) }))
		got, err := MediaSampler{URL: srv.URL}.Sample(context.Background(), streamID, "https://m.example/x.m3u8", time.Second)
		srv.Close()
		if err != nil || got != want {
			t.Fatalf("%s: got %+v %v, want %+v", body, got, err, want)
		}
	}
}
