package service

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/hls"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

type prefixStore struct{ storage.Store }

func (prefixStore) Prefix() string { return "apparule/prd" }
func (prefixStore) SignedURL(_ context.Context, key string, _ time.Duration) (string, error) {
	return "https://storage.example.com/" + key + "?X-Goog-Signature=abc", nil
}

func TestSignReelsPointsPlaybackAtTheAPIPlaylist(t *testing.T) {
	store := prefixStore{}
	s := &Services{Store: store, HLS: &hls.Gateway{Store: store, APIURL: "https://api.example.com",
		Secret: []byte("0123456789abcdef0123456789abcdef"), TTL: manifestTTL}}
	key := "apparule/prd/media/video/11111111-2222-3333-4444-555555555555/master.m3u8"
	reels := []model.Reel{{ManifestKey: key}}
	s.signReels(context.Background(), reels)
	got := reels[0].Playback.ManifestURL
	if !strings.HasPrefix(got, "https://api.example.com/api/v1/hls/11111111-2222-3333-4444-555555555555/") || !strings.HasSuffix(got, "/master.m3u8") {
		t.Fatalf("manifest url %q", got)
	}
}

func TestSignReelsKeepsTheSingleSignedURLWithoutAPlaylistGateway(t *testing.T) {
	s := &Services{Store: prefixStore{}}
	key := "apparule/prd/media/video/11111111-2222-3333-4444-555555555555/master.m3u8"
	reels := []model.Reel{{ManifestKey: key}}
	s.signReels(context.Background(), reels)
	if got := reels[0].Playback.ManifestURL; got != "https://storage.example.com/"+key+"?X-Goog-Signature=abc" {
		t.Fatalf("manifest url %q", got)
	}
}
