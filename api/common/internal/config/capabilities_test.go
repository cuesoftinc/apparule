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
		"DATABASE_URL":                "postgres://u:p@localhost/db",
		"KAFKA_BROKERS":               "localhost:9092",
		"STORAGE_BUCKET":              "bucket",
		"STORAGE_PREFIX":              "apparule/test",
		"UPLOAD_TICKET_PRIVATE_KEY":   "k1:" + base64.RawURLEncoding.EncodeToString([]byte(strings.Repeat("s", 32))),
		"MODERATION_URL":              "",
		"VIDEO_UPLOADS_ENABLED":       "",
		"TRANSCODER":                  "",
		"LIVE_PROVIDER":               "",
		"REALTIME_URL":                "",
		"TRYON_URL":                   "",
		"TRYON_RENDER":                "",
		"TRYON_RENDERS_PER_DAY":       "",
		"TRYON_RENDERS_PER_POST_HOUR": "",
		"PROMOTION_PURCHASE_STORES":   "",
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
	if got != (capability.Report{PressBuyers: true}) {
		t.Fatalf("report = %+v, want every optional capability off", got)
	}
}

func TestCapabilityReportFollowsTheSwitches(t *testing.T) {
	got := loadWith(t, map[string]string{
		"MODERATION_URL": "http://moderation:8084/",
		"TRANSCODER":     "ffmpeg",
		"LIVE_PROVIDER":  "mediamtx",
		"REALTIME_URL":   "wss://realtime.example/v1/socket",
		"TRYON_URL":      "http://tryon:8086/",
		"TRYON_RENDER":   "on",
	}).CapabilityReport()
	// No service stores body views yet: no switch turns them on.
	want := capability.All()
	want.BodyViews = false
	if got != want {
		t.Fatalf("report = %+v, want every switched capability on", got)
	}
}

func TestTryOnRenderFollowsTheRenderSwitchAlone(t *testing.T) {
	for value, want := range map[string]bool{"": false, "off": false, "false": false, "none": false, "on": true, "true": true} {
		got := loadWith(t, map[string]string{"TRYON_URL": "http://tryon:8086", "TRYON_RENDER": value}).CapabilityReport()
		if got.TryOnRender != want || !got.TryOn3D {
			t.Errorf("TRYON_RENDER=%q: try_on_render = %v (want %v), try_on_3d = %v", value, got.TryOnRender, want, got.TryOn3D)
		}
	}
	if got := loadWith(t, map[string]string{"TRYON_RENDER": "on"}).CapabilityReport(); !got.TryOnRender || got.TryOn3D {
		t.Errorf("render on without the worker URL: %+v", got)
	}
	cfg := loadWith(t, nil)
	if cfg.TryOn.RendersPerDay != 20 || cfg.TryOn.RendersPerPostHour != 5 {
		t.Errorf("render limits = %d a day, %d an hour a post", cfg.TryOn.RendersPerDay, cfg.TryOn.RendersPerPostHour)
	}
	cfg = loadWith(t, map[string]string{"TRYON_RENDERS_PER_DAY": "3", "TRYON_RENDERS_PER_POST_HOUR": "2"})
	if cfg.TryOn.RendersPerDay != 3 || cfg.TryOn.RendersPerPostHour != 2 {
		t.Errorf("configured render limits = %d, %d", cfg.TryOn.RendersPerDay, cfg.TryOn.RendersPerPostHour)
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
