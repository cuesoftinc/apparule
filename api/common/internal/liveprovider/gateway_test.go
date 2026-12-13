package liveprovider

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

const highlightID = "1b2c3d4e-5f60-4718-8293-a4b5c6d7e8f9"

func newGateway(t *testing.T, be Backend) (*Gateway, *fakeOut, *memBlobs) {
	t.Helper()
	blobs, out := &memBlobs{}, &fakeOut{}
	g := NewGateway(GatewayConfig{RecordingWait: 5 * time.Second, Poll: time.Millisecond,
		Now: func() time.Time { return time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC) }}, be, blobs, out)
	return g, out, blobs
}

func ask(t *testing.T, g *Gateway, req Request) {
	t.Helper()
	raw, _ := json.Marshal(req)
	if err := g.OnRequest(context.Background(), "req:"+req.Action, raw); err != nil {
		t.Fatalf("%s: %v", req.Action, err)
	}
}

func TestGatewayOpensAChannelWithEveryIngestRoute(t *testing.T) {
	be := NewFake()
	g, out, _ := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if len(out.sent) != 1 || out.sent[0].msg.State != "channel_ready" {
		t.Fatalf("states %v", out.states())
	}
	m := out.sent[0].msg
	if m.Provider != "fake" || m.Ingest.URL != "rtmps://fake.example/live" || !strings.HasPrefix(m.Ingest.SRTURL, "srt://") ||
		!strings.HasPrefix(m.Ingest.WebRTCURL, "https://") || m.PlaybackKind != "ll_hls" || len(m.Ingest.StreamKey) < 16 {
		t.Fatalf("channel_ready: %+v %+v", m, m.Ingest)
	}
	// A redelivered create re-keys the channel; it never opens a second one.
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if len(be.Channels) != 1 || len(out.sent) != 2 || out.sent[1].msg.Ingest.StreamKey == m.Ingest.StreamKey {
		t.Fatalf("channels %d, keys %q %q", len(be.Channels), m.Ingest.StreamKey, out.sent[1].msg.Ingest.StreamKey)
	}
	be.FailOpen = true
	other := "7a1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b"
	ask(t, g, Request{StreamID: other, Action: "create"})
	if last := out.sent[len(out.sent)-1].msg; last.State != "failed" || last.Reason != "provider_error" {
		t.Fatalf("a refused open: %+v", last)
	}
}

func TestGatewayEndPublishesTheRecordingAndClipsAreCut(t *testing.T) {
	be := NewFake()
	g, out, blobs := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	ask(t, g, Request{StreamID: streamID, Action: "clip", HighlightID: highlightID, StartS: 30, EndS: 60})
	clip := out.sent[len(out.sent)-1].msg
	wantKey := "apparule/test/live/" + streamID + "/clips/" + highlightID + ".mp4"
	if clip.State != "clip_ready" || clip.HighlightID != highlightID || clip.Recording.Key != wantKey || clip.Recording.Bucket != "bucket-test" ||
		string(blobs.data[wantKey]) != "clip 30-60" || be.Channels["fake-1"].Clips[0] != [2]int{30, 60} {
		t.Fatalf("clip: %+v", clip)
	}
	be.FailClips = true
	ask(t, g, Request{StreamID: streamID, Action: "clip", HighlightID: highlightID, StartS: 70, EndS: 90})
	if last := out.sent[len(out.sent)-1].msg; last.State != "clip_failed" || last.HighlightID != highlightID {
		t.Fatalf("a failed clip: %+v", last)
	}
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	states := out.states()
	if got := strings.Join(states[len(states)-2:], ","); got != "ended,recording_ready" || !be.Channels["fake-1"].Closed {
		t.Fatalf("end: %v", states)
	}
	rec := out.sent[len(out.sent)-1].msg
	if rec.DurationS != 600 || rec.Recording.Key != "apparule/test/live/"+streamID+"/recording.mp4" {
		t.Fatalf("recording: %+v", rec)
	}
	n := len(out.sent)
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	if len(out.sent) != n {
		t.Fatalf("a second end sent %d more", len(out.sent)-n)
	}
}

