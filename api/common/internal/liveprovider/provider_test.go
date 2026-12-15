package liveprovider

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

const streamID = "6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b"

type memBlobs struct {
	mu   sync.Mutex
	data map[string][]byte
}

func (m *memBlobs) Prefix() string { return "apparule/test" }
func (m *memBlobs) Bucket() string { return "bucket-test" }
func (m *memBlobs) Put(_ context.Context, key string, data []byte, _ string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.data == nil {
		m.data = map[string][]byte{}
	}
	m.data[key] = data
	return nil
}
func (m *memBlobs) Get(_ context.Context, key string) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if v, ok := m.data[key]; ok {
		return v, nil
	}
	return nil, storage.ErrMissing
}

type fakeMedia struct {
	mu     sync.Mutex
	ready  map[string]bool
	kicked []string
}

func (f *fakeMedia) Ready(context.Context) (map[string]bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	out := map[string]bool{}
	for k, v := range f.ready {
		out[k] = v
	}
	return out, nil
}
func (f *fakeMedia) Kick(_ context.Context, path string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.kicked = append(f.kicked, path)
	return nil
}
func (f *fakeMedia) set(path string, on bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.ready == nil {
		f.ready = map[string]bool{}
	}
	f.ready[path] = on
}

type sent struct {
	requestID string
	msg       StateMessage
}

type fakeOut struct {
	mu   sync.Mutex
	sent []sent
	// onEmit sees each message as it is sent.
	onEmit func(StateMessage)
}

func (f *fakeOut) Emit(_ context.Context, requestID string, msg StateMessage) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, sent{requestID, msg})
	if f.onEmit != nil {
		f.onEmit(msg)
	}
	return nil
}
func (f *fakeOut) states() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []string
	for _, s := range f.sent {
		out = append(out, s.msg.State)
	}
	return out
}

func newProvider(blobs *memBlobs) (*Provider, *fakeMedia, *fakeOut) {
	media, out := &fakeMedia{}, &fakeOut{}
	n := 0
	p := New(Config{
		PublicHost: "192.168.0.9", RTMPPort: 1935, HLSPort: 8888,
		Now:       func() time.Time { return time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC) },
		NewSecret: func() string { n++; return strings.Repeat(string(rune('a'+n-1)), 32) },
	}, blobs, media, out)
	return p, media, out
}

func request(t *testing.T, p *Provider, id, action, reason string) {
	t.Helper()
	raw, _ := json.Marshal(Request{StreamID: id, Action: action, Reason: reason})
	if err := p.OnRequest(context.Background(), "req:"+action, raw); err != nil {
		t.Fatalf("%s: %v", action, err)
	}
}

func TestCreateOpensAChannelWithAnIngestAddressAndKey(t *testing.T) {
	p, _, out := newProvider(&memBlobs{})
	request(t, p, streamID, "create", "")
	if len(out.sent) != 1 {
		t.Fatalf("want 1 message, got %d", len(out.sent))
	}
	m := out.sent[0]
	if m.requestID != "req:create" || m.msg.State != "channel_ready" || m.msg.Provider != "mediamtx" {
		t.Fatalf("unexpected message %+v", m)
	}
	if m.msg.Ingest.URL != "rtmp://192.168.0.9:1935/live" {
		t.Fatalf("ingest url %q", m.msg.Ingest.URL)
	}
	if m.msg.Ingest.StreamKey != streamID+"?key="+strings.Repeat("a", 32) || len(m.msg.Ingest.StreamKey) < 16 {
		t.Fatalf("stream key %q", m.msg.Ingest.StreamKey)
	}
	if m.msg.PlaybackManifest != "http://192.168.0.9:8888/live/"+streamID+"/index.m3u8" {
		t.Fatalf("manifest %q", m.msg.PlaybackManifest)
	}
}

