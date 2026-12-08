package capability

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestFromDerivesEveryCapabilityFromSettings(t *testing.T) {
	tests := []struct {
		name string
		in   Settings
		want Report
	}{
		{"nothing deployed", Settings{VideoUploads: true}, Report{}},
		{"moderation only", Settings{ModerationURL: "http://moderation", VideoUploads: true},
			Report{UploadsImages: true, UploadsVideo: true, AdsMedia: true}},
		{"video switched off", Settings{ModerationURL: "http://moderation", Transcoder: "ffmpeg"},
			Report{UploadsImages: true, AdsMedia: true}},
		{"transcoder without moderation", Settings{Transcoder: "ffmpeg", VideoUploads: true}, Report{}},
		{"reels need moderation, video and a transcoder",
			Settings{ModerationURL: "http://moderation", VideoUploads: true, Transcoder: "gcp"},
			Report{UploadsImages: true, UploadsVideo: true, Reels: true, AdsMedia: true}},
		{"live provider alone", Settings{LiveProvider: "mediamtx"}, Report{Live: true}},
		{"live provider none", Settings{LiveProvider: "none"}, Report{}},
		{"realtime", Settings{RealtimeURL: " wss://rt.example/v1 "}, Report{Realtime: true}},
		{"blank moderation url", Settings{ModerationURL: "  ", VideoUploads: true}, Report{}},
		{"every switch on leaves the renders off",
			Settings{ModerationURL: "http://moderation", VideoUploads: true, Transcoder: "gcp", LiveProvider: "gcp", RealtimeURL: "wss://rt"},
			Report{UploadsImages: true, UploadsVideo: true, Reels: true, Live: true, AdsMedia: true, Realtime: true}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := From(tt.in); got != tt.want {
				t.Fatalf("From(%+v) = %+v, want %+v", tt.in, got, tt.want)
			}
		})
	}
}

func TestAllIsEveryNameOn(t *testing.T) {
	for _, n := range []Name{UploadsImages, UploadsVideo, Reels, Live, AdsMedia, Realtime, TryOnRender, BodyViews} {
		if !All().Has(n) {
			t.Fatalf("All() lacks %s", n)
		}
		if (Report{}).Has(n) {
			t.Fatalf("the zero report has %s", n)
		}
		if n.Message() == "" {
			t.Fatalf("%s has no message", n)
		}
	}
	if All().Has("unknown") {
		t.Fatal("an unknown name is on")
	}
}

func TestReportKeysAreStable(t *testing.T) {
	raw, err := json.Marshal(All())
	if err != nil {
		t.Fatal(err)
	}
	want := `{"uploads_images":true,"uploads_video":true,"reels":true,"live":true,"ads_media":true,"realtime":true,"try_on_render":true,"body_views":true}`
	if string(raw) != want {
		t.Fatalf("body = %s", raw)
	}
}

func TestMessagesNameNoComingSoon(t *testing.T) {
	for _, n := range []Name{UploadsImages, UploadsVideo, Reels, Live, AdsMedia, Realtime, TryOnRender, BodyViews} {
		if m := n.Message(); strings.Contains(strings.ToLower(m), "soon") || !strings.Contains(m, "available") {
			t.Fatalf("%s message %q", n, m)
		}
	}
}