func TestGatewayWaitsForARecordingThatIsNotReady(t *testing.T) {
	be := NewFake()
	g, out, _ := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Recording = nil
	g.cfg.RecordingWait = 0
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "idle"})
	if got := out.states(); got[len(got)-1] != "ended" {
		t.Fatalf("no recording, no recording_ready: %v", got)
	}
}

func TestGatewayMessagesMatchTheContract(t *testing.T) {
	contract, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	be := NewFake()
	g, out, _ := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if err := g.Connected(context.Background(), "fake-1"); err != nil {
		t.Fatal(err)
	}
	if err := g.Lost(context.Background(), "fake-1"); err != nil {
		t.Fatal(err)
	}
	ask(t, g, Request{StreamID: streamID, Action: "clip", HighlightID: highlightID, StartS: 0, EndS: 30})
	be.FailClips = true
	ask(t, g, Request{StreamID: streamID, Action: "clip", HighlightID: highlightID, StartS: 40, EndS: 70})
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "cap"})
	if len(out.sent) != 7 {
		t.Fatalf("states %v", out.states())
	}
	for _, s := range out.sent {
		raw, _ := json.Marshal(s.msg)
		if err := contract.Validate(kafka.EventLiveState, raw); err != nil {
			t.Errorf("%s: %v", s.msg.State, err)
		}
	}
	req, _ := json.Marshal(map[string]any{"stream_id": streamID, "action": "clip", "highlight_id": highlightID, "start_s": 1, "end_s": 30})
	if err := contract.Validate(kafka.EventLiveRequested, req); err != nil {
		t.Errorf("clip request: %v", err)
	}
	bad, _ := json.Marshal(map[string]any{"stream_id": streamID, "action": "clip"})
	if contract.Validate(kafka.EventLiveRequested, bad) == nil {
		t.Error("a clip request with no window passes the contract")
	}
}

func sign(secret string, at time.Time, body string) string {
	ts := fmt.Sprint(at.Unix())
	return "time=" + ts + ",sig1=" + hmacHex(secret, ts+"."+body)
}

