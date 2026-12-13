package liveprovider

import (
	"bytes"
	"context"
	"crypto/hmac"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// Cloudflare is the Backend for Cloudflare Stream. It is built against the
// documented REST shapes (live inputs, clips, downloads) and has not run
// against a real account: the owner supplies the account id, token and
// customer code (docs: live-streaming-method.md, owner setup).
type Cloudflare struct {
	AccountID string
	Token     string
	// CustomerCode is the xxxx of customer-xxxx.cloudflarestream.com, where playback is served.
	CustomerCode string
	// Base is the API root; tests point it at a local server.
	Base   string
	Client *http.Client
	// PlaybackBase overrides the playback host in tests.
	PlaybackBase string
	// Wait bounds a clip or download made ready by Cloudflare; Pause is the gap between asks.
	Wait, Pause time.Duration
	// SignedPlayback makes new live inputs require a signed token to play; common signs one per viewer.
	SignedPlayback bool
}

func NewCloudflare(account, token, customerCode string) *Cloudflare {
	return &Cloudflare{AccountID: account, Token: token, CustomerCode: customerCode, Base: "https://api.cloudflare.com/client/v4",
		Client: &http.Client{Timeout: 20 * time.Second}, Wait: 3 * time.Minute, Pause: 3 * time.Second}
}

func (c *Cloudflare) Name() string { return "cloudflare" }

type cfEnvelope struct {
	Success bool            `json:"success"`
	Result  json.RawMessage `json:"result"`
	Errors  []struct {
		Message string `json:"message"`
	} `json:"errors"`
}

func (c *Cloudflare) do(ctx context.Context, method, path string, body any, out any) error {
	var rd io.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, fmt.Sprintf("%s/accounts/%s/stream%s", c.Base, c.AccountID, path), rd)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+c.Token)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	res, err := c.Client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return err
	}
	var env cfEnvelope
	if err := json.Unmarshal(raw, &env); err != nil || res.StatusCode >= 300 || !env.Success {
		msg := res.Status
		if len(env.Errors) > 0 {
			msg = env.Errors[0].Message
		}
		return fmt.Errorf("cloudflare %s %s: %s", method, path, msg)
	}
	if out != nil {
		return json.Unmarshal(env.Result, out)
	}
	return nil
}

type cfLiveInput struct {
	UID   string `json:"uid"`
	RTMPS struct {
		URL       string `json:"url"`
		StreamKey string `json:"streamKey"`
	} `json:"rtmps"`
	SRT struct {
		URL        string `json:"url"`
		StreamID   string `json:"streamId"`
		Passphrase string `json:"passphrase"`
	} `json:"srt"`
	WebRTC struct {
		URL string `json:"url"`
	} `json:"webRTC"`
}

func (c *Cloudflare) channelOf(in cfLiveInput) Channel {
	host := c.PlaybackBase
	if host == "" {
		host = "https://customer-" + c.CustomerCode + ".cloudflarestream.com"
	}
	srt := ""
	if in.SRT.URL != "" {
		srt = in.SRT.URL + "?streamid=" + in.SRT.StreamID + "&passphrase=" + in.SRT.Passphrase
	}
	return Channel{ID: in.UID, RTMPURL: in.RTMPS.URL, StreamKey: in.RTMPS.StreamKey, SRTURL: srt, WHIPURL: in.WebRTC.URL,
		Manifest: host + "/" + in.UID + "/manifest/video.m3u8", PlaybackKind: "ll_hls"}
}

func (c *Cloudflare) Open(ctx context.Context, spec ChannelSpec) (Channel, error) {
	var in cfLiveInput
	err := c.do(ctx, http.MethodPost, "/live_inputs", map[string]any{
		"meta":             map[string]string{"name": spec.StreamID},
		"recording":        map[string]any{"mode": "automatic", "requireSignedURLs": c.SignedPlayback},
		"preferLowLatency": true,
		"timeoutSeconds":   spec.IdleEndSeconds,
	}, &in)
	if err != nil {
		return Channel{}, err
	}
	return c.channelOf(in), nil
}

// Rotate opens a fresh live input and disables the old one: Cloudflare's key belongs to the input.
func (c *Cloudflare) Rotate(ctx context.Context, channel string) (Channel, error) {
	next, err := c.Open(ctx, ChannelSpec{StreamID: channel, IdleEndSeconds: 300})
	if err != nil {
		return Channel{}, err
	}
	return next, c.Close(ctx, channel)
}

func (c *Cloudflare) Close(ctx context.Context, channel string) error {
	return c.do(ctx, http.MethodPut, "/live_inputs/"+channel, map[string]any{"enabled": false}, nil)
}

// Connected reads the newest recording of the input: Cloudflare marks it
// live-inprogress while an encoder sends.
func (c *Cloudflare) Connected(ctx context.Context, channel string) (bool, error) {
	var list []cfVideo
	if err := c.do(ctx, http.MethodGet, "/live_inputs/"+channel+"/videos", nil, &list); err != nil {
		return false, err
	}
	return len(list) > 0 && list[0].Status.State == "live-inprogress", nil
}

