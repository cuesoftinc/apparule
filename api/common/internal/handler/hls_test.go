package handler

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/hls"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

type playlistStore struct {
	storage.Store
	body string
}

func (playlistStore) Prefix() string { return "apparule/prd" }
func (p playlistStore) Get(context.Context, string) ([]byte, error) {
	return []byte(p.body), nil
}

const hlsPost = "11111111-2222-3333-4444-555555555555"

func hlsServer(g *hls.Gateway) *httptest.Server {
	mux := http.NewServeMux()
	h := &Handlers{S: &service.Services{HLS: g}}
	mux.HandleFunc("GET /api/v1/hls/{post}/{token}/{file}", h.HLSPlaylist)
	return httptest.NewServer(mux)
}

func TestHLSPlaylistServesAMasterUnderItsToken(t *testing.T) {
	g := &hls.Gateway{Store: playlistStore{body: "#EXTM3U\nhls-720.m3u8\n"}, APIURL: "https://api.example.com",
		Secret: []byte("0123456789abcdef0123456789abcdef"), TTL: time.Minute}
	srv := hlsServer(g)
	defer srv.Close()
	manifest, ok := g.ManifestURL("apparule/prd/media/video/" + hlsPost + "/master.m3u8")
	if !ok {
		t.Fatal("no manifest url")
	}
	path := strings.TrimPrefix(manifest, "https://api.example.com")
	res, err := http.Get(srv.URL + path)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK || res.Header.Get("Content-Type") != "application/vnd.apple.mpegurl" {
		t.Fatalf("status %d type %q", res.StatusCode, res.Header.Get("Content-Type"))
	}
	bad, err := http.Get(srv.URL + strings.Replace(path, "/"+hlsPost+"/", "/99999999-2222-3333-4444-555555555555/", 1))
	if err != nil {
		t.Fatal(err)
	}
	defer bad.Body.Close()
	if bad.StatusCode != http.StatusForbidden {
		t.Fatalf("another video's playlist answered %d", bad.StatusCode)
	}
}

func TestHLSPlaylistIsAbsentWhenTheAPIDoesNotServePlaylists(t *testing.T) {
	srv := hlsServer(nil)
	defer srv.Close()
	res, err := http.Get(srv.URL + "/api/v1/hls/" + hlsPost + "/1.x/master.m3u8")
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusNotFound {
		t.Fatalf("status %d", res.StatusCode)
	}
}
