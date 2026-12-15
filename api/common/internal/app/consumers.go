package app

import (
	"context"
	"encoding/json"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
)

// Consumers is the handler set common runs per topic, and the failure
// recorders for events whose domain keeps a failed-state, shared by the
// server's consumers and the standalone worker's.
func (a *App) Consumers() (map[string]map[string]kafka.Handler, map[string]kafka.Failure) {
	s := a.Services
	consumers := map[string]map[string]kafka.Handler{
		kafka.TopicUploads: {
			kafka.EventCaptureUploaded:   s.OnCaptureUploaded,
			kafka.EventMediaUploaded:     s.OnMediaUploaded,
			kafka.EventModerationDecided: s.OnModerationDecided,
		},
		kafka.TopicResults: {
			kafka.EventCaptureMeasured:      s.OnCaptureMeasured,
			kafka.EventPaymentsOutcome:      s.OnPaymentOutcome,
			kafka.EventMediaTranscodeResult: s.OnTranscodeResult,
			kafka.EventLiveState:            s.OnLiveState,
			kafka.EventAdsCampaignState:     s.OnAdsCampaignState,
			kafka.EventTryOnGarmentResult:   s.OnGarmentResult,
			kafka.EventTryOnRenderResult:    s.OnTryOnRenderResult,
			kafka.EventBodyMeshResult:       s.OnBodyMeshResult,
		},
	}
	// Common consumes its own post-tagging requests: the model call runs outside the publish.
	consumers[kafka.TopicRequests] = map[string]kafka.Handler{
		kafka.EventSocialPostTagRequested: s.OnPostTagRequested,
	}
	failures := map[string]kafka.Failure{
		kafka.EventCaptureUploaded: s.OnCaptureUploadedFailed,
		kafka.EventCaptureMeasured: s.OnCaptureMeasuredFailed,
		kafka.EventPaymentsOutcome: s.OnPaymentOutcomeFailed,

		kafka.EventMediaTranscodeResult: s.OnTranscodeResultFailed,
		kafka.EventTryOnGarmentResult:   s.OnGarmentResultFailed,
		kafka.EventTryOnRenderResult:    s.OnTryOnRenderResultFailed,
		kafka.EventBodyMeshResult:       s.OnBodyMeshResultFailed,

		kafka.EventSocialPostTagRequested: s.OnPostTagRequestedFailed,
	}
	// A consumer applies a moderation decision, a transcode, a live state, a garment: whatever it changes, the
	// read cache drops after it, so a post a decision hides is gone from the next read.
	for _, handlers := range consumers {
		for event, handle := range handlers {
			handlers[event] = dropCacheAfterConsumer(s.ReadCache, handle)
		}
	}
	return consumers, failures
}

// dropCacheAfterConsumer drops the read cache after a handler applied a message.
func dropCacheAfterConsumer(cache *readcache.Cache, handle kafka.Handler) kafka.Handler {
	return func(ctx context.Context, data json.RawMessage) error {
		err := handle(ctx, data)
		if err == nil {
			cache.BumpContent(ctx)
		}
		return err
	}
}

// dropCacheAfterJob drops the read cache after a job ran, whether or not it finished: a part of its work may have landed.
func dropCacheAfterJob(cache *readcache.Cache, run func(context.Context) error) func(context.Context) error {
	return func(ctx context.Context) error {
		err := run(ctx)
		cache.BumpContent(ctx)
		return err
	}
}