func TestPublishNeedsTheKeyAndPlaybackNeedsAnOpenChannel(t *testing.T) {
	p, _, _ := newProvider(&memBlobs{})
	ctx := context.Background()
	path := PathOf(streamID)
	if p.Allow(ctx, "publish", path, "key="+strings.Repeat("a", 32)) {
		t.Fatal("a channel nobody opened accepted a publisher")
	}
	request(t, p, streamID, "create", "")
	cases := []struct {
		action, path, query string
		want                bool
	}{
		{"publish", path, "key=" + strings.Repeat("a", 32), true},
		{"publish", path, "key=" + strings.Repeat("b", 32), false},
		{"publish", path, "", false},
		{"publish", "live/not-a-stream", "key=x", false},
		{"read", path, "", true},
		{"read", "live/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "", false},
		{"api", "", "", true},
	}
	for _, c := range cases {
		if got := p.Allow(ctx, c.action, c.path, c.query); got != c.want {
			t.Errorf("%s %s ?%s: got %v want %v", c.action, c.path, c.query, got, c.want)
		}
	}
}

func TestRotateKeyMakesTheOldKeyStopWorking(t *testing.T) {
	p, media, out := newProvider(&memBlobs{})
	request(t, p, streamID, "create", "")
	request(t, p, streamID, "rotate_key", "")
	ctx := context.Background()
	if p.Allow(ctx, "publish", PathOf(streamID), "key="+strings.Repeat("a", 32)) {
		t.Fatal("the old key still publishes")
	}
	if !p.Allow(ctx, "publish", PathOf(streamID), "key="+strings.Repeat("b", 32)) {
		t.Fatal("the new key does not publish")
	}
	if len(media.kicked) != 2 || len(out.sent) != 2 || out.sent[1].requestID != "req:rotate_key" {
		t.Fatalf("kicked %v sent %v", media.kicked, out.sent)
	}
}

func TestPollReportsAnEncoderComingAndGoing(t *testing.T) {
	p, media, out := newProvider(&memBlobs{})
	ctx := context.Background()
	request(t, p, streamID, "create", "")
	if err := p.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	media.set(PathOf(streamID), true)
	for range 2 { // a second poll changes nothing
		if err := p.Poll(ctx); err != nil {
			t.Fatal(err)
		}
	}
	media.set(PathOf(streamID), false)
	if err := p.Poll(ctx); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(out.states(), ","); got != "channel_ready,ingest_connected,ingest_lost" {
		t.Fatalf("states %s", got)
	}
	for _, s := range out.sent[1:] {
		if s.requestID == "" {
			t.Fatal("a spontaneous state has no request id")
		}
	}
}

func TestEndKicksTheEncoderAndClosesTheChannel(t *testing.T) {
	p, media, out := newProvider(&memBlobs{})
	ctx := context.Background()
	request(t, p, streamID, "create", "")
	request(t, p, streamID, "end", "host")
	request(t, p, streamID, "end", "host") // a redelivery changes nothing
	if got := strings.Join(out.states(), ","); got != "channel_ready,ended" {
		t.Fatalf("states %s", got)
	}
	if out.sent[1].msg.Reason != "host" {
		t.Fatalf("reason %q", out.sent[1].msg.Reason)
	}
	if got := media.kicked[len(media.kicked)-1]; got != PathOf(streamID) {
		t.Fatalf("kicked %q", got)
	}
	if p.Allow(ctx, "publish", PathOf(streamID), "key="+strings.Repeat("a", 32)) || p.Allow(ctx, "read", PathOf(streamID), "") {
		t.Fatal("an ended channel still works")
	}
	request(t, p, streamID, "create", "") // a late create does not reopen it
	if len(out.sent) != 2 {
		t.Fatalf("an ended channel was reopened: %v", out.states())
	}
}

func TestEndReasonsOutsideTheSchemaBecomeIdle(t *testing.T) {
	p, _, out := newProvider(&memBlobs{})
	request(t, p, streamID, "create", "")
	request(t, p, streamID, "end", "reaper")
	if out.sent[1].msg.Reason != "idle" {
		t.Fatalf("reason %q", out.sent[1].msg.Reason)
	}
}

func TestAChannelSurvivesARestart(t *testing.T) {
	blobs := &memBlobs{}
	p, _, _ := newProvider(blobs)
	request(t, p, streamID, "create", "")
	again, media, out := newProvider(blobs)
	if !again.Allow(context.Background(), "publish", PathOf(streamID), "key="+strings.Repeat("a", 32)) {
		t.Fatal("the key was forgotten")
	}
	media.set(PathOf(streamID), true)
	if err := again.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(out.states(), ","); got != "ingest_connected" {
		t.Fatalf("states %s", got)
	}
}

func TestAuthHandlerAnswersMediaMTX(t *testing.T) {
	p, _, _ := newProvider(&memBlobs{})
	request(t, p, streamID, "create", "")
	h := AuthHandler(p)
	post := func(body string) int {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/auth", bytes.NewBufferString(body)))
		return rec.Code
	}
	ok, _ := json.Marshal(map[string]string{"action": "publish", "path": PathOf(streamID), "query": "key=" + strings.Repeat("a", 32)})
	bad, _ := json.Marshal(map[string]string{"action": "publish", "path": PathOf(streamID), "query": "key=nope"})
	if post(string(ok)) != http.StatusOK || post(string(bad)) != http.StatusUnauthorized || post("{") != http.StatusBadRequest {
		t.Fatal("the auth callback answered wrongly")
	}
}

func TestMediaMTXClientReadsReadyPathsAcrossPages(t *testing.T) {
	var kicked []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/v3/paths/list" && r.URL.Query().Get("page") == "0":
			_, _ = w.Write([]byte(`{"pageCount":2,"items":[{"name":"live/a","ready":true},{"name":"live/b","ready":false}]}`))
		case r.URL.Path == "/v3/paths/list":
			_, _ = w.Write([]byte(`{"pageCount":2,"items":[{"name":"live/c","ready":true}]}`))
		case r.URL.Path == "/v3/rtmpconns/list":
			_, _ = w.Write([]byte(`{"items":[{"id":"x1","path":"live/a"},{"id":"x2","path":"live/z"}]}`))
		case r.URL.Path == "/v3/webrtcsessions/list":
			_, _ = w.Write([]byte(`{"items":[]}`))
		case strings.HasPrefix(r.URL.Path, "/v3/rtmpconns/kick/"):
			kicked = append(kicked, strings.TrimPrefix(r.URL.Path, "/v3/rtmpconns/kick/"))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()
	m := NewMediaMTX(srv.URL)
	ready, err := m.Ready(context.Background())
	if err != nil || len(ready) != 2 || !ready["live/a"] || !ready["live/c"] {
		t.Fatalf("ready %v %v", ready, err)
	}
	if err := m.Kick(context.Background(), "live/a"); err != nil || len(kicked) != 1 || kicked[0] != "x1" {
		t.Fatalf("kicked %v %v", kicked, err)
	}
}

func TestEveryMessageMatchesTheContract(t *testing.T) {
	contract, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	p, media, out := newProvider(&memBlobs{})
	request(t, p, streamID, "create", "")
	media.set(PathOf(streamID), true)
	if err := p.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	media.set(PathOf(streamID), false)
	if err := p.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	request(t, p, streamID, "end", "cap")
	if len(out.sent) != 4 {
		t.Fatalf("states %v", out.states())
	}
	for _, s := range out.sent {
		raw, _ := json.Marshal(s.msg)
		if err := contract.Validate(kafka.EventLiveState, raw); err != nil {
			t.Errorf("%s: %v", s.msg.State, err)
		}
	}
}

func TestAnEndedStreamsRecordingGoesToStorageAndIsAnnounced(t *testing.T) {
	contract, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	blobs := &memBlobs{}
	media, out := &fakeMedia{}, &fakeOut{}
	p := New(Config{
		PublicHost: "h", RTMPPort: 1935, HLSPort: 8888, RecordingsDir: dir, RecordingWait: 3 * time.Second,
		Now:       func() time.Time { return time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC) },
		NewSecret: func() string { return strings.Repeat("a", 32) },
	}, blobs, media, out)
	request(t, p, streamID, "create", "")
	media.set(PathOf(streamID), true)
	if err := p.Poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	folder := filepath.Join(dir, "live", streamID)
	if err := os.MkdirAll(folder, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(folder, "2026-12-06_12-00-00-000000.mp4"), []byte("fmp4 bytes"), 0o600); err != nil {
		t.Fatal(err)
	}
	request(t, p, streamID, "end", "host")
	states := out.states()
	if len(states) != 4 || states[2] != "ended" || states[3] != "recording_ready" {
		t.Fatalf("states %v", states)
	}
	last := out.sent[len(out.sent)-1].msg
	wantKey := "apparule/test/live/" + streamID + "/recording.mp4"
	if last.Recording == nil || last.Recording.Key != wantKey || last.Recording.Bucket != "bucket-test" || last.Recording.Size != 10 {
		t.Fatalf("recording %+v", last.Recording)
	}
	if string(blobs.data[wantKey]) != "fmp4 bytes" {
		t.Fatalf("stored %q", blobs.data[wantKey])
	}
	raw, _ := json.Marshal(last)
	if err := contract.Validate(kafka.EventLiveState, raw); err != nil {
		t.Fatalf("contract: %v", err)
	}
}

