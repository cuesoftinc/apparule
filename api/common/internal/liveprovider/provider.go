// Package liveprovider is the local live channel provider (LIVE_PROVIDER
// mediamtx, live.requested.schema.json): it answers the live.requested lane
// with live.state for a MediaMTX server, so a host's app can publish over RTMP
// and viewers can play HLS on a local stack. The cloud provider is the Google
// Live Stream API (C66); both speak the same two events.
package liveprovider

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"
)

// Blobs is the slice of object storage a channel's state needs.
type Blobs interface {
	Prefix() string
	Bucket() string
	Put(ctx context.Context, key string, data []byte, contentType string) error
	Get(ctx context.Context, key string) ([]byte, error)
}

// Media is the slice of the MediaMTX control API the provider uses.
type Media interface {
	// Ready is the set of path names that have a publisher sending media.
	Ready(ctx context.Context) (map[string]bool, error)
	// Kick drops whoever publishes to the path.
	Kick(ctx context.Context, path string) error
}

// Emitter sends one live.state message.
type Emitter interface {
	Emit(ctx context.Context, requestID string, msg StateMessage) error
}

// StateMessage is the payload of apparule.live.state.
type StateMessage struct {
	StreamID         string  `json:"stream_id"`
	State            string  `json:"state"`
	At               string  `json:"at"`
	Provider         string  `json:"provider,omitempty"`
	ProviderChannel  string  `json:"provider_channel,omitempty"`
	Ingest           *Ingest `json:"ingest,omitempty"`
	PlaybackManifest string  `json:"playback_manifest,omitempty"`
	Reason           string  `json:"reason,omitempty"`
	// FrameDecisionID is the api/moderation decision that cut the stream (on a cut for an unsafe frame).
	FrameDecisionID string `json:"frame_decision_id,omitempty"`
	// Recording and DurationS ride recording_ready; Recording and HighlightID ride clip_ready.
	Recording    *ObjectRef `json:"recording,omitempty"`
	DurationS    int        `json:"duration_s,omitempty"`
	PlaybackKind string     `json:"playback_kind,omitempty"`
	HighlightID  string     `json:"highlight_id,omitempty"`
}

// ObjectRef is an object in storage (defs.schema.json object_ref).
type ObjectRef struct {
	Bucket      string `json:"bucket"`
	Key         string `json:"key"`
	Size        int    `json:"size"`
	ContentType string `json:"content_type"`
	SHA256      string `json:"sha256"`
}

// Ingest is where the host's encoder publishes.
type Ingest struct {
	URL       string `json:"url"`
	StreamKey string `json:"stream_key"`
	SRTURL    string `json:"srt_url,omitempty"`
	WebRTCURL string `json:"webrtc_url,omitempty"`
}

// Config is where the provider is reached from outside the compose network.
type Config struct {
	// PublicHost is the host an encoder and a player reach MediaMTX on.
	PublicHost string
	RTMPPort   int
	HLSPort    int
	// RecordingsDir is where MediaMTX writes each stream's recording; empty
	// turns replays off.
	RecordingsDir string
	// RecordingWait is how long a closing recording is waited for after an end.
	RecordingWait time.Duration
	Now           func() time.Time
	// NewSecret makes a stream key secret; random unless a test sets it.
	NewSecret func() string
}

// channel is what the provider remembers about one stream, kept in storage so
// a restart forgets nothing.
type channel struct {
	StreamID  string `json:"stream_id"`
	Secret    string `json:"secret"`
	Ended     bool   `json:"ended"`
	Connected bool   `json:"connected"`
	// FirstConnected is when the encoder first sent media, for the replay's length.
	FirstConnected time.Time `json:"first_connected,omitempty"`
}

// Provider answers live requests and watches the publishers.
type Provider struct {
	cfg   Config
	blobs Blobs
	media Media
	out   Emitter

	mu       sync.Mutex
	channels map[string]*channel
}

func New(cfg Config, blobs Blobs, media Media, out Emitter) *Provider {
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	if cfg.RecordingWait == 0 {
		cfg.RecordingWait = 20 * time.Second
	}
	if cfg.NewSecret == nil {
		cfg.NewSecret = func() string {
			b := make([]byte, 16)
			_, _ = rand.Read(b)
			return hex.EncodeToString(b)
		}
	}
	return &Provider{cfg: cfg, blobs: blobs, media: media, out: out, channels: map[string]*channel{}}
}

