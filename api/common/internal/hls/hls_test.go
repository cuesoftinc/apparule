package hls

import (
	"context"
	"errors"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

const post = "11111111-2222-3333-4444-555555555555"

const master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3136341,RESOLUTION=1280x720\nhls-720.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=930976,RESOLUTION=640x360\nhls-360.m3u8\n"

const variant = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:6.000,\n#EXT-X-BYTERANGE:2352256@0\nhls-7200000000000.ts\n#EXTINF:2.000,\n#EXT-X-BYTERANGE:780012@2352256\nhls-7200000000000.ts\n#EXT-X-ENDLIST\n"

type fakeStore struct{ objects map[string]string }

func (f fakeStore) Bucket() string { return "b" }
func (f fakeStore) Prefix() string { return "apparule/prd" }
func (f fakeStore) Put(context.Context, string, []byte, string) error {
	return nil
}
func (f fakeStore) Get(_ context.Context, key string) ([]byte, error) {
	v, ok := f.objects[key]
	if !ok {
		return nil, storage.ErrMissing
	}
	return []byte(v), nil
}
func (f fakeStore) Delete(context.Context, string) error                   { return nil }
func (f fakeStore) List(context.Context, string) ([]storage.Object, error) { return nil, nil }
func (f fakeStore) Copy(context.Context, string, string) error             { return nil }
func (f fakeStore) SignedURL(_ context.Context, key string, _ time.Duration) (string, error) {
	return "https://storage.example.com/b/" + key + "?X-Goog-Signature=abc", nil
}

var now = time.Unix(1_700_000_000, 0)

func gateway(cdn storage.CDN) *Gateway {
	dir := "apparule/prd/media/video/" + post + "/"
	return &Gateway{
		Store:  fakeStore{objects: map[string]string{dir + "master.m3u8": master, dir + "hls-720.m3u8": variant}},
		APIURL: "https://api.example.com", Secret: []byte("0123456789abcdef0123456789abcdef"),
		CDN: cdn, TTL: 15 * time.Minute, Now: func() time.Time { return now },
	}
}

func cdn() storage.CDN {
	return storage.CDN{Host: "video.example.com", KeyName: "k1", Key: []byte("0123456789abcdef")}
}

// tokenOf splits a manifest URL into the post, token and file of its path.
func tokenOf(t *testing.T, raw string) (string, string, string) {
	t.Helper()
	u, err := url.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	parts := strings.Split(strings.TrimPrefix(u.Path, "/api/v1/hls/"), "/")
	if len(parts) != 3 {
		t.Fatalf("path %q", u.Path)
	}
	return parts[0], parts[1], parts[2]
}

func TestAPlayerResolvesTheVariantUnderTheSameToken(t *testing.T) {
	g := gateway(cdn())
	manifest, ok := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	if !ok {
		t.Fatal("no manifest url")
	}
	body, err := g.Playlist(context.Background(), post, mustToken(t, manifest), "master.m3u8")
	if err != nil {
		t.Fatal(err)
	}
	base, _ := url.Parse(manifest)
	var variantURL string
	for _, line := range strings.Split(string(body), "\n") {
		if strings.HasSuffix(line, "hls-720.m3u8") {
			ref, _ := url.Parse(line)
			variantURL = base.ResolveReference(ref).String()
		}
	}
	if !strings.HasPrefix(variantURL, "https://api.example.com/api/v1/hls/"+post+"/") {
		t.Fatalf("variant resolved to %q", variantURL)
	}
	p, token, file := tokenOf(t, variantURL)
	if file != "hls-720.m3u8" {
		t.Fatalf("file %q", file)
	}
	out, err := g.Playlist(context.Background(), p, token, file)
	if err != nil {
		t.Fatalf("the resolved variant URL must be authorised: %v", err)
	}
	if strings.Count(string(out), "https://video.example.com/apparule/prd/media/video/"+post+"/hls-7200000000000.ts?URLPrefix=") != 2 {
		t.Fatalf("segments are not signed CDN URLs:\n%s", out)
	}
}

func mustToken(t *testing.T, manifest string) string {
	t.Helper()
	_, token, _ := tokenOf(t, manifest)
	return token
}

func TestSegmentsCarryOneCDNPrefixSignatureForTheVideoFolder(t *testing.T) {
	g := gateway(cdn())
	manifest, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	out, err := g.Playlist(context.Background(), post, mustToken(t, manifest), "hls-720.m3u8")
	if err != nil {
		t.Fatal(err)
	}
	exp := now.Add(15 * time.Minute)
	wantQuery := g.CDN.PrefixQuery("https://video.example.com/apparule/prd/media/video/"+post+"/", exp)
	if !strings.Contains(string(out), "hls-7200000000000.ts?"+wantQuery) {
		t.Fatalf("segment lacks the folder's prefix signature:\n%s", out)
	}
	for _, keep := range []string{"#EXT-X-BYTERANGE:2352256@0", "#EXTINF:6.000,", "#EXT-X-ENDLIST"} {
		if !strings.Contains(string(out), keep) {
			t.Fatalf("playlist lost %q", keep)
		}
	}
}

func TestSegmentsUseStoreSignedURLsWithoutACDN(t *testing.T) {
	g := gateway(storage.CDN{})
	manifest, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	out, err := g.Playlist(context.Background(), post, mustToken(t, manifest), "hls-720.m3u8")
	if err != nil {
		t.Fatal(err)
	}
	want := "https://storage.example.com/b/apparule/prd/media/video/" + post + "/hls-7200000000000.ts?X-Goog-Signature=abc"
	if !strings.Contains(string(out), want) {
		t.Fatalf("segment not signed by the store:\n%s", out)
	}
}

func TestMasterKeepsVariantsRelative(t *testing.T) {
	g := gateway(cdn())
	manifest, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	out, err := g.Playlist(context.Background(), post, mustToken(t, manifest), "master.m3u8")
	if err != nil {
		t.Fatal(err)
	}
	// Only the order changes (the start rung leads); the variant URLs stay relative.
	if string(out) != StartFirst(master) || strings.Contains(string(out), "://") {
		t.Fatalf("master changed:\n%s", out)
	}
}

func TestTokenIsBoundToItsVideoAndExpires(t *testing.T) {
	g := gateway(cdn())
	manifest, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	token := mustToken(t, manifest)
	other := "99999999-2222-3333-4444-555555555555"
	if _, err := g.Playlist(context.Background(), other, token, "master.m3u8"); !errors.Is(err, ErrDenied) {
		t.Fatalf("another video: %v", err)
	}
	if _, err := g.Playlist(context.Background(), post, token+"x", "master.m3u8"); !errors.Is(err, ErrDenied) {
		t.Fatalf("tampered token: %v", err)
	}
	if _, err := g.Playlist(context.Background(), post, "garbage", "master.m3u8"); !errors.Is(err, ErrDenied) {
		t.Fatalf("garbage token: %v", err)
	}
	g.Now = func() time.Time { return now.Add(16 * time.Minute) }
	if _, err := g.Playlist(context.Background(), post, token, "master.m3u8"); !errors.Is(err, ErrDenied) {
		t.Fatalf("expired token: %v", err)
	}
}

func TestOnlyPlaylistsOfTheVideoAreServed(t *testing.T) {
	g := gateway(cdn())
	manifest, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	token := mustToken(t, manifest)
	for _, file := range []string{"hls-720.ts", "..m3u8", "a/b.m3u8", "poster.jpg", "nope.m3u8"} {
		if _, err := g.Playlist(context.Background(), post, token, file); !errors.Is(err, ErrMissing) {
			t.Fatalf("%q: %v", file, err)
		}
	}
	if _, err := g.Playlist(context.Background(), "not-a-uuid", token, "master.m3u8"); !errors.Is(err, ErrMissing) {
		t.Fatalf("bad post id: %v", err)
	}
}

func TestManifestURLOnlyForAVideoMaster(t *testing.T) {
	g := gateway(cdn())
	for _, key := range []string{"apparule/prd/tmp/x.m3u8", "apparule/prd/media/video/not-a-uuid/master.m3u8", "other/media/video/" + post + "/master.m3u8"} {
		if _, ok := g.ManifestURL(key); ok {
			t.Fatalf("%q must not map", key)
		}
	}
	g.APIURL = ""
	if _, ok := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8"); ok {
		t.Fatal("without an API URL the single signed URL stays")
	}
}

