package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// stubPolicy is the text policy: the headline decides, so a test picks the answer.
type stubPolicy struct {
	mu    sync.Mutex
	calls []service.AdPolicyRequest
	down  bool
}

func (p *stubPolicy) Check(_ context.Context, in service.AdPolicyRequest) (service.AdPolicyResult, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.calls = append(p.calls, in)
	if p.down {
		return service.AdPolicyResult{}, errors.New("moderation is away")
	}
	text := strings.ToLower(in.Headline + " " + in.Caption)
	switch {
	case strings.Contains(text, "guaranteed"):
		return service.AdPolicyResult{Decision: "refused", Reason: "misleading", DecisionID: uuid.NewString()}, nil
	case strings.Contains(text, "maybe"):
		return service.AdPolicyResult{Decision: "unsure", DecisionID: uuid.NewString()}, nil
	}
	return service.AdPolicyResult{Decision: "allowed", DecisionID: uuid.NewString()}, nil
}

// adsEnv is the integration env with the ads parts wired and the real router
// (the real handlers and the session middleware) in front of it.
type adsEnv struct {
	*signinEnv
	srv      *httptest.Server
	counters *ads.Memory
	policy   *stubPolicy
	provider *providerStub
	vats     map[string]int64
	tokens   map[string]string
	nextUID  int
}

func adsSetup(t *testing.T) *adsEnv {
	t.Helper()
	e := signinSetup(t)
	e.s.Now = time.Now
	e.s.Config.Ads.PaystackCurrencies = []string{"NGN", "GHS", "KES", "ZAR", "XOF", "USD"}
	e.s.Config.Ads.CampaignsPerDay = 10
	e.s.Config.Ads.EstimatesPerMin = 60
	e.s.Config.Ads.EventsPerMin = 600
	a := &adsEnv{signinEnv: e, counters: ads.NewMemory(), policy: &stubPolicy{}, tokens: map[string]string{}, vats: map[string]int64{}}
	e.s.Ads = service.AdsDeps{Counters: a.counters, Serve: ads.NewSigner([]byte("serve-test-secret")), Policy: a.policy}
	a.provider = newProviderStub()
	e.s.PaystackHTTPClient = &http.Client{Transport: a.provider}
	e.s.StripeHTTPClient = &http.Client{Transport: a.provider}
	e.s.PaystackBaseURL = "https://api.paystack.test"
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	jobs := &handler.Jobs{Run: map[string]func(context.Context) error{}, Verifier: nil}
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, jobs, nil)
	a.srv = httptest.NewServer(h)
	t.Cleanup(a.srv.Close)
	return a
}

