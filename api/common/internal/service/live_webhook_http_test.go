package service_test

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

func postWebhook(t *testing.T, base, sig, body string) (int, string) {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, base+"/webhooks/live", strings.NewReader(body))
	if sig != "" {
		req.Header.Set("Webhook-Signature", sig)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	out, _ := io.ReadAll(res.Body)
	return res.StatusCode, string(out)
}

func TestTheLiveWebhookIsPassedToTheProviderAndItsAnswerReturned(t *testing.T) {
	e := socialSetup(t)
	var gotBody, gotSig string
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		gotBody, gotSig = string(b), r.Header.Get("Webhook-Signature")
		if r.URL.Path != "/webhook" || gotSig != "time=1,sig1=good" {
			http.Error(w, "bad signature", http.StatusUnauthorized)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	defer provider.Close()
	waker := wake.New()
	e.s.LiveWebhook = func(ctx context.Context, body []byte, auth http.Header) (*wake.Answer, error) {
		return waker.Forward(ctx, provider.URL, "/webhook", body, auth, 5*time.Second)
	}

	if code, _ := postWebhook(t, e.srv.URL, "time=1,sig1=good", `{"data":{"event_type":"live_input.connected"}}`); code != 204 {
		t.Fatalf("a good signature: %d", code)
	}
	if gotBody != `{"data":{"event_type":"live_input.connected"}}` || gotSig != "time=1,sig1=good" {
		t.Fatalf("the provider saw %q with %q", gotBody, gotSig)
	}
	if code, body := postWebhook(t, e.srv.URL, "time=1,sig1=forged", `{}`); code != 401 || !strings.Contains(body, "bad signature") {
		t.Fatalf("a bad signature comes back as the provider answered it: %d %q", code, body)
	}
	calls := 0
	provider.Config.Handler = http.HandlerFunc(func(http.ResponseWriter, *http.Request) { calls++ })
	if code, _ := postWebhook(t, e.srv.URL, "", `{}`); code != 401 || calls != 0 {
		t.Fatalf("no signature is refused before anything is sent: %d, %d calls", code, calls)
	}
}

func TestTheLiveWebhookWithoutAProviderOrWithADeadOne(t *testing.T) {
	e := socialSetup(t)
	if code, _ := postWebhook(t, e.srv.URL, "time=1,sig1=x", `{}`); code != 503 {
		t.Fatalf("no provider configured: %d", code)
	}
	dead := httptest.NewServer(http.NotFoundHandler())
	url := dead.URL
	dead.Close()
	waker := wake.New()
	e.s.LiveWebhook = func(ctx context.Context, body []byte, auth http.Header) (*wake.Answer, error) {
		return waker.Forward(ctx, url, "/webhook", body, auth, time.Second)
	}
	if code, _ := postWebhook(t, e.srv.URL, "time=1,sig1=x", `{}`); code != 502 {
		t.Fatalf("an unreachable provider: %d", code)
	}
}

// Cloudflare Notifications (live_input.connected and the rest) carry the shared secret in
// Cf-Webhook-Auth and no Webhook-Signature: the route passes it on instead of refusing it.
func TestTheLiveWebhookPassesCloudflareNotificationsAuthOn(t *testing.T) {
	e := socialSetup(t)
	var got http.Header
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got = r.Header.Clone()
		w.WriteHeader(http.StatusNoContent)
	}))
	defer provider.Close()
	waker := wake.New()
	e.s.LiveWebhook = func(ctx context.Context, body []byte, auth http.Header) (*wake.Answer, error) {
		return waker.Forward(ctx, provider.URL, "/webhook", body, auth, 5*time.Second)
	}
	req, _ := http.NewRequest(http.MethodPost, e.srv.URL+"/webhooks/live", strings.NewReader(`{"data":{"event_type":"live_input.connected","input_id":"abc"}}`))
	req.Header.Set("cf-webhook-auth", "shared-secret")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode != 204 || got.Get("Cf-Webhook-Auth") != "shared-secret" {
		t.Fatalf("a Notifications delivery: %d, provider saw %q", res.StatusCode, got.Get("Cf-Webhook-Auth"))
	}
}
