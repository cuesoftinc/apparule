package liveprovider

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// SampleResult is one window of frame checks: a Cut reason (unsafe_frame, moderation_unreachable, frame_unreadable) and the
// decision that caused it, or a quiet window. Judged is how many frames the gate gave a verdict on: a window that judged none
// was not a clean one (a picture that cannot be read, a gate that did not answer) and counts as a silent window. GrabFailures
// and GateFailures say whose fault it was: frames that gave no picture (the host's), and frames the gate gave no verdict on
// (ours).
type SampleResult struct {
	Cut          string
	DecisionID   string
	Judged       int
	GrabFailures int
	GateFailures int
}

// silence is the stretch since the last judged frame (or since the stream was first seen unreadable). Platform is true once
// anything in it was our side: an ask that failed, a state that could not be read, or a window where the gate gave no verdict.
// A stretch of nothing but unreadable pictures is the host's, and its cut is a normal one.
type silence struct {
	Since    time.Time
	Platform bool
}

func (s *silence) clear() { *s = silence{} }

// cutReason is the reason a silence cut carries: only a stretch with a platform-side failure is our outage.
func (s *silence) cutReason() string {
	if s.Platform {
		return "moderation_unreachable"
	}
	return "frame_unreadable"
}

// Sampler watches a live output for a window and says whether the stream must be cut. api/media does the sampling
// (MediaSampler); a gate that cannot answer inside the window comes back as a quiet or failed window, never as a cut it did not see.
type Sampler interface {
	Sample(ctx context.Context, streamID, manifest string, window time.Duration) (SampleResult, error)
}

const (
	defaultSampleWindow = 240 * time.Second
	// defaultSampleMargin is what an ask may take beyond its window (the request, the answer, a slow start) before it is
	// treated as hung.
	defaultSampleMargin = 30 * time.Second
	cutRetryFirst       = 5 * time.Second
	cutRetryMax         = time.Minute
)

// WaitSampling blocks until every sampler loop has returned (tests and shutdown).
func (g *Gateway) WaitSampling() { g.wg.Wait() }

// startSampling begins watching a stream whose encoder is sending, once: a second connect while the loop runs adds none.
// The stream leaves the sampling set only after its persisted state is read again under the lock and still says nothing is left to
// watch, so an encoder that connected while the loop was winding down is not left unsampled.
func (g *Gateway) startSampling(id string) {
	if g.cfg.Sampler == nil || g.cfg.SweepOnly {
		return
	}
	g.mu.Lock()
	if g.sampling[id] {
		g.mu.Unlock()
		return
	}
	g.sampling[id] = true
	ctx := g.runCtx
	g.mu.Unlock()
	if ctx == nil {
		ctx = context.Background()
	}
	g.wg.Add(1)
	go func() {
		defer g.wg.Done()
		for {
			g.sampleLoop(ctx, id)
			g.mu.Lock()
			if ctx.Err() != nil || !g.stillWatched(ctx, id) {
				delete(g.sampling, id)
				g.mu.Unlock()
				return
			}
			g.mu.Unlock()
		}
	}()
}

// stillWatched reads the stream's persisted state: it needs a sampler while it is open and its encoder is connected, or
// while a cut waits for the channel to close. A state that cannot be read keeps the loop (which counts it as silence).
func (g *Gateway) stillWatched(ctx context.Context, id string) bool {
	c, err := g.load(ctx, id)
	if err != nil {
		return true
	}
	if c == nil || c.Ended {
		return false
	}
	if pending, err := g.loadCut(ctx, id); err != nil || pending.Reason != "" {
		return true
	}
	return c.Connected && c.Manifest != ""
}

// ask is one window, bounded to the window and a small margin: an answer that never comes must not hold the stream past
// that, the way a 10-minute client timeout would.
func (g *Gateway) ask(ctx context.Context, id, manifest string) (res SampleResult, err error) {
	// A sampler that panics is a window that judged nothing: the failure counts toward the silence cut, it never takes
	// the process (and every other stream's sampling) down or passes as a clean window.
	defer func() {
		if r := recover(); r != nil {
			slog.ErrorContext(ctx, "live sampler panicked", "step", "live_sample", "stream", id, "panic", fmt.Sprint(r))
			res, err = SampleResult{}, fmt.Errorf("sampler panicked: %v", r)
		}
	}()
	if g.cfg.ManifestSigner != nil {
		manifest = g.cfg.ManifestSigner(manifest, g.cfg.SampleWindow+g.cfg.SampleMargin+time.Minute)
	}
	actx, cancel := context.WithTimeout(ctx, g.cfg.SampleWindow+g.cfg.SampleMargin)
	defer cancel()
	return g.cfg.Sampler.Sample(actx, id, manifest, g.cfg.SampleWindow)
}

