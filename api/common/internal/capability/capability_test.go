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
			Report{UploadsImages: true, UploadsVideo: true, AdsMedia: true, BuyPromotion: true}},
		{"video switched off", Settings{ModerationURL: "http://moderation", Transcoder: "ffmpeg"},
			Report{UploadsImages: true, AdsMedia: true, BuyPromotion: true}},
		{"transcoder without moderation", Settings{Transcoder: "ffmpeg", VideoUploads: true}, Report{}},
		{"reels need moderation, video and a transcoder",
			Settings{ModerationURL: "http://moderation", VideoUploads: true, Transcoder: "gcp"},
			Report{UploadsImages: true, UploadsVideo: true, Reels: true, AdsMedia: true, BuyPromotion: true}},
		{"live provider alone", Settings{LiveProvider: "mediamtx"}, Report{Live: true}},
		{"live provider none", Settings{LiveProvider: "none"}, Report{}},
		{"realtime", Settings{RealtimeURL: " wss://rt.example/v1 "}, Report{Realtime: true}},
		{"blank moderation url", Settings{ModerationURL: "  ", VideoUploads: true}, Report{}},
		{"every switch on leaves body views off",
			Settings{ModerationURL: "http://moderation", VideoUploads: true, Transcoder: "gcp", LiveProvider: "gcp", RealtimeURL: "wss://rt", TryOnURL: "http://tryon", TryOnRender: "on"},
			Report{UploadsImages: true, UploadsVideo: true, Reels: true, Live: true, AdsMedia: true, Realtime: true, BuyPromotion: true, TryOn3D: true, TryOnRender: true}},
		{"try-on render on", Settings{TryOnRender: "on"}, Report{TryOnRender: true}},
		{"try-on render off", Settings{TryOnRender: "off", TryOnURL: "http://tryon"}, Report{TryOn3D: true}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			want := tt.want
			want.PressBuyers = true // the press and buyer routes are in every deployment
			if got := From(tt.in); got != want {
				t.Fatalf("From(%+v) = %+v, want %+v", tt.in, got, want)
			}
		})
	}
}

func TestAllIsEveryNameOn(t *testing.T) {
	for _, n := range []Name{UploadsImages, UploadsVideo, Reels, Live, AdsMedia, Realtime, BuyPromotion, TryOnRender, BodyViews, TryOn3D, PressBuyers} {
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
	want := `{"uploads_images":true,"uploads_video":true,"reels":true,"live":true,"ads_media":true,"realtime":true,"buy_promotion":true,"try_on_render":true,"body_views":true,"try_on_3d":true,"press_buyers":true}`
	if string(raw) != want {
		t.Fatalf("body = %s", raw)
	}
}

func TestMessagesNameNoComingSoon(t *testing.T) {
	for _, n := range []Name{UploadsImages, UploadsVideo, Reels, Live, AdsMedia, Realtime, BuyPromotion, TryOnRender, BodyViews, TryOn3D, PressBuyers} {
		if m := n.Message(); strings.Contains(strings.ToLower(m), "soon") || !strings.Contains(m, "available") {
			t.Fatalf("%s message %q", n, m)
		}
	}
}

func TestForStoreTurnsOnlyBuyingPromotionOff(t *testing.T) {
	tests := []struct {
		name   string
		store  string
		sellIn []string
		want   bool
	}{
		{"a browser sends no store", "", nil, true},
		{"the App Store with nothing listed", "app_store", nil, false},
		{"Google Play with nothing listed", "play", nil, false},
		{"an unknown store", "somewhere", []string{"app_store", "play"}, false},
		{"a listed store", "play", []string{"app_store", " PLAY "}, true},
		{"another store listed", "app_store", []string{"play"}, false},
		{"case and spaces", " App_Store ", []string{"app_store"}, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := All().ForStore(tt.store, tt.sellIn)
			if got.BuyPromotion != tt.want {
				t.Fatalf("BuyPromotion = %v, want %v", got.BuyPromotion, tt.want)
			}
			got.BuyPromotion = true
			if got != All() {
				t.Fatalf("ForStore changed another part: %+v", got)
			}
		})
	}
	if (Report{}).ForStore("", []string{"play"}).BuyPromotion {
		t.Fatal("a store list turned buying on where ads are not checked")
	}
}
