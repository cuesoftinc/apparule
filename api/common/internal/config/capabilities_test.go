package config

import (
	"encoding/base64"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
)

func loadWith(t *testing.T, extra map[string]string) *Config {
	t.Helper()
	env := map[string]string{
		"DATABASE_URL":              "postgres://u:p@localhost/db",
		"KAFKA_BROKERS":             "localhost:9092",
		"STORAGE_BUCKET":            "bucket",
		"STORAGE_PREFIX":            "apparule/test",
		"UPLOAD_TICKET_PRIVATE_KEY": "k1:" + base64.RawURLEncoding.EncodeToString([]byte(strings.Repeat("s", 32))),
		"MODERATION_URL":            "",
		"VIDEO_UPLOADS_ENABLED":     "",
		"TRANSCODER":                "",
		"LIVE_PROVIDER":             "",
		"REALTIME_URL":              "",
		"TRYON_URL":                 "",
		"PROMOTION_PURCHASE_STORES": "",
	}
	for k, v := range extra {
		env[k] = v
	}
	for k, v := range env {
		t.Setenv(k, v)
	}
	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	return cfg
}

func TestCapabilityReportIsOffWhenNothingOptionalIsConfigured(t *testing.T) {
	got := loadWith(t, nil).CapabilityReport()
	if got != (capability.Report{}) {
		t.Fatalf("report = %+v, want every capability off", got)
	}
}

func TestCapabilityReportFollowsTheSwitches(t *testing.T) {
	got := loadWith(t, map[string]string{
		"MODERATION_URL": "http://moderation:8084/",
		"TRANSCODER":     "ffmpeg",
		"LIVE_PROVIDER":  "mediamtx",
		"REALTIME_URL":   "wss://realtime.example/v1/socket",
		"TRYON_URL":      "http://tryon:8086/",
	}).CapabilityReport()
	// No service stores a try-on render or body views yet: no switch turns them on.
	want := capability.All()
	want.TryOnRender, want.BodyViews = false, false
	if got != want {
		t.Fatalf("report = %+v, want every switched capability on", got)
	}
}

func TestVideoUploadsSwitchTurnsOnlyVideoOff(t *testing.T) {
	got := loadWith(t, map[string]string{
		"MODERATION_URL":        "http://moderation:8084",
		"TRANSCODER":            "ffmpeg",
		"VIDEO_UPLOADS_ENABLED": "FALSE",
	}).CapabilityReport()
	if !got.UploadsImages || !got.AdsMedia || got.UploadsVideo || got.Reels {
		t.Fatalf("report = %+v, want images and ads on, video and Reels off", got)
	}
}

func TestPromotionStoresListTheStoresThatMaySellPromotion(t *testing.T) {
	if got := loadWith(t, nil).Capabilities.PromotionStores; len(got) != 0 {
		t.Fatalf("unset = %q, want none", got)
	}
	got := loadWith(t, map[string]string{"PROMOTION_PURCHASE_STORES": " app_store, ,play "}).Capabilities.PromotionStores
	if len(got) != 2 || got[0] != "app_store" || got[1] != "play" {
		t.Fatalf("stores = %q", got)
	}
}

func TestTryOnURLTurnsOnTryOn3DAndIsTrimmed(t *testing.T) {
	if loadWith(t, nil).CapabilityReport().TryOn3D {
		t.Fatal("try_on_3d is on with no TRYON_URL")
	}
	cfg := loadWith(t, map[string]string{"TRYON_URL": " http://tryon:8086/ "})
	if !cfg.CapabilityReport().TryOn3D || cfg.TryOn.URL != "http://tryon:8086" {
		t.Fatalf("try_on_3d = %v, url = %q", cfg.CapabilityReport().TryOn3D, cfg.TryOn.URL)
	}
}
