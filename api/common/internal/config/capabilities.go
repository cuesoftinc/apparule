package config

import "github.com/cuesoftinc/apparule/api/common/internal/capability"

// CapabilityReport says which optional parts this deployment runs, read from
// the settings at start (MODERATION_URL, VIDEO_UPLOADS_ENABLED, TRANSCODER,
// LIVE_PROVIDER, REALTIME_URL, TRYON_URL, TRYON_RENDER).
func (c *Config) CapabilityReport() capability.Report {
	return capability.From(capability.Settings{
		ModerationURL: c.Ads.ModerationURL,
		VideoUploads:  c.Capabilities.VideoUploads,
		Transcoder:    c.Capabilities.Transcoder,
		LiveProvider:  c.Capabilities.LiveProvider,
		RealtimeURL:   c.RealtimeURL,
		TryOnURL:      c.TryOn.URL,
		TryOnRender:   c.TryOn.Render,
	})
}