// sampleLoop asks for window after window until the stream ends, the encoder is gone or the stream is cut: the mode of a
// provider that stays up (local runs, an always-on instance). A scale-to-zero provider is driven by Sweep instead.
func (g *Gateway) sampleLoop(ctx context.Context, id string) {
	var failing silence
	for ctx.Err() == nil {
		if g.sampleStep(ctx, id, &failing) {
			return
		}
		g.sleep(g.cfg.SamplePause)
	}
}

// sampleStep is one pass over a stream: it carries out a cut that is waiting, or asks for one window and acts on the answer.
// It reports true when the stream needs no more sampling. Silence is counted from the start of the first ask that failed,
// judged nothing, or never came back (or from when the stream was first seen unreadable), not from when a hung ask gave up:
// SampleSilence of it cuts the stream, since with nothing able to see it, it does not stay on air (D73). failingSince is
// the caller's, so the count can be kept in memory (a loop) or in storage (a sweep per request). The cut is
// moderation_unreachable (our outage, no strike for the host) only when something in the silent stretch was on our side; a
// stretch where every frame was one the host's picture could not give is frame_unreadable, a cut like any other.
func (g *Gateway) sampleStep(ctx context.Context, id string, failing *silence) (stop bool) {
	silent := func(since time.Time, why string, platform bool) {
		if failing.Since.IsZero() {
			*failing = silence{Since: since}
		}
		failing.Platform = failing.Platform || platform
		slog.WarnContext(ctx, "live frame sampling got no verdict", "step", "live_sample", "stream", id, "why", why, "platform", platform)
		if g.cfg.Now().Sub(failing.Since) >= g.cfg.SampleSilence {
			g.cut(ctx, id, failing.cutReason(), "")
		}
	}
	c, err := g.load(ctx, id)
	if err != nil {
		silent(g.cfg.Now(), "state unreadable", true)
		return false
	}
	if c == nil || c.Ended {
		return true
	}
	if pending, err := g.loadCut(ctx, id); err != nil || pending.Reason != "" {
		if err == nil && !g.cfg.Now().Before(pending.Next) && g.finishCut(ctx, id, "", "") {
			return true
		}
		return false
	}
	if !c.Connected || c.Manifest == "" {
		return true
	}
	started := g.cfg.Now()
	res, err := g.ask(ctx, id, c.Manifest)
	if ctx.Err() != nil {
		return true
	}
	switch {
	case err != nil:
		silent(started, err.Error(), true)
	case res.Cut != "":
		g.cut(ctx, id, res.Cut, res.DecisionID)
	case res.Judged == 0:
		silent(started, "no frame judged", res.GateFailures > 0)
	default:
		failing.clear()
	}
	return false
}

// SweepResult is what one Sweep did.
type SweepResult struct {
	Sampled int `json:"sampled"`
}

func (g *Gateway) silenceKey(id string) string {
	return fmt.Sprintf("%s/live/%s/sampler.json", g.blobs.Prefix(), id)
}

func (g *Gateway) loadSilence(ctx context.Context, id string) silence {
	var s struct {
		Since    time.Time `json:"since"`
		Platform *bool     `json:"platform"`
	}
	if raw, err := g.blobs.Get(ctx, g.silenceKey(id)); err == nil {
		_ = json.Unmarshal(raw, &s)
	}
	if s.Since.IsZero() {
		return silence{}
	}
	// A stretch saved before the field existed does not say whose it was: it stays ours, as it was when it began.
	return silence{Since: s.Since, Platform: s.Platform == nil || *s.Platform}
}

func (g *Gateway) saveSilence(ctx context.Context, id string, s silence) {
	raw, _ := json.Marshal(map[string]any{"since": s.Since, "platform": s.Platform})
	if err := g.blobs.Put(ctx, g.silenceKey(id), raw, "application/json"); err != nil {
		slog.WarnContext(ctx, "live sampler state not saved", "step", "live_sample", "stream", id, "error", err)
	}
}