func TestWebhookReportsTheEncoderAndRefusesAForgery(t *testing.T) {
	be := NewFake()
	g, out, _ := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	srv := httptest.NewServer(WebhookHandler(g, Secrets{Stream: "whsec"}, func() time.Time { return now }))
	defer srv.Close()
	post := func(sig, body string) int {
		req, _ := http.NewRequest(http.MethodPost, srv.URL, strings.NewReader(body))
		req.Header.Set("Webhook-Signature", sig)
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	body := `{"data":{"event_type":"live_input.connected","input_id":"fake-1"}}`
	if c := post(sign("whsec", now, body), body); c != 204 {
		t.Fatalf("signed: %d", c)
	}
	if last := out.sent[len(out.sent)-1].msg; last.State != "ingest_connected" || last.StreamID != streamID {
		t.Fatalf("webhook: %+v", last)
	}
	lost := `{"data":{"event_type":"live_input.disconnected","input_id":"fake-1"}}`
	post(sign("whsec", now, lost), lost)
	if last := out.sent[len(out.sent)-1].msg; last.State != "ingest_lost" {
		t.Fatalf("disconnect: %+v", last)
	}
	n := len(out.sent)
	for name, sig := range map[string]string{"wrong secret": sign("other", now, body), "stale": sign("whsec", now.Add(-time.Hour), body), "none": "", "tampered body": sign("whsec", now, body+" ")} {
		if c := post(sig, body); c != 401 {
			t.Fatalf("%s: %d", name, c)
		}
	}
	if len(out.sent) != n {
		t.Fatal("a forged webhook reached the lane")
	}
}

func TestCloudflareAdapterSpeaksTheDocumentedShapes(t *testing.T) {
	var calls []string
	mux := http.NewServeMux()
	reply := func(w http.ResponseWriter, result string) {
		fmt.Fprintf(w, `{"success":true,"result":%s}`, result)
	}
	mux.HandleFunc("/accounts/acct/stream/live_inputs", func(w http.ResponseWriter, r *http.Request) {
		calls = append(calls, r.Method+" live_inputs")
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		if r.Header.Get("Authorization") != "Bearer tok" || body["preferLowLatency"] != true || body["recording"].(map[string]any)["mode"] != "automatic" {
			t.Errorf("open: %v %v", r.Header, body)
		}
		reply(w, `{"uid":"in1","rtmps":{"url":"rtmps://live.cloudflare.com:443/live/","streamKey":"k-0123456789abcdef"},"srt":{"url":"srt://live.cloudflare.com:778","streamId":"in1","passphrase":"pw"},"webRTC":{"url":"https://whip.example/in1"}}`)
	})
	mux.HandleFunc("/accounts/acct/stream/live_inputs/in1", func(w http.ResponseWriter, r *http.Request) {
		calls = append(calls, r.Method+" close")
		reply(w, `{}`)
	})
	mux.HandleFunc("/accounts/acct/stream/live_inputs/in1/videos", func(w http.ResponseWriter, r *http.Request) {
		reply(w, `[{"uid":"vid1","duration":754.2,"status":{"state":"ready"}}]`)
	})
	mux.HandleFunc("/accounts/acct/stream/clip", func(w http.ResponseWriter, r *http.Request) {
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		if body["clippedFromVideoUID"] != "vid1" || body["startTimeSeconds"] != float64(30) || body["endTimeSeconds"] != float64(60) {
			t.Errorf("clip body: %v", body)
		}
		reply(w, `{"uid":"clip1","status":{"state":"queued"}}`)
	})
	mux.HandleFunc("/accounts/acct/stream/vid1/downloads", func(w http.ResponseWriter, r *http.Request) {
		reply(w, `{"default":{"status":"ready","url":"`+"http://"+r.Host+`/dl/vid1.mp4"}}`)
	})
	mux.HandleFunc("/accounts/acct/stream/clip1/downloads", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			reply(w, `{"default":{"status":"inprogress","url":""}}`)
			return
		}
		reply(w, `{"default":{"status":"ready","url":"`+"http://"+r.Host+`/dl/clip1.mp4"}}`)
	})
	mux.HandleFunc("/dl/", func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "bytes of "+r.URL.Path) })
	srv := httptest.NewServer(mux)
	defer srv.Close()
	cf := NewCloudflare("acct", "tok", "abc123")
	cf.Base, cf.Pause, cf.Wait = srv.URL, time.Millisecond, time.Second
	ctx := context.Background()

	ch, err := cf.Open(ctx, ChannelSpec{StreamID: streamID, IdleEndSeconds: 300})
	if err != nil {
		t.Fatal(err)
	}
	if ch.ID != "in1" || ch.StreamKey != "k-0123456789abcdef" || ch.SRTURL != "srt://live.cloudflare.com:778?streamid=in1&passphrase=pw" || ch.WHIPURL != "https://whip.example/in1" ||
		ch.Manifest != "https://customer-abc123.cloudflarestream.com/in1/manifest/video.m3u8" || ch.PlaybackKind != "ll_hls" {
		t.Fatalf("channel: %+v", ch)
	}
	rec, err := cf.Recording(ctx, "in1")
	if err != nil || readAll(t, rec) != "bytes of /dl/vid1.mp4" || rec.DurationS != 754 {
		t.Fatalf("recording: %v %+v", err, rec)
	}
	clip, err := cf.Clip(ctx, "in1", 30, 60)
	if err != nil || readAll(t, clip) != "bytes of /dl/clip1.mp4" || clip.DurationS != 30 {
		t.Fatalf("clip: %v %+v", err, clip)
	}
	if err := cf.Close(ctx, "in1"); err != nil {
		t.Fatal(err)
	}
	bad := NewCloudflare("acct", "tok", "abc123")
	bad.Base = srv.URL + "/missing"
	if _, err := bad.Open(ctx, ChannelSpec{}); err == nil {
		t.Fatal("an error from the API passed as success")
	}
}

