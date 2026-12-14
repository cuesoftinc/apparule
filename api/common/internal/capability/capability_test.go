package capability

import (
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

func TestHandlesReadsTheListAClientSends(t *testing.T) {
	for header, want := range map[string]bool{
		"":                               false,
		"body_choice_required":           true,
		" other , Body_Choice_Required ": true,
		"other":                          false,
		"body_choice_required_and_more":  false,
	} {
		if got := Handles(header, AnswerBodyChoiceRequired); got != want {
			t.Errorf("Handles(%q) = %v, want %v", header, got, want)
		}
	}
}
