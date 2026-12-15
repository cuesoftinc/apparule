package liveprovider

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"sync"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// ErrNotReady is a backend's answer while a recording is still being made.
var ErrNotReady = errors.New("liveprovider: recording not ready")

// GatewayConfig tunes a Gateway.
type GatewayConfig struct {
	// RecordingWait is how long an end waits for the recording (the services say about a minute).
	RecordingWait time.Duration
	// Poll is the pause between asks while waiting.
	Poll time.Duration
	Now  func() time.Time
	// RecordingsOnly is set where a webhook reports the encoder: the poller then
	// only fetches recordings that were not ready at the end.
	RecordingsOnly bool
	// Sampler watches a live output for unsafe frames (flows/trust-safety.md §5); nil turns sampling off (local runs).
	Sampler Sampler
	// SamplePause is the wait before the next ask after a window or a failed ask; SampleSilence is how long asks may
	// fail in a row before the stream is cut because nothing can see it.
	SamplePause   time.Duration
	SampleSilence time.Duration
	// SampleWindow is how long one ask watches the output, and SampleMargin what the ask may take beyond it before it is
	// treated as hung.
	SampleWindow time.Duration
	SampleMargin time.Duration
	// SweepOnly leaves sampling to Sweep, which api/common drives once a minute: for a provider that sleeps between
	// requests, where a background loop would have no CPU.
	SweepOnly bool
	// ManifestSigner turns a playback address into one the sampler can read when playback needs a token (Cloudflare signed
	// playback); nil leaves it as it is. The token lives for the given time.
	ManifestSigner func(manifest string, ttl time.Duration) string
}

// Gateway answers live.requested for a managed backend: it opens and closes
// channels, cuts clips, and reports ingest and recording state as live.state.
type Gateway struct {
	cfg   GatewayConfig
	be    Backend
	blobs Blobs
	out   Emitter
	// mu guards the index of channels the poller watches and the streams being sampled.
	mu       sync.Mutex
	sampling map[string]bool
	// cutMu serialises changes to a stream's record that a cut also makes, so a stale write cannot undo a cut.
	cutMu sync.Mutex
	wg    sync.WaitGroup
	// sleep waits between asks of the sampler; tests replace it.
	sleep func(time.Duration)
	// runCtx lives as long as the process: a sampler outlives the request that started it.
	runCtx context.Context
}

func NewGateway(cfg GatewayConfig, be Backend, blobs Blobs, out Emitter) *Gateway {
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	if cfg.RecordingWait == 0 {
		cfg.RecordingWait = 90 * time.Second
	}
	if cfg.Poll == 0 {
		cfg.Poll = 2 * time.Second
	}
	if cfg.SamplePause == 0 {
		cfg.SamplePause = 5 * time.Second
	}
	if cfg.SampleSilence == 0 {
		cfg.SampleSilence = time.Minute
	}
	if cfg.SampleWindow == 0 {
		cfg.SampleWindow = defaultSampleWindow
	}
	if cfg.SampleMargin == 0 {
		cfg.SampleMargin = defaultSampleMargin
	}
	return &Gateway{cfg: cfg, be: be, blobs: blobs, out: out, sampling: map[string]bool{}, sleep: time.Sleep}
}

// gatewayChannel is kept in storage so a restart and a webhook find the channel again.
type gatewayChannel struct {
	StreamID  string    `json:"stream_id"`
	Channel   string    `json:"channel"`
	Ended     bool      `json:"ended"`
	StartedAt time.Time `json:"started_at,omitempty"`
	// Manifest is where the output plays, what the frame sampler watches.
	Manifest string `json:"manifest,omitempty"`
	// Connected is the encoder state last reported; PendingRecording is set when
	// the recording was not ready as the stream ended and is still waited for.
	Connected        bool      `json:"connected,omitempty"`
	PendingRecording bool      `json:"pending_recording,omitempty"`
	EndedAt          time.Time `json:"ended_at,omitempty"`
}

func (g *Gateway) key(id string) string {
	return fmt.Sprintf("%s/live/%s/gateway.json", g.blobs.Prefix(), id)
}
func (g *Gateway) byChannel(ch string) string {
	return fmt.Sprintf("%s/live/_channels/%s.json", g.blobs.Prefix(), ch)
}

func (g *Gateway) load(ctx context.Context, id string) (*gatewayChannel, error) {
	raw, err := g.blobs.Get(ctx, g.key(id))
	if errors.Is(err, storage.ErrMissing) {
		return nil, nil // a stream the gateway never opened has no object
	}
	if err != nil {
		return nil, err // storage that cannot be read says nothing about the stream: never taken for "no stream"
	}
	var c gatewayChannel
	return &c, json.Unmarshal(raw, &c)
}