func TestPollReportsTheEncoderComingAndGoingWithoutAWebhook(t *testing.T) {
	be := NewFake()
	g, out, _ := newGateway(t, be)
	ctx := context.Background()
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if err := g.Poll(ctx); err != nil || len(out.sent) != 1 {
		t.Fatalf("a channel with no encoder reports nothing: %v %v", err, out.states())
	}
	be.SetLive("fake-1", true)
	if err := g.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	if got := out.states(); got[len(got)-1] != "ingest_connected" || out.sent[len(out.sent)-1].msg.StreamID != streamID {
		t.Fatalf("states %v", got)
	}
	n := len(out.sent)
	_ = g.Poll(ctx)
	if len(out.sent) != n {
		t.Fatalf("a second poll said it again: %v", out.states())
	}
	be.SetLive("fake-1", false)
	_ = g.Poll(ctx)
	if got := out.states(); got[len(got)-1] != "ingest_lost" {
		t.Fatalf("states %v", got)
	}
	// An ended stream is not asked about, and leaves the poller's list.
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	n = len(out.sent)
	be.SetLive("fake-1", true)
	_ = g.Poll(ctx)
	_ = g.Poll(ctx)
	if len(out.sent) != n || len(g.watched(ctx)) != 0 {
		t.Fatalf("an ended stream is still watched: %v %v", out.states(), g.watched(ctx))
	}
}

func TestPollFetchesARecordingThatWasNotReadyAtTheEnd(t *testing.T) {
	be := NewFake()
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	g, out, _ := newGateway(t, be)
	g.cfg.Now = func() time.Time { return now }
	g.cfg.RecordingWait = 0
	ctx := context.Background()
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Recording = nil
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	if got := out.states(); got[len(got)-1] != "ended" || len(g.watched(ctx)) != 1 {
		t.Fatalf("pending recording is not kept: %v %v", got, g.watched(ctx))
	}
	_ = g.Poll(ctx)
	if got := out.states(); got[len(got)-1] != "ended" {
		t.Fatalf("a recording that is not ready was announced: %v", got)
	}
	be.Channels["fake-1"].Recording = []byte("mp4")
	if err := g.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	if got := out.states(); got[len(got)-1] != "recording_ready" {
		t.Fatalf("states %v", got)
	}
	n := len(out.sent)
	_ = g.Poll(ctx)
	if len(out.sent) != n || len(g.watched(ctx)) != 0 {
		t.Fatalf("announced twice or still watched: %v", out.states())
	}
}

func TestPollGivesUpOnARecordingAfterAnHour(t *testing.T) {
	be := NewFake()
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	g, out, _ := newGateway(t, be)
	g.cfg.Now = func() time.Time { return now }
	g.cfg.RecordingWait = 0
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Recording = nil
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	now = now.Add(61 * time.Minute)
	be.Channels["fake-1"].Recording = []byte("mp4")
	_ = g.Poll(context.Background())
	if got := out.states(); got[len(got)-1] != "ended" || len(g.watched(context.Background())) != 0 {
		t.Fatalf("a recording an hour late was still fetched: %v", got)
	}
}

func TestWithNoWebhookSecretTheRouteRefusesEverything(t *testing.T) {
	g, out, _ := newGateway(t, NewFake())
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	body := `{"data":{"event_type":"live_input.connected","input_id":"fake-1"}}`
	for name, h := range map[string]http.Handler{
		"off":             WebhookOff(),
		"an empty secret": WebhookHandler(g, Secrets{}, func() time.Time { return now }),
	} {
		srv := httptest.NewServer(h)
		for _, sig := range []string{sign("", now, body), sign("whsec", now, body), ""} {
			req, _ := http.NewRequest(http.MethodPost, srv.URL, strings.NewReader(body))
			req.Header.Set("Webhook-Signature", sig)
			res, err := http.DefaultClient.Do(req)
			if err != nil {
				t.Fatal(err)
			}
			res.Body.Close()
			if res.StatusCode != 401 && res.StatusCode != 403 {
				t.Fatalf("%s accepted a request: %d", name, res.StatusCode)
			}
		}
		srv.Close()
	}
	if len(out.sent) != 1 {
		t.Fatalf("a refused webhook reached the lane: %v", out.states())
	}
}

