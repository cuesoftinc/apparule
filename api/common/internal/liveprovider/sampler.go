package liveprovider

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"time"
)

// SampleResult is one window of frame checks: a Cut reason (unsafe_frame) and the decision that caused it, or nothing wrong.
type SampleResult struct {
	Cut        string
	DecisionID string
}

// Sampler watches a live output for a window and says whether the stream must be cut. api/media does the sampling
// (MediaSampler); a gate that cannot answer inside the window comes back as a quiet or failed window, never as a cut it did not see.
type Sampler interface {
	Sample(ctx context.Context, streamID, manifest string) (SampleResult, error)
}

// WaitSampling blocks until every sampler loop has returned (tests and shutdown).
func (g *Gateway) WaitSampling() { g.wg.Wait() }

// startSampling begins watching a stream whose encoder is sending, once: a second connect while the loop runs adds none.
func (g *Gateway) startSampling(id string) {
	if g.cfg.Sampler == nil {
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
		defer func() {
			g.mu.Lock()
			delete(g.sampling, id)
			g.mu.Unlock()
		}()
		g.sampleLoop(ctx, id)
	}()
}

// sampleLoop asks for window after window until the stream ends, the encoder is gone or the stream is cut. Asks that fail for
// SampleSilence in a row cut the stream: with nothing able to see it, it does not stay on air (D73).
func (g *Gateway) sampleLoop(ctx context.Context, id string) {
	var failingSince time.Time
	for ctx.Err() == nil {
		c, err := g.load(ctx, id)
		if err != nil || c == nil || c.Ended || !c.Connected || c.Manifest == "" {
			return
		}
		res, err := g.cfg.Sampler.Sample(ctx, id, c.Manifest)
		switch {
		case err != nil:
			slog.WarnContext(ctx, "live frame sampling failed", "step", "live_sample", "stream", id, "error", err)
			if failingSince.IsZero() {
				failingSince = g.cfg.Now()
			}
			if g.cfg.Now().Sub(failingSince) >= g.cfg.SampleSilence {
				g.cut(ctx, id, "moderation_unreachable", "")
				return
			}
		case res.Cut != "":
			g.cut(ctx, id, res.Cut, res.DecisionID)
			return
		default:
			failingSince = time.Time{}
		}
		g.sleep(g.cfg.SamplePause)
	}
}

// cut closes the channel and only then announces the cut, so the record never says cut while the channel still airs.
func (g *Gateway) cut(ctx context.Context, id, reason, decisionID string) {
	c, err := g.load(ctx, id)
	if err != nil || c == nil || c.Ended {
		return
	}
	c.Ended = true
	if err := g.save(ctx, c); err != nil {
		slog.ErrorContext(ctx, "live cut not saved", "step", "live_cut", "stream", id, "error", err)
		return
	}
	if err := g.be.Close(ctx, c.Channel); err != nil {
		// Still on air: let the next pass try again, and keep the decision in the log.
		c.Ended = false
		_ = g.save(ctx, c)
		slog.ErrorContext(ctx, "live channel not closed for a cut", "step", "live_cut", "stream", id, "reason", reason, "error", err)
		return
	}
	if err := g.emit(ctx, "", StateMessage{StreamID: id, State: "cut", Reason: reason, FrameDecisionID: decisionID}); err != nil {
		slog.ErrorContext(ctx, "live cut not announced", "step", "live_cut", "stream", id, "error", err)
		return
	}
	slog.WarnContext(ctx, "live stream cut", "step", "live_cut", "stream", id, "reason", reason)
	c.EndedAt = g.cfg.Now()
	if err := g.publishRecording(ctx, c); err == nil {
		_ = g.save(ctx, c)
	}
}

// MediaSampler asks api/media's POST /internal/live/sample for one window.
type MediaSampler struct {
	// URL is api/media's address; Token gives the Google ID token for it on Cloud Run (nil locally).
	URL    string
	Token  func(ctx context.Context, audience string) (string, error)
	Client *http.Client
}

func (m MediaSampler) Sample(ctx context.Context, streamID, manifest string) (SampleResult, error) {
	body, _ := json.Marshal(map[string]any{"stream_id": streamID, "manifest": manifest})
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
		client = &http.Client{Timeout: 10 * time.Minute}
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
	}
	if err := json.Unmarshal(raw, &out); err != nil {
		return SampleResult{}, err
	}
	r := SampleResult{}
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