func TestMasterLeadsWithTheStartRung(t *testing.T) {
	// The production ladder of December 2026: 720 first at 3.1 Mbps.
	prod := "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3078437,RESOLUTION=720x1280\nhls-720.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=1416266,RESOLUTION=480x852\nhls-480.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=907664,RESOLUTION=360x640\nhls-360.m3u8\n"
	got := StartFirst(prod)
	want := "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1416266,RESOLUTION=480x852\nhls-480.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=3078437,RESOLUTION=720x1280\nhls-720.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=907664,RESOLUTION=360x640\nhls-360.m3u8\n"
	if got != want {
		t.Fatalf("start rung not first:\n%s", got)
	}
	// ffmpeg's master: blank lines between variants, a tag before them.
	ff := "#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-STREAM-INF:BANDWIDTH=2640000,AVERAGE-BANDWIDTH=1200000,RESOLUTION=720x1280\nv0.m3u8\n\n#EXT-X-STREAM-INF:BANDWIDTH=1540000,RESOLUTION=540x960\nv1.m3u8\n\n#EXT-X-STREAM-INF:BANDWIDTH=770000,RESOLUTION=360x640\nv2.m3u8\n\n"
	if g := StartFirst(ff); !strings.HasPrefix(g, "#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-STREAM-INF:BANDWIDTH=1540000") || strings.Count(g, "#EXT-X-STREAM-INF") != 3 {
		t.Fatalf("ffmpeg master:\n%s", g)
	}
	// Every rung over the start bandwidth: the lowest leads.
	high := "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=5000000\na.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2500000\nb.m3u8\n"
	if g := StartFirst(high); !strings.HasPrefix(g, "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2500000\nb.m3u8\n") {
		t.Fatalf("lowest should lead:\n%s", g)
	}
	// A media playlist, and an already ordered master, are left alone.
	if StartFirst(variant) != variant {
		t.Fatal("media playlist changed")
	}
	if StartFirst(want) != want {
		t.Fatal("ordered master changed")
	}
}

func TestServedMasterLeadsWithTheStartRung(t *testing.T) {
	g := gateway(cdn())
	u, _ := g.ManifestURL("apparule/prd/media/video/" + post + "/master.m3u8")
	p, tok, file := tokenOf(t, u)
	body, err := g.Playlist(context.Background(), p, tok, file)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(string(body), "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=930976") {
		t.Fatalf("served master:\n%s", body)
	}
}