func TestCloudflareConnectedReadsTheNewestRecordingState(t *testing.T) {
	state := "live-inprogress"
	mux := http.NewServeMux()
	mux.HandleFunc("/accounts/acct/stream/live_inputs/in1/videos", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, `{"success":true,"result":[{"uid":"v","status":{"state":%q}}]}`, state)
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()
	cf := NewCloudflare("acct", "tok", "abc")
	cf.Base = srv.URL
	on, err := cf.Connected(context.Background(), "in1")
	if err != nil || !on {
		t.Fatalf("live-inprogress: %v %v", on, err)
	}
	state = "ready"
	if on, _ := cf.Connected(context.Background(), "in1"); on {
		t.Fatal("a finished recording reads as connected")
	}
}

func readAll(t *testing.T, v Video) string {
	t.Helper()
	if v.Body == nil {
		return string(v.MP4)
	}
	defer v.Body.Close()
	raw, err := io.ReadAll(v.Body)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

// Cloudflare Notifications carry the shared secret in Cf-Webhook-Auth, with no Webhook-Signature.
func TestWebhookAcceptsCloudflareNotificationsSecret(t *testing.T) {
	g, out, _ := newGateway(t, NewFake())
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	srv := httptest.NewServer(WebhookHandler(g, Secrets{Stream: "hmac-key", Notification: "whsec"}, nil))
	defer srv.Close()
	body := `{"data":{"event_type":"live_input.connected","input_id":"fake-1"}}`
	post := func(secret string) int {
		req, _ := http.NewRequest(http.MethodPost, srv.URL, strings.NewReader(body))
		if secret != "" {
			req.Header.Set("cf-webhook-auth", secret)
		}
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	if code := post("wrong"); code != 401 {
		t.Fatalf("a wrong secret: %d", code)
	}
	if code := post(""); code != 401 {
		t.Fatalf("no credential: %d", code)
	}
	if code := post("hmac-key"); code != 401 {
		t.Fatalf("the Stream HMAC key in cf-webhook-auth: %d", code)
	}
	if got := out.states(); len(got) != 1 {
		t.Fatalf("a refused delivery reached the lane: %v", got)
	}
	if code := post("whsec"); code != 204 {
		t.Fatalf("the shared secret: %d", code)
	}
	if got := out.states(); got[len(got)-1] != "ingest_connected" {
		t.Fatalf("states %v", got)
	}
}

// Where a webhook reports the encoder the poller still fetches a recording that was not ready, and leaves the encoder alone.
func TestRecordingsOnlyPollFetchesRecordingsButNotTheEncoder(t *testing.T) {
	be := NewFake()
	g, out, _ := newGateway(t, be)
	g.cfg.RecordingsOnly = true
	g.cfg.RecordingWait = 0
	ctx := context.Background()
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	be.Channels["fake-1"].Live = true
	if err := g.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	if got := out.states(); len(got) != 1 {
		t.Fatalf("the poller reported the encoder the webhook owns: %v", got)
	}
	be.Channels["fake-1"].Recording = nil
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	be.Channels["fake-1"].Recording = []byte("mp4")
	if err := g.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	if got := out.states(); got[len(got)-1] != "recording_ready" {
		t.Fatalf("a pending recording was not fetched in webhook mode: %v", got)
	}
}

// streamBlobs counts what it is streamed without keeping it, as a bucket writer would.
type streamBlobs struct {
	memBlobs
	streamed int64
	puts     int
}

func (s *streamBlobs) Put(ctx context.Context, key string, data []byte, ct string) error {
	s.puts++
	return s.memBlobs.Put(ctx, key, data, ct)
}

func (s *streamBlobs) PutStream(_ context.Context, _ string, r io.Reader, _ string) (int64, error) {
	n, err := io.Copy(io.Discard, r)
	s.streamed = n
	return n, err
}

type longVideo struct {
	Backend
	size int64
}

func (l longVideo) Recording(context.Context, string) (Video, error) {
	return Video{Body: io.NopCloser(io.LimitReader(zeros{}, l.size)), DurationS: 7200}, nil
}

type zeros struct{}

func (zeros) Read(p []byte) (int, error) { clear(p); return len(p), nil }

// A recording longer than the old 2 GiB read cap is stored whole, streamed, never buffered.
func TestARecordingPastTwoGiBIsStreamedToStorageWhole(t *testing.T) {
	const size = 2<<30 + 1<<20
	blobs, out := &streamBlobs{}, &fakeOut{}
	g := NewGateway(GatewayConfig{RecordingWait: time.Second, Poll: time.Millisecond}, longVideo{Backend: NewFake(), size: size}, blobs, out)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	ask(t, g, Request{StreamID: streamID, Action: "end", Reason: "host"})
	got := out.sent[len(out.sent)-1].msg
	if got.State != "recording_ready" || got.Recording == nil || int64(got.Recording.Size) != size || blobs.streamed != size {
		t.Fatalf("recording: %+v streamed %d", got, blobs.streamed)
	}
	if want := sha256.Sum256(nil); got.Recording.SHA256 == hex.EncodeToString(want[:]) || len(got.Recording.SHA256) != 64 {
		t.Fatalf("digest %q", got.Recording.SHA256)
	}
}

// Where storage cannot stream, a recording too big to buffer fails loudly instead of being cut short.
func TestARecordingTooBigToBufferFailsInsteadOfTruncating(t *testing.T) {
	blobs, out := &memBlobs{}, &fakeOut{}
	g := NewGateway(GatewayConfig{RecordingWait: time.Second, Poll: time.Millisecond}, longVideo{Backend: NewFake(), size: maxBuffered + 10}, blobs, out)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	raw, _ := json.Marshal(Request{StreamID: streamID, Action: "end", Reason: "host"})
	if err := g.OnRequest(context.Background(), "end", raw); !errors.Is(err, ErrTooLarge) {
		t.Fatalf("a recording past the buffer limit: %v", err)
	}
	for key := range blobs.data {
		if strings.HasSuffix(key, "recording.mp4") {
			t.Fatalf("a truncated recording was stored: %s", key)
		}
	}
}

// A show still in progress is clipped from its live recording, not from the input's id.
func TestCloudflareClipsAShowInProgressFromItsLiveRecording(t *testing.T) {
	var clippedFrom string
	mux := http.NewServeMux()
	mux.HandleFunc("/accounts/acct/stream/live_inputs/in1/videos", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, `{"success":true,"result":[{"uid":"live1","status":{"state":"live-inprogress"}}]}`)
	})
	mux.HandleFunc("/accounts/acct/stream/clip", func(w http.ResponseWriter, r *http.Request) {
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		clippedFrom, _ = body["clippedFromVideoUID"].(string)
		fmt.Fprint(w, `{"success":true,"result":{"uid":"clip1"}}`)
	})
	mux.HandleFunc("/accounts/acct/stream/clip1/downloads", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, `{"success":true,"result":{"default":{"status":"ready","url":"http://`+r.Host+`/dl/c.mp4"}}}`)
	})
	mux.HandleFunc("/dl/", func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "clip bytes") })
	srv := httptest.NewServer(mux)
	defer srv.Close()
	cf := NewCloudflare("acct", "tok", "abc")
	cf.Base, cf.Pause, cf.Wait = srv.URL, time.Millisecond, time.Second
	v, err := cf.Clip(context.Background(), "in1", 10, 40)
	if err != nil || readAll(t, v) != "clip bytes" {
		t.Fatalf("clip: %v", err)
	}
	if clippedFrom != "live1" {
		t.Fatalf("clipped from %q, want the live recording live1", clippedFrom)
	}
}