// person signs a new account in. band is "18_plus", "13_17" or "" (none); a
// 13_17 account is one a parent approved, since a held one reaches nothing.
func (a *adsEnv) person(t *testing.T, band string, designer bool) *service.Principal {
	t.Helper()
	a.nextUID++
	uid := fmt.Sprintf("ads-%d", a.nextUID)
	p := a.signIn(t, uid, uid+"@example.com")
	if designer {
		if _, err := enableAdultDesigner(a.s, context.Background(), p, "Designer "+uid, ""); err != nil {
			t.Fatal(err)
		}
		p = a.refresh(t, p)
	}
	if band != "" {
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2,
				parent_consent_state = CASE WHEN $2 = '13_17' THEN 'approved' END WHERE id = $1`, p.AccountID, band)
			return err
		})
	}
	return p
}

func (a *adsEnv) designer(t *testing.T) *service.Principal { return a.person(t, "18_plus", true) }
func (a *adsEnv) viewer(t *testing.T) *service.Principal   { return a.person(t, "18_plus", false) }

func (a *adsEnv) token(t *testing.T, p *service.Principal) string {
	t.Helper()
	if tok, ok := a.tokens[p.AccountID]; ok {
		return tok
	}
	tok, err := a.s.IssueSession(context.Background(), p.AccountID)
	if err != nil {
		t.Fatal(err)
	}
	a.tokens[p.AccountID] = tok
	return tok
}

type adReply struct {
	Status int
	Body   map[string]any
	Raw    []byte
	Header http.Header
}

func (r adReply) str(path ...string) string {
	var cur any = r.Body
	for _, k := range path {
		m, _ := cur.(map[string]any)
		cur = m[k]
	}
	s, _ := cur.(string)
	return s
}

func (r adReply) num(path ...string) float64 {
	var cur any = r.Body
	for _, k := range path {
		m, _ := cur.(map[string]any)
		cur = m[k]
	}
	f, _ := cur.(float64)
	return f
}

func (r adReply) errCode() string { return r.str("error", "code") }

// call sends one request as who (nil: no session) through the real router.
func (a *adsEnv) call(t *testing.T, who *service.Principal, method, path string, body any, headers ...string) adReply {
	t.Helper()
	var rd io.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	}
	req, _ := http.NewRequest(method, a.srv.URL+"/api/v1"+path, rd)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if who != nil {
		req.Header.Set("Authorization", "Bearer "+a.token(t, who))
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(resp.Body)
	r := adReply{Status: resp.StatusCode, Raw: raw, Header: resp.Header}
	_ = json.Unmarshal(raw, &r.Body)
	if method == http.MethodPost && strings.HasSuffix(path, "/pay") && r.Status == 200 {
		a.vats[r.str("checkout", "reference")] = int64(r.num("checkout", "vat", "amount_minor"))
	}
	return r
}

func (a *adsEnv) must(t *testing.T, r adReply, status int) adReply {
	t.Helper()
	if r.Status != status {
		t.Fatalf("status %d, want %d: %s", r.Status, status, r.Raw)
	}
	return r
}

// post inserts a published post of the designer's.
func (a *adsEnv) post(t *testing.T, d *service.Principal, caption string, tags ...string) string {
	t.Helper()
	var id string
	if tags == nil {
		tags = []string{}
	}
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, style_tags, turnaround_days) VALUES ($1, $2, $3, 14) RETURNING id`,
			*d.DesignerID, caption, tags).Scan(&id)
	})
	return id
}

// adMedia inserts an ad_creative upload of the account's.
func (a *adsEnv) adMedia(t *testing.T, owner *service.Principal, kind string, videoMS int) string {
	t.Helper()
	var id string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var batch string
		if err := tx.QueryRow(ctx, `INSERT INTO media_batch (account_id, kind, status) VALUES ($1, $2, 'ready') RETURNING id`, owner.AccountID, kind).Scan(&batch); err != nil {
			return err
		}
		if videoMS > 0 {
			return tx.QueryRow(ctx, `INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height, media_type, duration_ms)
				VALUES ($1, $2, $3, 0, 'ads/test.mp4', 720, 1280, 'video', $4) RETURNING id`, batch, owner.AccountID, kind, videoMS).Scan(&id)
		}
		return tx.QueryRow(ctx, `INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height)
			VALUES ($1, $2, $3, 0, 'ads/test.jpg', 720, 1280) RETURNING id`, batch, owner.AccountID, kind).Scan(&id)
	})
	return id
}

// campaignBody is a valid POST /ads/campaigns body for a promoted post.
func campaignBody(postID string, over map[string]any) map[string]any {
	b := map[string]any{
		"name":         "Aso oke launch",
		"creative":     map[string]any{"kind": "promoted_post", "post_id": postID},
		"placements":   []string{"feed"},
		"audience":     map[string]any{"kind": "everyone"},
		"currency":     "NGN",
		"budget_minor": 5000000,
		"starts_at":    time.Now().Add(3 * time.Hour).UTC().Format(time.RFC3339),
		"ends_at":      time.Now().Add(5 * 24 * time.Hour).UTC().Format(time.RFC3339),
	}
	for k, v := range over {
		b[k] = v
	}
	return b
}

func (a *adsEnv) create(t *testing.T, d *service.Principal, body map[string]any) string {
	t.Helper()
	r := a.must(t, a.call(t, d, "POST", "/ads/campaigns", body), 201)
	return r.str("id")
}

func (a *adsEnv) approved(t *testing.T, d *service.Principal, body map[string]any) string {
	t.Helper()
	id := a.create(t, d, body)
	r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/submit", nil), 200)
	if r.str("status") != "approved" {
		t.Fatalf("status %s, want approved: %s", r.str("status"), r.Raw)
	}
	return id
}

func (a *adsEnv) pay(t *testing.T, d *service.Principal, id string) (reference string, amount float64, cur string) {
	t.Helper()
	r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	ref := r.str("checkout", "reference")
	return ref, r.num("checkout", "budget_minor"), r.str("checkout", "currency")
}