// Sweep is the sampling of a provider that sleeps between requests (Cloud Run with CPU only while a request runs): one
// request, made every minute by api/common while a stream is open, polls the encoders, carries out pending cuts and
// samples one window of every stream whose encoder is connected, all inside the request, so the instance has its CPU for
// as long as the windows take. Windows are longer than the minute between requests, so one starts before the last ended
// and no stream goes unwatched. What counts toward the silence cut is kept in storage between requests.
func (g *Gateway) Sweep(ctx context.Context) (SweepResult, error) {
	if g.cfg.Sampler == nil {
		return SweepResult{}, nil // nothing to sample with: a provider without a media service samples nothing
	}
	pollErr := g.Poll(ctx)
	var wg sync.WaitGroup
	var mu sync.Mutex
	n := 0
	for _, id := range g.watched(ctx) {
		c, err := g.load(ctx, id)
		if err != nil || c == nil || c.Ended {
			continue
		}
		pending, perr := g.loadCut(ctx, id)
		if perr == nil && pending.Reason == "" && (!c.Connected || c.Manifest == "") {
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			failing := g.loadSilence(ctx, id)
			defer func() {
				// Whatever else goes wrong in a stream's pass, the pass judged nothing: silence keeps accruing.
				if r := recover(); r != nil {
					slog.ErrorContext(ctx, "live sweep pass panicked", "step", "live_sample", "stream", id, "panic", fmt.Sprint(r))
					if failing.Since.IsZero() {
						failing.Since = g.cfg.Now()
					}
					failing.Platform = true // a sampler that panics is ours
				}
				g.saveSilence(ctx, id, failing)
			}()
			g.sampleStep(ctx, id, &failing)
			mu.Lock()
			n++
			mu.Unlock()
		}()
	}
	wg.Wait()
	return SweepResult{Sampled: n}, pollErr
}

// cutState is a cut that has been decided and not yet carried out: it is kept in storage so the channel stays under
// enforcement until Close has worked, whichever process asks again.
type cutState struct {
	Reason     string    `json:"reason,omitempty"`
	DecisionID string    `json:"decision_id,omitempty"`
	Attempts   int       `json:"attempts,omitempty"`
	Next       time.Time `json:"next,omitempty"`
}

func (g *Gateway) cutKey(id string) string {
	return fmt.Sprintf("%s/live/%s/cut-pending.json", g.blobs.Prefix(), id)
}

func (g *Gateway) loadCut(ctx context.Context, id string) (cutState, error) {
	var s cutState
	raw, err := g.blobs.Get(ctx, g.cutKey(id))
	if errors.Is(err, storage.ErrMissing) {
		return s, nil // no object: nothing is pending
	}
	if err != nil {
		return s, err
	}
	return s, json.Unmarshal(raw, &s)
}

func (g *Gateway) saveCut(ctx context.Context, id string, s cutState) error {
	raw, _ := json.Marshal(s)
	return g.blobs.Put(ctx, g.cutKey(id), raw, "application/json")
}

// cut decides to cut the stream and carries it out: the decision is written down first, then the channel is closed, and
// only then is the cut announced, so the record never says cut while the channel still airs.
func (g *Gateway) cut(ctx context.Context, id, reason, decisionID string) {
	g.finishCut(ctx, id, reason, decisionID)
}

// finishCut closes the channel for a decided cut (reason, or the one already pending when it is empty) and announces it.
// It reports true when there is nothing left to do: the cut is announced, or the stream is over. A Close that fails leaves
// the cut pending, with a backoff, for the sampler loop and Poll to repeat until it works.
func (g *Gateway) finishCut(ctx context.Context, id, reason, decisionID string) bool {
	g.cutMu.Lock()
	defer g.cutMu.Unlock()
	c, err := g.load(ctx, id)
	if err != nil {
		slog.ErrorContext(ctx, "live cut could not read the stream", "step", "live_cut", "stream", id, "error", err)
		return false
	}
	if c == nil || c.Ended {
		return true
	}
	pending, err := g.loadCut(ctx, id)
	if err != nil {
		slog.ErrorContext(ctx, "live cut state unreadable", "step", "live_cut", "stream", id, "error", err)
		return false
	}
	if pending.Reason == "" {
		if reason == "" {
			return true
		}
		pending = cutState{Reason: reason, DecisionID: decisionID}
		if err := g.saveCut(ctx, id, pending); err != nil {
			slog.ErrorContext(ctx, "live cut not written down", "step", "live_cut", "stream", id, "error", err)
		}
	}
	if err := g.be.Close(ctx, c.Channel); err != nil {
		pending.Attempts++
		wait := cutRetryFirst << min(pending.Attempts-1, 6)
		pending.Next = g.cfg.Now().Add(min(wait, cutRetryMax))
		if serr := g.saveCut(ctx, id, pending); serr != nil {
			slog.ErrorContext(ctx, "live cut retry not written down", "step", "live_cut", "stream", id, "error", serr)
		}
		slog.ErrorContext(ctx, "live channel not closed for a cut, still on air", "step", "live_cut", "stream", id, "reason", pending.Reason, "attempt", pending.Attempts, "error", err)
		return false
	}
	if err := g.emit(ctx, "", StateMessage{StreamID: id, State: "cut", Reason: pending.Reason, FrameDecisionID: pending.DecisionID}); err != nil {
		slog.ErrorContext(ctx, "live cut not announced", "step", "live_cut", "stream", id, "error", err)
		return false
	}
	slog.WarnContext(ctx, "live stream cut", "step", "live_cut", "stream", id, "reason", pending.Reason)
	c.Ended = true
	c.EndedAt = g.cfg.Now()
	if err := g.save(ctx, c); err != nil {
		slog.ErrorContext(ctx, "live cut not saved", "step", "live_cut", "stream", id, "error", err)
		return false
	}
	_ = g.saveCut(ctx, id, cutState{})
	if err := g.publishRecording(ctx, c); err == nil {
		_ = g.save(ctx, c)
	}
	return true
}