func (g *Gateway) save(ctx context.Context, c *gatewayChannel) error {
	raw, _ := json.Marshal(c)
	if err := g.blobs.Put(ctx, g.key(c.StreamID), raw, "application/json"); err != nil {
		return err
	}
	if err := g.blobs.Put(ctx, g.byChannel(c.Channel), []byte(c.StreamID), "text/plain"); err != nil {
		return err
	}
	return g.track(ctx, c.StreamID, !c.Ended || c.PendingRecording)
}

func (g *Gateway) indexKey() string { return g.blobs.Prefix() + "/live/_channels/watched.json" }

// watched is the streams the poller still follows: open ones and ended ones whose recording is pending.
func (g *Gateway) watched(ctx context.Context) []string {
	raw, err := g.blobs.Get(ctx, g.indexKey())
	if err != nil {
		return nil
	}
	var ids []string
	_ = json.Unmarshal(raw, &ids)
	return ids
}

func (g *Gateway) track(ctx context.Context, id string, on bool) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	ids, next := g.watched(ctx), []string{}
	for _, x := range ids {
		if x != id {
			next = append(next, x)
		}
	}
	if on {
		next = append(next, id)
	}
	raw, _ := json.Marshal(next)
	return g.blobs.Put(ctx, g.indexKey(), raw, "application/json")
}

func (g *Gateway) emit(ctx context.Context, requestID string, msg StateMessage) error {
	msg.At = g.cfg.Now().UTC().Format(time.RFC3339Nano)
	if requestID == "" {
		requestID = fmt.Sprintf("%s:%s:%d", msg.StreamID, msg.State, g.cfg.Now().UnixNano())
	}
	return g.out.Emit(ctx, requestID, msg)
}

func channelReady(id string, name string, ch Channel) StateMessage {
	return StateMessage{
		StreamID: id, State: "channel_ready", Provider: name, ProviderChannel: ch.ID,
		Ingest:           &Ingest{URL: ch.RTMPURL, StreamKey: ch.StreamKey, SRTURL: ch.SRTURL, WebRTCURL: ch.WHIPURL},
		PlaybackManifest: ch.Manifest, PlaybackKind: ch.PlaybackKind,
	}
}

// OnRequest handles one live.requested message (kafka.Handler).
func (g *Gateway) OnRequest(ctx context.Context, requestID string, raw json.RawMessage) error {
	var req Request
	if err := json.Unmarshal(raw, &req); err != nil {
		return err
	}
	if !streamIDPattern.MatchString(req.StreamID) {
		return nil
	}
	switch req.Action {
	case "create":
		return g.open(ctx, requestID, req)
	case "rotate_key":
		return g.rotate(ctx, requestID, req.StreamID)
	case "end":
		return g.end(ctx, requestID, req)
	case "clip":
		return g.clip(ctx, req)
	}
	return nil
}

func (g *Gateway) open(ctx context.Context, requestID string, req Request) error {
	c, err := g.load(ctx, req.StreamID)
	if err != nil {
		return err
	}
	if c != nil {
		if c.Ended {
			return nil
		}
		return g.rotate(ctx, requestID, req.StreamID) // a redelivered create re-keys instead of opening a second channel
	}
	ch, err := g.be.Open(ctx, ChannelSpec{StreamID: req.StreamID, MaxSeconds: 4 * 3600, IdleEndSeconds: 300})
	if err != nil {
		return g.emit(ctx, requestID, StateMessage{StreamID: req.StreamID, State: "failed", Reason: "provider_error"})
	}
	sim := g.simulatesEncoder()
	if err := g.save(ctx, &gatewayChannel{StreamID: req.StreamID, Channel: ch.ID, Connected: sim, Manifest: ch.Manifest}); err != nil {
		return err
	}
	return g.channelReady(ctx, requestID, req.StreamID, ch)
}

// simulatesEncoder is set by the fake backend of staging, where no real encoder ever sends.
func (g *Gateway) simulatesEncoder() bool {
	s, ok := g.be.(interface{ SimulatesEncoder() bool })
	return ok && s.SimulatesEncoder()
}

// channelReady announces a channel and, for a simulated encoder, that it is sending.
func (g *Gateway) channelReady(ctx context.Context, requestID, id string, ch Channel) error {
	if err := g.emit(ctx, requestID, channelReady(id, g.be.Name(), ch)); err != nil {
		return err
	}
	if g.simulatesEncoder() {
		if err := g.emit(ctx, "", StateMessage{StreamID: id, State: "ingest_connected"}); err != nil {
			return err
		}
		g.startSampling(id)
	}
	return nil
}