// Request is the payload of apparule.live.requested.
type Request struct {
	StreamID    string `json:"stream_id"`
	Action      string `json:"action"`
	Reason      string `json:"reason"`
	HighlightID string `json:"highlight_id,omitempty"`
	StartS      int    `json:"start_s,omitempty"`
	EndS        int    `json:"end_s,omitempty"`
}

var streamIDPattern = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)

// PathOf is the MediaMTX path of a stream.
func PathOf(streamID string) string { return "live/" + streamID }

// StreamOf is the stream id of a MediaMTX path, or "" for a path that is not one.
func StreamOf(path string) string {
	id, ok := strings.CutPrefix(path, "live/")
	if !ok || !streamIDPattern.MatchString(id) {
		return ""
	}
	return id
}

func (p *Provider) stateKey(id string) string {
	return fmt.Sprintf("%s/live/%s/provider.json", p.blobs.Prefix(), id)
}

func (p *Provider) manifest(id string) string {
	return fmt.Sprintf("http://%s:%d/%s/index.m3u8", p.cfg.PublicHost, p.cfg.HLSPort, PathOf(id))
}

// load reads a channel from memory or storage; nil when the provider never
// opened one.
func (p *Provider) load(ctx context.Context, id string) (*channel, error) {
	p.mu.Lock()
	ch := p.channels[id]
	p.mu.Unlock()
	if ch != nil {
		return ch, nil
	}
	raw, err := p.blobs.Get(ctx, p.stateKey(id))
	if err != nil {
		return nil, nil //nolint:nilerr // a stream the provider never saw has no object
	}
	var stored channel
	if err := json.Unmarshal(raw, &stored); err != nil {
		return nil, err
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	if existing := p.channels[id]; existing != nil {
		return existing, nil
	}
	p.channels[id] = &stored
	return &stored, nil
}

func (p *Provider) save(ctx context.Context, ch *channel) error {
	p.mu.Lock()
	raw, err := json.Marshal(ch)
	p.mu.Unlock()
	if err != nil {
		return err
	}
	return p.blobs.Put(ctx, p.stateKey(ch.StreamID), raw, "application/json")
}

func (p *Provider) emit(ctx context.Context, requestID string, msg StateMessage) error {
	msg.At = p.cfg.Now().UTC().Format(time.RFC3339Nano)
	if requestID == "" {
		requestID = fmt.Sprintf("%s:%s:%d", msg.StreamID, msg.State, p.cfg.Now().UnixNano())
	}
	return p.out.Emit(ctx, requestID, msg)
}

// OnRequest handles one live.requested message (kafka.Handler).
func (p *Provider) OnRequest(ctx context.Context, requestID string, raw json.RawMessage) error {
	var req Request
	if err := json.Unmarshal(raw, &req); err != nil {
		return err
	}
	if !streamIDPattern.MatchString(req.StreamID) {
		return nil
	}
	switch req.Action {
	case "create", "rotate_key":
		return p.open(ctx, requestID, req.StreamID)
	case "start":
		return nil
	case "end":
		return p.end(ctx, requestID, req)
	}
	return nil
}

func (p *Provider) open(ctx context.Context, requestID, id string) error {
	ch, err := p.load(ctx, id)
	if err != nil {
		return err
	}
	if ch == nil {
		ch = &channel{StreamID: id}
		p.mu.Lock()
		p.channels[id] = ch
		p.mu.Unlock()
	}
	if ch.Ended {
		return nil
	}
	p.mu.Lock()
	ch.Secret, ch.Connected = p.cfg.NewSecret(), false
	p.mu.Unlock()
	if err := p.media.Kick(ctx, PathOf(id)); err != nil {
		return err
	}
	if err := p.save(ctx, ch); err != nil {
		return err
	}
	return p.emit(ctx, requestID, StateMessage{
		StreamID: id, State: "channel_ready", Provider: "mediamtx", ProviderChannel: PathOf(id),
		Ingest:           &Ingest{URL: fmt.Sprintf("rtmp://%s:%d/live", p.cfg.PublicHost, p.cfg.RTMPPort), StreamKey: p.streamKey(ch)},
		PlaybackManifest: p.manifest(id),
	})
}

// streamKey is what the encoder appends to the ingest address: the path's
// last part and the secret MediaMTX asks this provider to check.
func (p *Provider) streamKey(ch *channel) string {
	return ch.StreamID + "?key=" + ch.Secret
}

func (p *Provider) end(ctx context.Context, requestID string, req Request) error {
	ch, err := p.load(ctx, req.StreamID)
	if err != nil {
		return err
	}
	if ch == nil || ch.Ended {
		return nil
	}
	p.mu.Lock()
	ch.Ended, ch.Connected = true, false
	p.mu.Unlock()
	if err := p.save(ctx, ch); err != nil {
		return err
	}
	if err := p.media.Kick(ctx, PathOf(ch.StreamID)); err != nil {
		return err
	}
	reason := req.Reason
	switch reason {
	case "host", "idle", "cap", "staff":
	default:
		reason = "idle"
	}
	if err := p.emit(ctx, requestID, StateMessage{StreamID: ch.StreamID, State: "ended", Reason: reason}); err != nil {
		return err
	}
	return p.publishRecording(ctx, ch)
}

// Allow decides MediaMTX's auth callback: an encoder publishes to a stream's
// own path with the stream's key, and anyone may play a stream the provider
// opened and has not ended.
func (p *Provider) Allow(ctx context.Context, action, path, query string) bool {
	switch action {
	case "api", "metrics", "pprof":
		return true
	}
	id := StreamOf(path)
	if id == "" {
		return false
	}
	ch, err := p.load(ctx, id)
	if err != nil || ch == nil || ch.Ended {
		return false
	}
	switch action {
	case "publish":
		values, err := url.ParseQuery(query)
		if err != nil {
			return false
		}
		p.mu.Lock()
		secret := ch.Secret
		p.mu.Unlock()
		return secret != "" && subtle.ConstantTimeCompare([]byte(values.Get("key")), []byte(secret)) == 1
	case "read", "playback":
		return true
	}
	return false
}

// Poll compares the paths MediaMTX has media on with what each channel last
// reported and sends ingest_connected and ingest_lost on a change.
func (p *Provider) Poll(ctx context.Context) error {
	ready, err := p.media.Ready(ctx)
	if err != nil {
		return err
	}
	for path := range ready {
		if id := StreamOf(path); id != "" {
			if _, err := p.load(ctx, id); err != nil {
				return err
			}
		}
	}
	p.mu.Lock()
	var rise, fall []*channel
	for id, ch := range p.channels {
		on := ready[PathOf(id)] && !ch.Ended
		switch {
		case on && !ch.Connected:
			ch.Connected = true
			if ch.FirstConnected.IsZero() {
				ch.FirstConnected = p.cfg.Now().UTC()
			}
			rise = append(rise, ch)
		case !on && ch.Connected:
			ch.Connected = false
			fall = append(fall, ch)
		}
	}
	p.mu.Unlock()
	var errs []error
	for _, ch := range rise {
		errs = append(errs, p.emit(ctx, "", StateMessage{StreamID: ch.StreamID, State: "ingest_connected"}))
	}
	for _, ch := range fall {
		errs = append(errs, p.emit(ctx, "", StateMessage{StreamID: ch.StreamID, State: "ingest_lost"}))
	}
	return errors.Join(errs...)
}

// pollWarnEvery is how many consecutive failed polls pass between repeats of
// the same warning.
const pollWarnEvery = 300

// shouldReport is true for the first failed poll of a streak and every
// pollWarnEvery-th one after it.
func shouldReport(streak int) bool { return streak == 1 || streak%pollWarnEvery == 0 }

// Run polls until ctx ends; onError hears the first failure of a streak and
// then one in every pollWarnEvery.
func (p *Provider) Run(ctx context.Context, every time.Duration, onError func(error)) {
	t := time.NewTicker(every)
	defer t.Stop()
	streak := 0
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if err := p.Poll(ctx); err != nil {
				streak++
				if onError != nil && shouldReport(streak) {
					onError(err)
				}
			} else {
				streak = 0
			}
		}
	}
}