// resume starts sampling again for a stream that is open and either has an encoder connected or has a cut waiting to be
// carried out: memory of what was being sampled does not survive a restart, storage does. A due cut is retried here too.
func (g *Gateway) resume(ctx context.Context, c *gatewayChannel) {
	if c == nil || c.Ended {
		return
	}
	pending, err := g.loadCut(ctx, c.StreamID)
	if err == nil && pending.Reason != "" {
		if !g.cfg.Now().Before(pending.Next) {
			g.finishCut(ctx, c.StreamID, "", "")
		}
		g.startSampling(c.StreamID)
		return
	}
	if c.Connected && c.Manifest != "" {
		g.startSampling(c.StreamID)
	}
}

// MediaSampler asks api/media's POST /internal/live/sample for one window.
type MediaSampler struct {
	// URL is api/media's address; Token gives the Google ID token for it on Cloud Run (nil locally).
	URL    string
	Token  func(ctx context.Context, audience string) (string, error)
	Client *http.Client
}

func (m MediaSampler) Sample(ctx context.Context, streamID, manifest string, window time.Duration) (SampleResult, error) {
	body, _ := json.Marshal(map[string]any{"stream_id": streamID, "manifest": manifest, "window_seconds": window.Seconds()})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, m.URL+"/internal/live/sample", bytes.NewReader(body))
	if err != nil {
		return SampleResult{}, err
	}
	req.Header.Set("Content-Type", "application/json")
	if m.Token != nil {
		tok, err := m.Token(ctx, m.URL)
		if err != nil {
			return SampleResult{}, err
		}
		req.Header.Set("Authorization", "Bearer "+tok)
	}
	client := m.Client
	if client == nil {
		client = http.DefaultClient // the caller bounds the ask with ctx: the window and a small margin
	}
	res, err := client.Do(req)
	if err != nil {
		return SampleResult{}, err
	}
	defer res.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(res.Body, 1<<16))
	if res.StatusCode != http.StatusOK {
		return SampleResult{}, fmt.Errorf("media answered %d", res.StatusCode)
	}
	var out struct {
		Cut             *string `json:"cut"`
		FrameDecisionID *string `json:"frame_decision_id"`
		Judged          *int    `json:"judged"`
		GrabFailures    *int    `json:"grab_failures"`
		GateFailures    *int    `json:"gate_failures"`
	}
	if err := json.Unmarshal(raw, &out); err != nil {
		return SampleResult{}, err
	}
	r := SampleResult{}
	if out.Judged != nil {
		r.Judged = *out.Judged // an answer that does not say counts as a window that judged nothing
	}
	if out.GrabFailures != nil {
		r.GrabFailures = *out.GrabFailures
	}
	if out.GateFailures != nil {
		r.GateFailures = *out.GateFailures
	} else {
		r.GateFailures = 1 // an answer that does not say whether the gate failed is not proof that the picture was the host's
	}
	if out.Cut != nil {
		r.Cut = *out.Cut
	}
	if out.FrameDecisionID != nil {
		r.DecisionID = *out.FrameDecisionID
	}
	return r, nil
}

// MetadataToken is a Google ID token for audience from Cloud Run's metadata server.
func MetadataToken(ctx context.Context, audience string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		"http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity?audience="+audience, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Metadata-Flavor", "Google")
	res, err := (&http.Client{Timeout: 5 * time.Second}).Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(res.Body, 1<<14))
	if res.StatusCode != http.StatusOK {
		return "", fmt.Errorf("metadata server answered %d", res.StatusCode)
	}
	return string(raw), nil
}
