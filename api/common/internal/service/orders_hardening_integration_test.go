package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// moneyRig is a designer and a customer with the real router in front, one
// provider stub, and Stripe (and, when asked, Paystack) configured.
type moneyRig struct {
	*adsEnv
	stub            *providerStub
	designer, buyer *service.Principal
	due             string
	paystackWanted  bool
}

func newMoneyRig(t *testing.T, paystack bool) *moneyRig {
	t.Helper()
	a := adsSetup(t)
	a.withStripe()
	a.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_orders", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	// Paystack takes naira only here, so a dollar order settles through Stripe.
	a.s.Config.Ads.PaystackCurrencies = []string{"NGN"}
	if paystack {
		a.s.Config.Paystack.PublicKey, a.s.Config.Paystack.SecretKey, a.s.Config.Paystack.APIKey = "pk_test_x", "sk_test_x", "sk_test_x"
	}
	return &moneyRig{adsEnv: a, stub: a.provider, designer: a.designer(t), buyer: a.viewer(t),
		due: time.Now().AddDate(0, 0, 14).Format("2006-01-02")}
}

// payoutCountries is where a designer paid in a currency lives: an order is in its designer's payout currency.
var payoutCountries = map[string]string{"NGN": "NG", "USD": "US", "EUR": "DE", "GBP": "GB", "GHS": "GH", "KES": "KE", "ZAR": "ZA"}

// paidIn moves the rig's designer to the country whose payout currency is currency.
func (m *moneyRig) paidIn(t *testing.T, currency string) {
	t.Helper()
	country, ok := payoutCountries[currency]
	if !ok {
		t.Fatalf("no country is paid in %s", currency)
	}
	m.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET profile_location = jsonb_build_object('city', 'X', 'state', '', 'country', $2::text) WHERE id = $1`, m.designer.AccountID, country)
		return err
	})
}

// order inserts an order in currency, which is the currency its designer is paid in, so it moves the rig's designer there.
func (m *moneyRig) order(t *testing.T, ref, status, currency string) string {
	t.Helper()
	m.paidIn(t, currency)
	ctx := context.Background()
	var id string
	err := m.db.AsSystem(ctx, func(tx pgx.Tx) error {
		var postID string
		if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, 'Money hardening test', 14) RETURNING id`,
			*m.designer.DesignerID).Scan(&postID); err != nil {
			return err
		}
		var err error
		if id, err = repository.InsertOrder(ctx, tx, repository.NewOrder{PostID: postID, PostCaption: "Money hardening test",
			CustomerAccountID: m.buyer.AccountID, DesignerID: *m.designer.DesignerID, DesignerAccountID: m.designer.AccountID,
			Delivery: model.Delivery{}, Snapshot: model.SnapshotValues{}, Currency: currency}); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE request SET status = $2, quote_cents = 1000, quoted_at = now() WHERE id = $1`, id, status); err != nil {
			return err
		}
		if _, err := repository.StartPayment(ctx, tx, id, ref, currency, 1000); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE payment_attempt SET created_at = now() - interval '2 minutes' WHERE request_id = $1`, id)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return id
}

// requote is the designer changing the price: refused while a checkout holds
// the order, allowed once nothing does.
func (m *moneyRig) requote(t *testing.T, id string) adReply {
	return m.call(t, m.designer, "POST", "/requests/"+id+"/quote", map[string]any{"quote_cents": 2000, "due_at": m.due})
}

func TestQuoteHonoursOrRejectsItsCurrency(t *testing.T) {
	m := newMoneyRig(t, false)
	id := m.order(t, "apr_quote_cur_1", "requested", "USD")
	body := func(extra map[string]any) map[string]any {
		out := map[string]any{"quote_cents": 1500, "due_at": m.due}
		for k, v := range extra {
			out[k] = v
		}
		return out
	}
	r := m.call(t, m.designer, "POST", "/requests/"+id+"/quote", body(map[string]any{"currency": "NGN"}))
	if r.Status != 422 || r.errCode() != "validation_failed" || !strings.Contains(r.str("error", "message"), "USD") {
		t.Fatalf("a quote in another currency: %d %s", r.Status, r.Raw)
	}
	m.must(t, m.call(t, m.designer, "POST", "/requests/"+id+"/quote", body(map[string]any{"currency": "usd"})), 200)
	other := m.order(t, "apr_quote_cur_2", "requested", "USD")
	m.must(t, m.call(t, m.designer, "POST", "/requests/"+other+"/quote", body(nil)), 200)
}

func TestMoneyEndpointsRefuseAFieldTheyDoNotRead(t *testing.T) {
	m := newMoneyRig(t, false)
	id := m.order(t, "apr_strict_1", "quoted", "NGN")
	for name, c := range map[string]struct {
		who  *service.Principal
		path string
		body map[string]any
	}{
		"quote":          {m.designer, "/requests/" + id + "/quote", map[string]any{"quote_cents": 1500, "due_at": m.due, "surprise": 1}},
		"verify payment": {m.buyer, "/requests/" + id + "/verify-payment", map[string]any{"reference": "apr_strict_1", "surprise": 1}},
		"dispute":        {m.buyer, "/requests/" + id + "/dispute", map[string]any{"reason": "other", "surprise": 1}},
		"payout account": {m.designer, "/designer/payout-account", map[string]any{"bank_code": "057", "account_number": "1000000001", "surprise": 1}},
	} {
		r := m.call(t, c.who, "POST", c.path, c.body)
		if r.Status != 422 || r.errCode() != "validation_failed" || !strings.Contains(r.str("error", "message"), "surprise") {
			t.Errorf("%s with an unknown field: %d %s", name, r.Status, r.Raw)
		}
	}
}