type cfVideo struct {
	UID      string  `json:"uid"`
	Duration float64 `json:"duration"`
	Status   struct {
		State string `json:"state"`
	} `json:"status"`
}

// newestVideo is the input's newest recording in any state, including live-inprogress.
func (c *Cloudflare) newestVideo(ctx context.Context, channel string) (*cfVideo, error) {
	var list []cfVideo
	if err := c.do(ctx, http.MethodGet, "/live_inputs/"+channel+"/videos", nil, &list); err != nil {
		return nil, err
	}
	if len(list) == 0 {
		return nil, ErrNotReady
	}
	return &list[0], nil
}

func (c *Cloudflare) latestVideo(ctx context.Context, channel string) (*cfVideo, error) {
	v, err := c.newestVideo(ctx, channel)
	if err != nil {
		return nil, err
	}
	if v.Status.State != "ready" {
		return nil, ErrNotReady
	}
	return v, nil
}

func (c *Cloudflare) Recording(ctx context.Context, channel string) (Video, error) {
	v, err := c.latestVideo(ctx, channel)
	if err != nil {
		return Video{}, err
	}
	body, err := c.download(ctx, v.UID)
	return Video{Body: body, DurationS: int(v.Duration)}, err
}

func (c *Cloudflare) Clip(ctx context.Context, channel string, startS, endS int) (Video, error) {
	// A show in progress is cut from its live recording, whose uid is the input's newest video.
	source := channel
	if v, err := c.newestVideo(ctx, channel); err == nil {
		source = v.UID
	}
	var clip cfVideo
	if err := c.do(ctx, http.MethodPost, "/clip", map[string]any{
		"clippedFromVideoUID": source, "startTimeSeconds": startS, "endTimeSeconds": endS}, &clip); err != nil {
		return Video{}, err
	}
	body, err := c.download(ctx, clip.UID)
	return Video{Body: body, DurationS: endS - startS}, err
}

// download turns on the MP4 download of a video, waits for it, and returns the
// body to stream: the caller closes it. The file is never read into memory.
func (c *Cloudflare) download(ctx context.Context, uid string) (io.ReadCloser, error) {
	var d struct {
		Default struct {
			Status string `json:"status"`
			URL    string `json:"url"`
		} `json:"default"`
	}
	if err := c.do(ctx, http.MethodPost, "/"+uid+"/downloads", nil, &d); err != nil {
		return nil, err
	}
	deadline := time.Now().Add(c.Wait)
	for d.Default.Status != "ready" {
		if time.Now().After(deadline) {
			return nil, fmt.Errorf("cloudflare: download of %s not ready", uid)
		}
		select {
		case <-ctx.Done():
			return nil, ctx.Err()
		case <-time.After(c.Pause):
		}
		if err := c.do(ctx, http.MethodGet, "/"+uid+"/downloads", nil, &d); err != nil {
			return nil, err
		}
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, d.Default.URL, nil)
	if err != nil {
		return nil, err
	}
	// The API client's 20 s timeout would cut a long file off, so the body is fetched on a client without one.
	res, err := (&http.Client{Transport: c.Client.Transport}).Do(req)
	if err != nil {
		return nil, err
	}
	if res.StatusCode != http.StatusOK {
		res.Body.Close()
		return nil, fmt.Errorf("cloudflare download: %s", res.Status)
	}
	return res.Body, nil
}

// WebhookEvent is the part of a Cloudflare Stream live webhook the gateway reads.
type WebhookEvent struct {
	Data struct {
		EventType string `json:"event_type"`
		InputID   string `json:"input_id"`
	} `json:"data"`
}

// HandleWebhook turns a live_input.connected or live_input.disconnected
// webhook into ingest_connected or ingest_lost.
func (g *Gateway) HandleWebhook(ctx context.Context, body []byte) error {
	var ev WebhookEvent
	if err := json.Unmarshal(body, &ev); err != nil {
		return err
	}
	switch strings.TrimSpace(ev.Data.EventType) {
	case "live_input.connected":
		return g.Connected(ctx, ev.Data.InputID)
	case "live_input.disconnected", "live_input.errored":
		return g.Lost(ctx, ev.Data.InputID)
	}
	return nil
}

// WebhookSignatureOK checks a Webhook-Signature header ("time=…,sig1=…"):
// HMAC-SHA256 of "<time>.<body>" with the webhook secret, within five minutes.
func WebhookSignatureOK(secret, header string, body []byte, now time.Time) bool {
	var ts, sig string
	for _, part := range strings.Split(header, ",") {
		k, v, _ := strings.Cut(strings.TrimSpace(part), "=")
		switch k {
		case "time":
			ts = v
		case "sig1":
			sig = v
		}
	}
	var sec int64
	if _, err := fmt.Sscan(ts, &sec); err != nil || sig == "" || secret == "" {
		return false
	}
	if d := now.Sub(time.Unix(sec, 0)); d > 5*time.Minute || d < -5*time.Minute {
		return false
	}
	return hmac.Equal([]byte(hmacHex(secret, ts+"."+string(body))), []byte(sig))
}
