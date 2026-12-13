package liveprovider

import (
	"context"
	"io"
)

// Backend is the seam to a managed live service (Cloudflare Stream, Mux, a
// fake in tests). A Gateway turns live.requested into calls on it and what it
// reports into live.state, so common never learns which service runs.
type Backend interface {
	// Name is the provider value on live.state (cloudflare, fake, ...).
	Name() string
	// Open makes a channel for a stream: where the host publishes and where viewers play.
	Open(ctx context.Context, spec ChannelSpec) (Channel, error)
	// Rotate issues a new key and invalidates the old one.
	Rotate(ctx context.Context, channel string) (Channel, error)
	// Close stops the channel; publishing to it fails afterwards.
	Close(ctx context.Context, channel string) error
	// Recording is the finished recording of a closed channel as MP4 bytes and
	// its length; ErrNotReady while the service is still preparing it.
	Recording(ctx context.Context, channel string) (Video, error)
	// Connected reports whether an encoder is sending to the channel now; the
	// gateway polls it where the service's webhook is not wired.
	Connected(ctx context.Context, channel string) (bool, error)
	// Clip cuts [StartS, EndS] of the channel's recording, live or finished, as MP4 bytes.
	Clip(ctx context.Context, channel string, startS, endS int) (Video, error)
}

// ChannelSpec is what a stream needs of its channel.
type ChannelSpec struct {
	StreamID string
	HostID   string
	// MaxSeconds and IdleEndSeconds are the 4-hour cap and the 5-minute no-encoder limit.
	MaxSeconds     int
	IdleEndSeconds int
}

// Channel is an open channel.
type Channel struct {
	// ID is the service's name for the channel.
	ID string
	// RTMPURL and StreamKey are for the app's camera and any RTMP encoder; SRTURL for a crew's encoder.
	RTMPURL   string
	StreamKey string
	SRTURL    string
	// WHIPURL is the phone's WebRTC address (sub-second, not recorded by every service).
	WHIPURL string
	// Manifest is the playback address; PlaybackKind is hls or ll_hls.
	Manifest     string
	PlaybackKind string
}

// Video is a video the backend produced: bytes in MP4, or a stream in Body
// that the reader closes (a long show does not fit in memory).
type Video struct {
	MP4       []byte
	Body      io.ReadCloser
	DurationS int
}