// With a signing key set, new inputs require a token to play; without one they stay open.
func TestCloudflareInputsRequireSignedPlaybackOnlyWhenSigningIsSetUp(t *testing.T) {
	var got []any
	mux := http.NewServeMux()
	mux.HandleFunc("/accounts/acct/stream/live_inputs", func(w http.ResponseWriter, r *http.Request) {
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		got = append(got, body["recording"].(map[string]any)["requireSignedURLs"])
		fmt.Fprint(w, `{"success":true,"result":{"uid":"in1","rtmps":{"url":"u","streamKey":"k"}}}`)
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()
	for _, signed := range []bool{false, true} {
		cf := NewCloudflare("acct", "tok", "abc")
		cf.Base, cf.SignedPlayback = srv.URL, signed
		if _, err := cf.Open(context.Background(), ChannelSpec{StreamID: streamID}); err != nil {
			t.Fatal(err)
		}
	}
	if len(got) != 2 || got[0] != false || got[1] != true {
		t.Fatalf("requireSignedURLs by setting: %v", got)
	}
}

// The body Cloudflare Notifications post for stream_live_notifications, with the fields around data.
const notificationBody = `{"name":"Stream Live Notifications","text":"Live input connected","data":{"notification_name":"Stream Live Notifications","input_id":"%s","event_type":"%s","updated_at":"2026-12-12T10:00:00.855717910Z"},"ts":1765533600,"account_id":"3b397fbe3032553a92ce46c52e963b80"}`

func TestNotificationsPayloadDrivesTheEncoderStateAndIgnoresOtherInputs(t *testing.T) {
	g, out, _ := newGateway(t, NewFake())
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	srv := httptest.NewServer(WebhookHandler(g, Secrets{Stream: "hmac-key", Notification: "whsec"}, nil))
	defer srv.Close()
	post := func(input, event string) int {
		req, _ := http.NewRequest(http.MethodPost, srv.URL, strings.NewReader(fmt.Sprintf(notificationBody, input, event)))
		req.Header.Set("cf-webhook-auth", "whsec")
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	for _, step := range []struct{ input, event, want string }{
		{"fake-1", "live_input.connected", "ingest_connected"},
		{"fake-1", "live_input.disconnected", "ingest_lost"},
		{"fake-1", "live_input.errored", "ingest_lost"},
	} {
		if code := post(step.input, step.event); code != 204 {
			t.Fatalf("%s: %d", step.event, code)
		}
		if got := out.states(); got[len(got)-1] != step.want {
			t.Fatalf("%s: states %v", step.event, got)
		}
	}
	before := len(out.states())
	if code := post("another-deployments-input", "live_input.connected"); code != 204 {
		t.Fatalf("an input this deployment never opened: %d", code)
	}
	if got := len(out.states()); got != before {
		t.Fatalf("an unknown input reached the lane: %d new states", got-before)
	}
}

func TestSimulatedEncoderConnectsWhenTheChannelOpensAndIsRekeyed(t *testing.T) {
	be := NewFake()
	be.AutoConnect = true
	g, out, _ := newGateway(t, be)
	ask(t, g, Request{StreamID: streamID, Action: "create"})
	if got := strings.Join(out.states(), ","); got != "channel_ready,ingest_connected" {
		t.Fatalf("states %s", got)
	}
	ask(t, g, Request{StreamID: streamID, Action: "rotate_key"})
	if got := strings.Join(out.states(), ","); got != "channel_ready,ingest_connected,channel_ready,ingest_connected" {
		t.Fatalf("after a re-key: %s", got)
	}
	if on, _ := be.Connected(context.Background(), "fake-1"); !on {
		t.Fatal("the fake channel does not report the encoder")
	}
}
