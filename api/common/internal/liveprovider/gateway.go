package liveprovider

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"time"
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
}

// Gateway answers live.requested for a managed backend: it opens and closes
// channels, cuts clips, and reports ingest and recording state as live.state.
type Gateway struct {
	cfg   GatewayConfig
	be    Backend
	blobs Blobs
	out   Emitter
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
	return &Gateway{cfg: cfg, be: be, blobs: blobs, out: out}
}

// gatewayChannel is kept in storage so a restart and a webhook find the channel again.
type gatewayChannel struct {
	StreamID  string    `json:"stream_id"`
	Channel   string    `json:"channel"`
	Ended     bool      `json:"ended"`
	StartedAt time.Time `json:"started_at,omitempty"`
}

func (g *Gateway) key(id string) string {
	return fmt.Sprintf("%s/live/%s/gateway.json", g.blobs.Prefix(), id)
}
func (g *Gateway) byChannel(ch string) string {
	return fmt.Sprintf("%s/live/_channels/%s.json", g.blobs.Prefix(), ch)
}

func (g *Gateway) load(ctx context.Context, id string) (*gatewayChannel, error) {
	raw, err := g.blobs.Get(ctx, g.key(id))
	if err != nil {
		return nil, nil //nolint:nilerr // a stream the gateway never opened has no object
	}
	var c gatewayChannel
	return &c, json.Unmarshal(raw, &c)
}

func (g *Gateway) save(ctx context.Context, c *gatewayChannel) error {
	raw, _ := json.Marshal(c)
	if err := g.blobs.Put(ctx, g.key(c.StreamID), raw, "application/json"); err != nil {
		return err
	}
	return g.blobs.Put(ctx, g.byChannel(c.Channel), []byte(c.StreamID), "text/plain")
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
	if err := g.save(ctx, &gatewayChannel{StreamID: req.StreamID, Channel: ch.ID}); err != nil {
		return err
	}
	return g.emit(ctx, requestID, channelReady(req.StreamID, g.be.Name(), ch))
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
	if ch.ID != c.Channel {
		c.Channel = ch.ID
		if err := g.save(ctx, c); err != nil {
			return err
		}
	}
	return g.emit(ctx, requestID, channelReady(id, g.be.Name(), ch))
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
	return g.publishRecording(ctx, c)
}

// publishRecording waits for the backend's recording, stores it under the
// stream's prefix and announces it; no recording is not an error.
func (g *Gateway) publishRecording(ctx context.Context, c *gatewayChannel) error {
	deadline := g.cfg.Now().Add(g.cfg.RecordingWait)
	for {
		m, err := g.be.Recording(ctx, c.Channel)
		if err == nil {
			return g.announce(ctx, c.StreamID, "recording.mp4", "recording_ready", "", m)
		}
		if !errors.Is(err, ErrNotReady) || !g.cfg.Now().Before(deadline) {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(g.cfg.Poll):
		}
	}
}

func (g *Gateway) announce(ctx context.Context, streamID, name, state, highlightID string, m Video) error {
	if len(m.MP4) == 0 {
		return nil
	}
	sum := sha256.Sum256(m.MP4)
	key := fmt.Sprintf("%s/live/%s/%s", g.blobs.Prefix(), streamID, name)
	if err := g.blobs.Put(ctx, key, m.MP4, "video/mp4"); err != nil {
		return err
	}
	return g.emit(ctx, "", StateMessage{StreamID: streamID, State: state, DurationS: m.DurationS, HighlightID: highlightID,
		Recording: &ObjectRef{Bucket: g.blobs.Bucket(), Key: key, Size: len(m.MP4), ContentType: "video/mp4", SHA256: hex.EncodeToString(sum[:])}})
}

func (g *Gateway) clip(ctx context.Context, req Request) error {
	c, err := g.load(ctx, req.StreamID)
	if err != nil || c == nil || !streamIDPattern.MatchString(req.HighlightID) {
		return err
	}
	m, err := g.be.Clip(ctx, c.Channel, req.StartS, req.EndS)
	if err != nil || len(m.MP4) == 0 {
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
	return g.emit(ctx, "", StateMessage{StreamID: string(raw), State: state})
}
