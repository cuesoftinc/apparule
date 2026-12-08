package handler

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func capabilitiesBody(t *testing.T, h *Handlers) (string, http.Header) {
	t.Helper()
	rec := httptest.NewRecorder()
	h.Capabilities(rec, httptest.NewRequest(http.MethodGet, "/api/v1/capabilities", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	return strings.TrimSpace(rec.Body.String()), rec.Header()
}

func TestCapabilitiesReportsWhatTheDeploymentRuns(t *testing.T) {
	report := capability.Report{UploadsImages: true, AdsMedia: true, Realtime: true}
	got, header := capabilitiesBody(t, &Handlers{S: &service.Services{Capabilities: &report}})
	want := `{"uploads_images":true,"uploads_video":false,"reels":false,"live":false,"ads_media":true,"realtime":true,"try_on_render":false,"body_views":false}`
	if got != want {
		t.Fatalf("body = %s", got)
	}
	if cc := header.Get("Cache-Control"); cc != "public, max-age=60" {
		t.Fatalf("Cache-Control = %q", cc)
	}
}

func TestCapabilitiesIsEveryPartOnWithoutAReport(t *testing.T) {
	want := `{"uploads_images":true,"uploads_video":true,"reels":true,"live":true,"ads_media":true,"realtime":true,"try_on_render":true,"body_views":true}`
	if got, _ := capabilitiesBody(t, &Handlers{S: &service.Services{}}); got != want {
		t.Fatalf("with no report = %s", got)
	}
	if got, _ := capabilitiesBody(t, &Handlers{}); got != want {
		t.Fatalf("with no services = %s", got)
	}
}
