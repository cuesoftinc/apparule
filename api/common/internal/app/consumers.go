package app

import "github.com/cuesoftinc/apparule/api/common/internal/kafka"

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
	return consumers, failures
}