func (g *Gateway) rotate(ctx context.Context, requestID, id string) error {
	c, err := g.load(ctx, id)
	if err != nil || c == nil || c.Ended {
		return err
	}
	ch, err := g.be.Rotate(ctx, c.Channel)
	if err != nil {
		return g.emit(ctx, requestID, StateMessage{StreamID: id, State: "failed", Reason: "provider_error"})
	}
	if ch.ID != c.Channel || ch.Manifest != c.Manifest {
		c.Channel, c.Manifest = ch.ID, ch.Manifest
		if err := g.save(ctx, c); err != nil {
			return err
		}
	}
	return g.channelReady(ctx, requestID, id, ch)
}

func (g *Gateway) end(ctx context.Context, requestID string, req Request) error {
	c, err := g.load(ctx, req.StreamID)
	if err != nil || c == nil || c.Ended {
		return err
	}
	c.Ended = true
	if err := g.save(ctx, c); err != nil {
		return err
	}
	if err := g.be.Close(ctx, c.Channel); err != nil {
		return err
	}
	reason := req.Reason
	switch reason {
	case "host", "idle", "cap", "staff":
	default:
		reason = "idle"
	}
	if err := g.emit(ctx, requestID, StateMessage{StreamID: req.StreamID, State: "ended", Reason: reason}); err != nil {
		return err
	}
	c.EndedAt = g.cfg.Now()
	if err := g.publishRecording(ctx, c); err != nil {
		return err
	}
	return g.save(ctx, c)
}

// publishRecording waits for the backend's recording, stores it under the
// stream's prefix and announces it; no recording is not an error.
func (g *Gateway) publishRecording(ctx context.Context, c *gatewayChannel) error {
	deadline := g.cfg.Now().Add(g.cfg.RecordingWait)
	for {
		m, err := g.be.Recording(ctx, c.Channel)
		if err == nil {
			c.PendingRecording = false
			return g.announce(ctx, c.StreamID, "recording.mp4", "recording_ready", "", m)
		}
		if !errors.Is(err, ErrNotReady) {
			return nil
		}
		if !g.cfg.Now().Before(deadline) {
			c.PendingRecording = true // the poller keeps asking
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(g.cfg.Poll):
		}
	}
}

// StreamBlobs is object storage that takes a body of unknown length, so a long
// recording goes to storage without being held in memory.
type StreamBlobs interface {
	PutStream(ctx context.Context, key string, r io.Reader, contentType string) (int64, error)
}

// ErrTooLarge is a recording that cannot be stored where storage cannot stream.
var ErrTooLarge = errors.New("liveprovider: video too large to buffer")

// maxBuffered is the most a store without streaming is asked to hold.
const maxBuffered = 256 << 20

func (g *Gateway) announce(ctx context.Context, streamID, name, state, highlightID string, m Video) error {
	key := fmt.Sprintf("%s/live/%s/%s", g.blobs.Prefix(), streamID, name)
	var size int64
	var digest string
	switch {
	case m.Body != nil:
		defer m.Body.Close()
		h := sha256.New()
		if sb, ok := g.blobs.(StreamBlobs); ok {
			n, err := sb.PutStream(ctx, key, io.TeeReader(m.Body, h), "video/mp4")
			if err != nil {
				return err
			}
			size = n
		} else {
			data, err := io.ReadAll(io.LimitReader(io.TeeReader(m.Body, h), maxBuffered+1))
			if err != nil {
				return err
			}
			if len(data) > maxBuffered {
				return ErrTooLarge
			}
			if len(data) > 0 {
				if err := g.blobs.Put(ctx, key, data, "video/mp4"); err != nil {
					return err
				}
			}
			size = int64(len(data))
		}
		digest = hex.EncodeToString(h.Sum(nil))
	case len(m.MP4) > 0:
		sum := sha256.Sum256(m.MP4)
		if err := g.blobs.Put(ctx, key, m.MP4, "video/mp4"); err != nil {
			return err
		}
		size, digest = int64(len(m.MP4)), hex.EncodeToString(sum[:])
	}
	if size == 0 {
		return nil
	}
	return g.emit(ctx, "", StateMessage{StreamID: streamID, State: state, DurationS: m.DurationS, HighlightID: highlightID,
		Recording: &ObjectRef{Bucket: g.blobs.Bucket(), Key: key, Size: int(size), ContentType: "video/mp4", SHA256: digest}})
}

