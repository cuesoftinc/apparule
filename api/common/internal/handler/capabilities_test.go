package handler

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func capabilitiesBody(t *testing.T, h *Handlers, store ...string) (string, http.Header) {
	t.Helper()
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/capabilities", nil)
	for _, s := range store {
		req.Header.Set(capability.StoreHeader, s)
	}
	h.Capabilities(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	return strings.TrimSpace(rec.Body.String()), rec.Header()
}

func TestCapabilitiesReportsWhatTheDeploymentRuns(t *testing.T) {
	report := capability.Report{UploadsImages: true, AdsMedia: true, Realtime: true}
	got, header := capabilitiesBody(t, &Handlers{S: &service.Services{Capabilities: &report}})
	want := `{"uploads_images":true,"uploads_video":false,"reels":false,"live":false,"ads_media":true,"realtime":true,"buy_promotion":false,"try_on_render":false,"body_views":false,"try_on_3d":false,"press_buyers":false}`
	if got != want {
		t.Fatalf("body = %s", got)
	}
	if cc := header.Get("Cache-Control"); cc != "public, max-age=60" {
		t.Fatalf("Cache-Control = %q", cc)
	}
}

func TestCapabilitiesIsEveryPartOnWithoutAReport(t *testing.T) {
	want := `{"uploads_images":true,"uploads_video":true,"reels":true,"live":true,"ads_media":true,"realtime":true,"buy_promotion":true,"try_on_render":true,"body_views":true,"try_on_3d":true,"press_buyers":true}`
	if got, _ := capabilitiesBody(t, &Handlers{S: &service.Services{}}); got != want {
		t.Fatalf("with no report = %s", got)
	}
	if got, _ := capabilitiesBody(t, &Handlers{}); got != want {
		t.Fatalf("with no services = %s", got)
	}
}

func TestCapabilitiesSellPromotionOnlyWhereTheStoreAllowsIt(t *testing.T) {
	report := capability.All()
	open := &Handlers{S: &service.Services{Capabilities: &report, Config: &config.Config{}}}
	web, header := capabilitiesBody(t, open)
	if !strings.Contains(web, `"buy_promotion":true`) {
		t.Fatalf("a browser = %s", web)
	}
	if v := header.Values("Vary"); len(v) != 1 || v[0] != capability.StoreHeader {
		t.Fatalf("Vary = %q", v)
	}
	for _, store := range []string{"app_store", "play"} {
		got, _ := capabilitiesBody(t, open, store)
		want := `{"uploads_images":true,"uploads_video":true,"reels":true,"live":true,"ads_media":true,"realtime":true,"buy_promotion":false,"try_on_render":true,"body_views":true,"try_on_3d":true,"press_buyers":true}`
		if got != want {
			t.Fatalf("%s = %s", store, got)
		}
	}
	listed := &Handlers{S: &service.Services{Capabilities: &report, Config: &config.Config{
		Capabilities: config.Capabilities{PromotionStores: []string{"play"}},
	}}}
	if got, _ := capabilitiesBody(t, listed, "play"); !strings.Contains(got, `"buy_promotion":true`) {
		t.Fatalf("listed play = %s", got)
	}
	if got, _ := capabilitiesBody(t, listed, "app_store"); !strings.Contains(got, `"buy_promotion":false`) {
		t.Fatalf("unlisted app_store = %s", got)
	}
	if got, _ := capabilitiesBody(t, &Handlers{}, "app_store"); !strings.Contains(got, `"buy_promotion":false`) {
		t.Fatalf("a store build with no services = %s", got)
	}
}

func TestPayAdCampaignRefusesAStoreThatMayNotSellPromotion(t *testing.T) {
	report := capability.All()
	h := &Handlers{S: &service.Services{Capabilities: &report, Config: &config.Config{
		Capabilities: config.Capabilities{PromotionStores: []string{"play"}},
	}}}
	for _, store := range []string{"app_store", "somewhere"} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/ads/campaigns/cmp-1/pay", nil)
		req.SetPathValue("id", "cmp-1")
		req.Header.Set(capability.StoreHeader, store)
		h.PayAdCampaign(rec, req)
		if rec.Code != http.StatusServiceUnavailable {
			t.Fatalf("%s status = %d: %s", store, rec.Code, rec.Body)
		}
		if body := rec.Body.String(); !strings.Contains(body, `"capability_unavailable"`) || !strings.Contains(body, `"buy_promotion"`) {
			t.Fatalf("%s body = %s", store, body)
		}
	}
	if err := h.S.RequireBuyingFor("play"); err != nil {
		t.Fatalf("a listed store = %v", err)
	}
	if err := h.S.RequireBuyingFor(""); err != nil {
		t.Fatalf("a browser = %v", err)
	}
	if err := (&service.Services{}).RequireBuyingFor("play"); err == nil {
		t.Fatal("a store build with no list may buy")
	}
}
