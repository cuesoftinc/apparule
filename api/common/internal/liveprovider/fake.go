package liveprovider

import (
	"context"
	"fmt"
	"sync"
)

// Fake is the in-memory Backend of tests and local runs with no provider account.
type Fake struct {
	mu        sync.Mutex
	n         int
	Channels  map[string]*FakeChannel
	FailOpen  bool
	FailClips bool
	// AutoConnect simulates an encoder that sends the moment a channel opens or is re-keyed, for staging.
	AutoConnect bool
	// ManifestURL, when set, is where every channel plays instead of the unplayable fake address: staging points it at a
	// public test stream so the frame sampler has real pictures to judge.
	ManifestURL string
}

// FakeChannel is what the fake remembers of one channel.
type FakeChannel struct {
	Key    string
	Closed bool
	Clips  [][2]int
	// Live is whether an encoder is sending, as Connected reports it.
	Live bool
	// Recording is what Recording returns once the channel is closed; nil means never ready.
	Recording []byte
	LengthS   int
}

func NewFake() *Fake { return &Fake{Channels: map[string]*FakeChannel{}} }

func (f *Fake) Name() string { return "fake" }

func (f *Fake) Open(_ context.Context, spec ChannelSpec) (Channel, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.FailOpen {
		return Channel{}, fmt.Errorf("fake: open refused")
	}
	f.n++
	id := fmt.Sprintf("fake-%d", f.n)
	f.Channels[id] = &FakeChannel{Key: fmt.Sprintf("%032d", f.n), Recording: []byte("mp4"), LengthS: 600, Live: f.AutoConnect}
	return f.channel(id), nil
}

func (f *Fake) channel(id string) Channel {
	c := f.Channels[id]
	return Channel{ID: id, RTMPURL: "rtmps://fake.example/live", StreamKey: c.Key, SRTURL: "srt://fake.example:778?streamid=" + id,
		WHIPURL: f.whipURL(id), Manifest: f.manifest(id), PlaybackKind: "ll_hls"}
}

func (f *Fake) manifest(id string) string {
	if f.ManifestURL != "" {
		return f.ManifestURL
	}
	return "https://fake.example/" + id + "/manifest/video.m3u8"
}

// whipURL is empty for a simulated encoder: nothing at fake.example takes a camera feed.
func (f *Fake) whipURL(id string) string {
	if f.AutoConnect {
		return ""
	}
	return "https://fake.example/whip/" + id
}

func (f *Fake) Rotate(_ context.Context, channel string) (Channel, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	c := f.Channels[channel]
	if c == nil {
		return Channel{}, fmt.Errorf("fake: no channel %s", channel)
	}
	f.n++
	c.Key = fmt.Sprintf("%032d", f.n)
	c.Live = f.AutoConnect
	return f.channel(channel), nil
}

func (f *Fake) Close(_ context.Context, channel string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if c := f.Channels[channel]; c != nil {
		c.Closed = true
	}
	return nil
}

func (f *Fake) Recording(_ context.Context, channel string) (Video, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	c := f.Channels[channel]
	if c == nil || !c.Closed || c.Recording == nil {
		return Video{}, ErrNotReady
	}
	return Video{MP4: c.Recording, DurationS: c.LengthS}, nil
}

func (f *Fake) Clip(_ context.Context, channel string, startS, endS int) (Video, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	c := f.Channels[channel]
	if f.FailClips || c == nil {
		return Video{}, fmt.Errorf("fake: clip refused")
	}
	c.Clips = append(c.Clips, [2]int{startS, endS})
	return Video{MP4: []byte(fmt.Sprintf("clip %d-%d", startS, endS)), DurationS: endS - startS}, nil
}

func (f *Fake) Connected(_ context.Context, channel string) (bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	c := f.Channels[channel]
	if c == nil {
		return false, fmt.Errorf("fake: no channel %s", channel)
	}
	return c.Live && !c.Closed, nil
}

// SetLive makes the encoder of a channel come or go, for tests.
func (f *Fake) SetLive(channel string, on bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if c := f.Channels[channel]; c != nil {
		c.Live = on
	}
}

// SimulatesEncoder reports that channels come up with their encoder already sending.
func (f *Fake) SimulatesEncoder() bool { return f.AutoConnect }