func TestAStreamThatNeverSentMediaHasNoRecording(t *testing.T) {
	p := New(Config{PublicHost: "h", RTMPPort: 1935, HLSPort: 8888, RecordingsDir: t.TempDir(), RecordingWait: time.Second}, &memBlobs{}, &fakeMedia{}, &fakeOut{})
	request(t, p, streamID, "create", "")
	request(t, p, streamID, "end", "host")
	for _, s := range p.out.(*fakeOut).states() {
		if s == "recording_ready" {
			t.Fatal("a recording was announced for a stream with no media")
		}
	}
}

// scriptedMedia answers Ready from a script of results and cancels the run
// once the script is spent.
type scriptedMedia struct {
	fakeMedia
	script []error
	n      int
	cancel context.CancelFunc
}

func (m *scriptedMedia) Ready(ctx context.Context) (map[string]bool, error) {
	if m.n >= len(m.script) {
		m.cancel()
		return nil, nil
	}
	err := m.script[m.n]
	m.n++
	return nil, err
}

func runScript(script []error) int {
	p, _, _ := newProvider(&memBlobs{})
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	p.media = &scriptedMedia{script: script, cancel: cancel}
	reports := 0
	p.Run(ctx, time.Millisecond, func(error) { reports++ })
	return reports
}

func failures(n int) []error {
	out := make([]error, n)
	for i := range out {
		out[i] = errors.New("media down")
	}
	return out
}

func TestAFailingPollIsReportedOnceThenRarely(t *testing.T) {
	if got := runScript(failures(2*pollWarnEvery + 5)); got != 3 {
		t.Fatalf("reported %d times over %d failed polls, want 3", got, 2*pollWarnEvery+5)
	}
}

func TestARecoveredPollStartsANewStreak(t *testing.T) {
	script := append(failures(3), nil)
	script = append(script, failures(3)...)
	if got := runScript(script); got != 2 {
		t.Fatalf("reported %d times, want one per streak (2)", got)
	}
}