func TestAFailedCheckoutFreesTheOrderAtOnce(t *testing.T) {
	m := newMoneyRig(t, true)
	// Stripe refuses the session: the shopper is told, and the price can change now.
	usd := m.order(t, "apr_hold_stripe", "quoted", "USD")
	m.stub.refuseStripe = true
	r := m.call(t, m.buyer, "POST", "/requests/"+usd+"/pay", nil, "Idempotency-Key", "k-stripe-1")
	if r.Status != 502 || r.errCode() != "provider_unavailable" {
		t.Fatalf("pay with Stripe refusing: %d %s", r.Status, r.Raw)
	}
	m.must(t, m.requote(t, usd), 200)

	// Paystack refuses the page (a currency it does not take): same.
	ngn := m.order(t, "apr_hold_paystack", "quoted", "NGN")
	m.stub.refusePaystack = true
	r = m.call(t, m.buyer, "POST", "/requests/"+ngn+"/pay", nil, "Idempotency-Key", "k-paystack-1")
	if r.Status != 502 || r.errCode() != "provider_unavailable" {
		t.Fatalf("pay with Paystack refusing: %d %s", r.Status, r.Raw)
	}
	m.must(t, m.requote(t, ngn), 200)

	// Paystack down: the popup still works, so the checkout stands and holds the order.
	down := m.order(t, "apr_hold_down", "quoted", "NGN")
	m.stub.refusePaystack, m.stub.paystackDown = false, true
	m.must(t, m.call(t, m.buyer, "POST", "/requests/"+down+"/pay", nil, "Idempotency-Key", "k-paystack-2"), 200)
	if r := m.requote(t, down); r.Status != 409 || r.errCode() != "payment_in_progress" {
		t.Fatalf("an open checkout must hold the order: %d %s", r.Status, r.Raw)
	}
}

func TestAnOldCheckoutIsAbandonedNotRelocked(t *testing.T) {
	m := newMoneyRig(t, false)
	id := m.order(t, "apr_rotate_1", "quoted", "USD")
	// A checkout older than the hold: the first change rotates its reference.
	m.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment SET updated_at = now() - interval '2 hours' WHERE request_id = $1`, id)
		return err
	})
	m.must(t, m.requote(t, id), 200)
	// Rotating must not start a new hold: the next change goes through.
	m.must(t, m.requote(t, id), 200)
	// A fresh Pay starts over and holds again.
	m.must(t, m.call(t, m.buyer, "POST", "/requests/"+id+"/pay", nil, "Idempotency-Key", "k-rotate-1"), 200)
	if r := m.requote(t, id); r.Status != 409 {
		t.Fatalf("a live checkout holds the order: %d %s", r.Status, r.Raw)
	}
}

func TestCancellingTheHostedPageFreesOnlyACheckoutThatCannotBePaid(t *testing.T) {
	m := newMoneyRig(t, false)
	ctx := context.Background()
	id := m.order(t, "apr_cancel_1", "quoted", "USD")
	r := m.must(t, m.call(t, m.buyer, "POST", "/requests/"+id+"/pay", nil, "Idempotency-Key", "k-cancel-1"), 200)
	ref := r.str("checkout", "reference")

	// Coming back without the cancelled flag changes nothing: the page is still payable.
	if got, err := m.s.VerifyPayment(ctx, m.buyer, id, ref, false); err != nil || got != "pending" {
		t.Fatalf("verify: %q %v (ref %s, sessions %d)", got, err, ref, m.stub.sessionCount())
	}
	if r := m.requote(t, id); r.Status != 409 {
		t.Fatalf("still held: %d %s", r.Status, r.Raw)
	}
	m.unthrottle(t, ref)
	// Cancelling expires the session at Stripe, then frees the order.
	if got, err := m.s.VerifyPayment(ctx, m.buyer, id, ref, true); err != nil || got != "pending" {
		t.Fatalf("cancel return: %q %v", got, err)
	}
	m.must(t, m.requote(t, id), 200)

	// A session that was paid is never expired or freed by a cancel return.
	paid := m.order(t, "apr_cancel_2", "quoted", "USD")
	r = m.must(t, m.call(t, m.buyer, "POST", "/requests/"+paid+"/pay", nil, "Idempotency-Key", "k-cancel-2"), 200)
	ref = r.str("checkout", "reference")
	m.stub.pay(ref)
	m.unthrottle(t, ref)
	if got, err := m.s.VerifyPayment(ctx, m.buyer, paid, ref, true); err != nil || got != "verification_started" {
		t.Fatalf("a paid session on a cancel return: %q %v", got, err)
	}
	if r := m.requote(t, paid); r.Status != 409 {
		t.Fatalf("a paid order stays held: %d %s", r.Status, r.Raw)
	}
}

// unthrottle lets the next verify of a reference through the claim.
func (m *moneyRig) unthrottle(t *testing.T, ref string) {
	t.Helper()
	m.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, ref)
		return err
	})
}
