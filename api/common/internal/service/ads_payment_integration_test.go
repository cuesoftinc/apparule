package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// paystackStub answers GET /transaction/verify/{reference} for ad references.
type paystackStub struct {
	mu     sync.Mutex
	status map[string]string
	calls  []string
}

func (a *adsEnv) stubPaystack(t *testing.T) *paystackStub {
	t.Helper()
	stub := &paystackStub{status: map[string]string{}}
	a.provider.verify = verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		const prefix = "/transaction/verify/"
		ref, err := url.PathUnescape(strings.TrimPrefix(r.URL.EscapedPath(), prefix))
		if err != nil || r.Header.Get("Authorization") != "Bearer "+paystackSecret {
			return &http.Response{StatusCode: 401, Body: io.NopCloser(strings.NewReader("no")), Header: http.Header{}}, nil
		}
		stub.mu.Lock()
		stub.calls = append(stub.calls, ref)
		status := stub.status[ref]
		stub.mu.Unlock()
		if status == "" {
			status = "success"
		}
		shown := ref
		if status == "other_reference" {
			status, shown = "success", "adc_someone_else"
		}
		body := fmt.Sprintf(`{"status":true,"data":{"id":4099260516,"status":%q,"reference":%q,"amount":5000000,"currency":"NGN","domain":"test"}}`, status, shown)
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body)), Header: http.Header{}, Request: r}, nil
	})
	return stub
}