// commerceSettles is commerce's ad_charge_settled for a checkout: the money
// moves from customer funds into the ad escrow.
func (a *adsEnv) commerceSettles(t *testing.T, campaignID, reference string, amount int64, cur string) string {
	t.Helper()
	outcome := uuid.NewString()
	vat := a.vats[reference]
	msg := map[string]any{
		"outcome_id": outcome, "kind": "ad_charge_settled", "campaign_id": campaignID, "reference": reference, "provider_ref": "4099260516",
		"ad_amount": map[string]any{"amount": amount, "currency": cur},
		"ledger":    []map[string]any{{"account": "customer_funds", "amount": -(amount + vat)}, {"account": "ad_escrow", "amount": amount}},
	}
	if vat > 0 {
		msg["ad_vat"] = map[string]any{"amount": vat, "currency": cur}
		msg["ledger"] = append(msg["ledger"].([]map[string]any), map[string]any{"account": "vat_payable", "amount": vat})
	}
	a.deliverAs(t, kafka.EventPaymentsOutcome, uuid.NewString(), msg, a.s.OnPaymentOutcome)
	return outcome
}

// commerceState is commerce's ads.campaign_state.
func (a *adsEnv) commerceState(t *testing.T, campaignID, state, cur string, feed, story int64, at time.Time) {
	t.Helper()
	a.deliverAs(t, kafka.EventAdsCampaignState, uuid.NewString(), map[string]any{
		"campaign_id": campaignID, "state": state, "as_of": at.UTC().Format(time.RFC3339Nano),
		"spent": map[string]any{"total": map[string]any{"amount": feed + story, "currency": cur}, "feed": feed, "story": story},
	}, a.s.OnAdsCampaignState)
}

// batchState is commerce's state for one spend batch: as_of is when commerce read it, which for a
// redelivered batch is later than every message that followed the batch.
func (a *adsEnv) batchState(t *testing.T, campaignID, batchID, state, cur string, feed, story int64) {
	t.Helper()
	a.deliverAs(t, kafka.EventAdsCampaignState, uuid.NewString(), map[string]any{
		"campaign_id": campaignID, "state": state, "as_of": time.Now().UTC().Format(time.RFC3339Nano), "batch_id": batchID,
		"spent": map[string]any{"total": map[string]any{"amount": feed + story, "currency": cur}, "feed": feed, "story": story},
	}, a.s.OnAdsCampaignState)
}

// running makes a paid, live campaign that serves: created, approved, paid,
// settled, commerce says active and the dates are moved to cover now.
func (a *adsEnv) running(t *testing.T, d *service.Principal, body map[string]any) string {
	t.Helper()
	id := a.approved(t, d, body)
	ref, amount, cur := a.pay(t, d, id)
	a.commerceSettles(t, id, ref, int64(amount), cur)
	a.commerceState(t, id, "active", cur, 0, 0, time.Now())
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, id)
		return err
	})
	return id
}

func (a *adsEnv) campaignRow(t *testing.T, id string) (status string, spent, budget int64, commerce string, refundAsked bool) {
	t.Helper()
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT status, spent_minor, budget_minor, commerce_state, refund_requested_at IS NOT NULL FROM ad_campaign WHERE id = $1`, id).
			Scan(&status, &spent, &budget, &commerce, &refundAsked)
	})
	return
}

// count reads one number from the database as the system.
func (a *adsEnv) count(t *testing.T, sql string, args ...any) (n int64) {
	t.Helper()
	a.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&n) })
	return
}

func (a *adsEnv) slot(t *testing.T, viewer *service.Principal, placement string, organic int) []ads.Sponsored {
	t.Helper()
	out, err := a.s.Slot(context.Background(), viewer.AccountID, placement, organic)
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func newUUID() string { return uuid.NewString() }

func jsonMarshal(v any) ([]byte, error) { return json.Marshal(v) }

func jsonUnmarshal(b []byte, v any) error { return json.Unmarshal(b, v) }

func loadPrincipal(ctx context.Context, tx pgx.Tx, id string) (*service.Principal, error) {
	return repository.LoadPrincipal(ctx, tx, id)
}

// withStripe gives the account a Stripe key, so the currencies Paystack does
// not take can be paid.
func (a *adsEnv) withStripe() {
	a.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_ads", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
}

const stripeWebhookSecret = "whsec_ads_test"