func (g *Gateway) clip(ctx context.Context, req Request) error {
	c, err := g.load(ctx, req.StreamID)
	if err != nil || c == nil || !streamIDPattern.MatchString(req.HighlightID) {
		return err
	}
	m, err := g.be.Clip(ctx, c.Channel, req.StartS, req.EndS)
	if err != nil || (len(m.MP4) == 0 && m.Body == nil) {
		return g.emit(ctx, "", StateMessage{StreamID: req.StreamID, State: "clip_failed", HighlightID: req.HighlightID})
	}
	return g.announce(ctx, req.StreamID, "clips/"+req.HighlightID+".mp4", "clip_ready", req.HighlightID, m)
}

// Connected and Lost report the encoder coming and going, from the service's
// webhook or poll, for the stream that owns the channel.
func (g *Gateway) Connected(ctx context.Context, channel string) error {
	return g.encoder(ctx, channel, "ingest_connected")
}
func (g *Gateway) Lost(ctx context.Context, channel string) error {
	return g.encoder(ctx, channel, "ingest_lost")
}

func (g *Gateway) encoder(ctx context.Context, channel, state string) error {
	raw, err := g.blobs.Get(ctx, g.byChannel(channel))
	if err != nil {
		return nil //nolint:nilerr // a channel this gateway never opened
	}
	id := string(raw)
	if err := g.setConnected(ctx, id, state == "ingest_connected"); err != nil {
		return err
	}
	if err := g.emit(ctx, "", StateMessage{StreamID: id, State: state}); err != nil {
		return err
	}
	if state == "ingest_connected" {
		g.startSampling(id)
	}
	return nil
}

// setConnected records the encoder state of an open stream, reading the record again under the lock a cut takes so a
// stale write cannot undo it.
func (g *Gateway) setConnected(ctx context.Context, id string, on bool) error {
	g.cutMu.Lock()
	defer g.cutMu.Unlock()
	c, err := g.load(ctx, id)
	if err != nil || c == nil || c.Ended || c.Connected == on {
		return nil
	}
	c.Connected = on
	return g.save(ctx, c)
}

// recordingGiveUp is how long after an end a pending recording is still asked for.
const recordingGiveUp = time.Hour

// Poll reads, for every stream it watches, what the service's webhook would
// have reported: an encoder coming or going, and a recording that was not ready
// at the end. It is the provider's way where no webhook is wired.
func (g *Gateway) Poll(ctx context.Context) error {
	var errs []error
	for _, id := range g.watched(ctx) {
		c, err := g.load(ctx, id)
		if err != nil || c == nil {
			continue
		}
		g.resume(ctx, c) // sampling lives in memory; what storage says is connected is sampled, whoever reported it
		if !c.Ended && g.cfg.RecordingsOnly {
			continue // the webhook reports the encoder
		}
		if !c.Ended {
			on, err := g.be.Connected(ctx, c.Channel)
			if err != nil {
				errs = append(errs, fmt.Errorf("%s: %w", id, err))
				continue
			}
			if on != c.Connected {
				state := "ingest_lost"
				if on {
					state = "ingest_connected"
				}
				if err := g.setConnected(ctx, id, on); err != nil {
					errs = append(errs, err)
					continue
				}
				errs = append(errs, g.emit(ctx, "", StateMessage{StreamID: id, State: state}))
				if on {
					g.startSampling(id)
				}
			}
			continue
		}
		if !c.PendingRecording {
			errs = append(errs, g.track(ctx, id, false))
			continue
		}
		if g.cfg.Now().Sub(c.EndedAt) > recordingGiveUp {
			c.PendingRecording = false
			errs = append(errs, g.save(ctx, c))
			continue
		}
		m, err := g.be.Recording(ctx, c.Channel)
		if errors.Is(err, ErrNotReady) {
			continue
		}
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", id, err))
			continue
		}
		c.PendingRecording = false
		if err := g.announce(ctx, id, "recording.mp4", "recording_ready", "", m); err != nil {
			errs = append(errs, err)
			continue
		}
		errs = append(errs, g.save(ctx, c))
	}
	return errors.Join(errs...)
}

// Run polls every interval until ctx ends.
func (g *Gateway) Run(ctx context.Context, every time.Duration, onError func(error)) {
	g.mu.Lock()
	g.runCtx = ctx
	g.mu.Unlock()
	// A restart forgot what was being sampled: pick every connected stream up again before the first tick.
	for _, id := range g.watched(ctx) {
		if c, err := g.load(ctx, id); err == nil {
			g.resume(ctx, c)
		}
	}
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if err := g.Poll(ctx); err != nil && onError != nil {
				onError(err)
			}
		}
	}
}
