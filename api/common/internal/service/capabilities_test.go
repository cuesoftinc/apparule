package service

import (
	"context"
	"errors"
	"net/http"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
)

func offServices(report capability.Report) *Services {
	return &Services{Capabilities: &report}
}

func designerPrincipal() *Principal {
	id := "designer-1"
	return &Principal{AccountID: "account-1", DesignerID: &id}
}

// wantUnavailable checks the typed refusal: 503, a stable code and the name.
func wantUnavailable(t *testing.T, err error, name capability.Name) {
	t.Helper()
	var apiErr *Error
	if !errors.As(err, &apiErr) {
		t.Fatalf("err = %v, want a typed Error", err)
	}
	if apiErr.Status != http.StatusServiceUnavailable || apiErr.Code != "capability_unavailable" {
		t.Fatalf("err = %d %s, want 503 capability_unavailable", apiErr.Status, apiErr.Code)
	}
	if got := apiErr.Details["capability"]; got != string(name) {
		t.Fatalf("details.capability = %v, want %s", got, name)
	}
	if apiErr.Message != name.Message() {
		t.Fatalf("message = %q", apiErr.Message)
	}
}

func TestEveryPartIsOnWithoutAReport(t *testing.T) {
	s := &Services{}
	for _, n := range []capability.Name{capability.UploadsImages, capability.UploadsVideo, capability.Reels,
		capability.Live, capability.AdsMedia, capability.Realtime, capability.TryOnRender, capability.BodyViews, capability.TryOn3D, capability.PressBuyers} {
		if err := s.require(n); err != nil {
			t.Fatalf("require(%s) = %v with no report", n, err)
		}
	}
}

func TestMediaTicketsAreRefusedWithoutTheUploadGate(t *testing.T) {
	s := offServices(capability.Report{})
	for _, kind := range []string{"", "post", "story", "event_cover", "live_cover"} {
		count := 1
		_, err := s.StartMedia(context.Background(), designerPrincipal(), kind, count)
		wantUnavailable(t, err, capability.UploadsImages)
	}
	_, err := s.StartMedia(context.Background(), designerPrincipal(), "reel", 1)
	wantUnavailable(t, err, capability.Reels)
	_, err = s.StartMedia(context.Background(), designerPrincipal(), "ad_creative", 1)
	wantUnavailable(t, err, capability.AdsMedia)
}

func TestCaptureTicketsNeedTheUploadGate(t *testing.T) {
	s := offServices(capability.Report{})
	p := &Principal{AccountID: "account-1"}
	_, err := s.CreateCapture(context.Background(), p, 168, nil, "")
	wantUnavailable(t, err, capability.UploadsImages)
	_, err = s.RetakeTicket(context.Background(), p, "session-1", "side")
	wantUnavailable(t, err, capability.UploadsImages)
}

func TestAttachmentTicketNeedsTheUploadGate(t *testing.T) {
	_, err := offServices(capability.Report{}).startBatch(context.Background(), designerPrincipal(), "attachment", nil, 1)
	wantUnavailable(t, err, capability.UploadsImages)
}

func TestReelTicketNeedsTheTranscoderNotJustTheGate(t *testing.T) {
	s := offServices(capability.Report{UploadsImages: true, UploadsVideo: true, AdsMedia: true})
	_, err := s.StartMedia(context.Background(), designerPrincipal(), "reel", 1)
	wantUnavailable(t, err, capability.Reels)
}

func TestLiveHostRoutesAreRefusedWithoutAProvider(t *testing.T) {
	s := offServices(capability.Report{UploadsImages: true})
	p := designerPrincipal()
	_, err := s.CreateLive(context.Background(), p, "", LiveInput{Title: "Runway"})
	wantUnavailable(t, err, capability.Live)
	_, err = s.StartLive(context.Background(), p, "stream-1")
	wantUnavailable(t, err, capability.Live)
	_, err = s.LiveIngest(context.Background(), p, "stream-1")
	wantUnavailable(t, err, capability.Live)
}

func TestReplayAndReelPostsNeedTheTranscoder(t *testing.T) {
	s := offServices(capability.Report{UploadsImages: true, Live: true})
	p := designerPrincipal()
	_, err := s.PublishReplay(context.Background(), p, "stream-1", "")
	wantUnavailable(t, err, capability.Reels)
	_, err = s.CreateReel(context.Background(), p, PostInput{Caption: "A look"})
	wantUnavailable(t, err, capability.Reels)
}