func TestAdsPaymentsReachCommerceByWebhookReturnAndSweep(t *testing.T) {
	a := adsSetup(t)
	stub := a.stubPaystack(t)
	d := a.designer(t)
	rival := a.designer(t)
	post := a.post(t, d, "Gele and gown")
	id := a.approved(t, d, campaignBody(post, nil))
	ref, _, _ := a.pay(t, d, id)
	ctx := context.Background()

	// A signed webhook for the adc_ reference reaches commerce, once, with what Paystack answers for it (verify).
	body := []byte(fmt.Sprintf(`{"event":"charge.success","data":{"id":4099260516,"reference":%q,"amount":5000000,"currency":"NGN","status":"success"}}`, ref))
	mac := hmac.New(sha512.New, []byte(paystackSecret))
	mac.Write(body)
	sig := hex.EncodeToString(mac.Sum(nil))
	if err := a.s.ReceiveWebhook(ctx, body, "bad"); err == nil {
		t.Fatalf("a bad signature was accepted")
	}
	for range 2 {
		if err := a.s.ReceiveWebhook(ctx, body, sig); err != nil {
			t.Fatal(err)
		}
	}
	events := a.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 {
		t.Fatalf("%d provider events, want 1", len(events))
	}
	ad, _ := events[0]["ad_charge"].(map[string]any)
	pay, _ := ad["payment"].(map[string]any)
	if ad["campaign_id"] != id || ad["campaign_status"] != "approved" || ad["reference"] != ref || pay["amount"].(float64) != 5000000 || pay["currency"] != "NGN" || events[0]["order"] != nil {
		t.Fatalf("provider event: %v", events[0])
	}

	// The return reference: verified from the server, handed to commerce, throttled, and only for the owner's own pending charge.
	verify := func(who *service.Principal, campaign, reference string) adReply {
		return a.call(t, who, "POST", "/ads/campaigns/"+campaign+"/verify-payment", map[string]any{"reference": reference})
	}
	if r := verify(rival, id, ref); r.Status != 404 {
		t.Fatalf("a rival verified: %d %s", r.Status, r.Raw)
	}
	if r := verify(d, id, "apr_an_order_reference"); r.Status != 422 {
		t.Fatalf("a non-ad reference: %d %s", r.Status, r.Raw)
	}
	other := a.approved(t, d, campaignBody(post, map[string]any{"name": "Second"}))
	otherRef, _, _ := a.pay(t, d, other)
	if r := verify(d, id, otherRef); r.Status != 409 || r.errCode() != "payment_not_pending" {
		t.Fatalf("another campaign's reference: %d %s", r.Status, r.Raw)
	}
	stub.status[ref] = "abandoned"
	if r := a.must(t, verify(d, id, ref), 200); r.str("status") != "pending" {
		t.Fatalf("an abandoned checkout: %s", r.Raw)
	}
	if r := verify(d, id, ref); r.Status != 429 {
		t.Fatalf("verifying twice inside a minute: %d %s", r.Status, r.Raw)
	}
	a.sql(t, `UPDATE ad_charge SET last_verification_at = now() - interval '2 minutes'`)
	stub.status[ref] = "other_reference"
	if r := verify(d, id, ref); r.Status != 409 || r.errCode() != "payment_reference_mismatch" {
		t.Fatalf("a mismatched answer: %d %s", r.Status, r.Raw)
	}
	a.sql(t, `UPDATE ad_charge SET last_verification_at = now() - interval '2 minutes'`)
	stub.status[ref] = "success"
	if r := a.must(t, verify(d, id, ref), 200); r.str("status") != "verification_started" {
		t.Fatalf("a successful checkout: %s", r.Raw)
	}
	// The webhook already settled from Paystack's answer for this transaction, so the return converges on it.
	if verified := a.outbox(t, kafka.EventPaymentsProviderEvent); len(verified) != 0 {
		t.Fatalf("the return handed the same transaction off again: %v", verified)
	}

	// The sweep verifies checkouts nobody returned from, within its bound, and never a settled one.
	a.sql(t, `UPDATE ad_charge SET created_at = now() - interval '5 minutes', last_verification_at = NULL`)
	stub.calls = nil
	counts, err := a.s.AdsSchedule(ctx)
	if err != nil || counts["payments_checked"] != 2 || len(stub.calls) != 2 {
		t.Fatalf("sweep: %v %v calls %v", counts, err, stub.calls)
	}
	a.commerceSettles(t, id, ref, 5000000, "NGN")
	stub.calls = nil
	a.sql(t, `UPDATE ad_charge SET last_verification_at = NULL`)
	if _, err := a.s.AdsSchedule(ctx); err != nil {
		t.Fatal(err)
	}
	for _, c := range stub.calls {
		if c == ref {
			t.Fatalf("a settled charge was verified again")
		}
	}
	// The campaign was paid exactly once however many times commerce heard of it.
	if n := a.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1 AND account = 'ad_escrow'`, id); n != 1 {
		t.Fatalf("%d escrow lines, want 1", n)
	}
}

func TestAdsSafetyPauseStopsServingAndOnlyStaffLiftIt(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Report me")
	id := a.running(t, d, campaignBody(post, nil))
	if len(a.slot(t, a.viewer(t), "feed", 5)) != 1 {
		t.Fatalf("not serving before the pause")
	}
	creative := a.creativeOf(t, id)
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return a.s.PauseAdForSafety(ctx, tx, creative, "reports")
	})
	st, _, _, _, _ := a.campaignRow(t, id)
	if st != "paused" || len(a.slot(t, a.viewer(t), "feed", 5)) != 0 {
		t.Fatalf("after a safety pause: %s", st)
	}
	for _, step := range []route{{"POST", "/ads/campaigns/{id}/resume", nil}, {"PATCH", "/ads/campaigns/{id}", map[string]any{"audience": map[string]any{"kind": "everyone"}}}} {
		if r := a.call(t, d, step.method, fillID(step.path, id), step.body); r.Status != 409 {
			t.Fatalf("%s %s on a safety pause: %d %s", step.method, step.path, r.Status, r.Raw)
		}
	}
	if err := a.s.DB.AsSystem(context.Background(), func(tx pgx.Tx) error {
		return a.s.PauseAdForSafety(context.Background(), tx, creative, "boredom")
	}); err == nil {
		t.Fatalf("an unknown pause reason was accepted")
	}
}
