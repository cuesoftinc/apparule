package service_test

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/iap/iaptest"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

const (
	iapBundle = "io.cuesoft.apparule"
	iapTier2  = "io.cuesoft.apparule.promo.tier2" // $25.00
	iapTier3  = "io.cuesoft.apparule.promo.tier3" // $50.00
	iapStore  = "X-Apparule-Store"
)

// iapEnv is the ads env with Apple In-App Purchase on and Apple's signatures
// replaced by a throwaway root.
type iapEnv struct {
	*adsEnv
	apple *iaptest.Issuer
	seq   int
	// at is what Apple would answer for each transaction id; lookups counts the calls.
	at      map[string]iap.Transaction
	lookups int
	down    bool
}

// Transaction is the fake App Store Server API: the transaction as Apple holds it now.
func (e *iapEnv) Transaction(_ context.Context, id, _ string) (*iap.Transaction, error) {
	e.lookups++
	if e.down {
		return nil, errors.New("Apple is unreachable")
	}
	t, ok := e.at[id]
	if !ok {
		return nil, iap.ErrUnknownTransaction
	}
	return &t, nil
}

func iapSetup(t *testing.T) *iapEnv {
	t.Helper()
	a := adsSetup(t)
	a.s.Config.Ads.AppleIAP.Enabled = true
	a.s.Config.Capabilities.PromotionStores = []string{"app_store"}
	apple := iaptest.New(time.Now(), true)
	a.s.IAPVerifier = apple.Verifier(iapBundle, false)
	e := &iapEnv{adsEnv: a, apple: apple, at: map[string]iap.Transaction{}}
	a.s.IAPLookup = e
	return e
}

// usdBody is a campaign an iOS build can pay: USD, a budget that is a tier.
func usdBody(post string, budget int, over map[string]any) map[string]any {
	b := campaignBody(post, map[string]any{"currency": "USD", "budget_minor": budget})
	for k, v := range over {
		b[k] = v
	}
	return b
}

// payOnIOS opens the App Store checkout of an approved campaign.
func (e *iapEnv) payOnIOS(t *testing.T, d *service.Principal, id string) adReply {
	t.Helper()
	return e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, iapStore, "app_store")
}

// purchase is the signed transaction StoreKit hands back for a checkout.
func (e *iapEnv) purchase(token, product string, mutate func(*iap.Transaction)) string {
	e.seq++
	id := fmt.Sprintf("20000%05d", e.seq)
	tx := iap.Transaction{TransactionID: id, OriginalTransactionID: id,
		BundleID: iapBundle, ProductID: product, Type: "Consumable", AppAccountToken: token, Environment: iap.Production, Quantity: 1}
	if mutate != nil {
		mutate(&tx)
	}
	e.at[tx.TransactionID] = tx
	return e.apple.Transaction(tx)
}

func (e *iapEnv) send(t *testing.T, who *service.Principal, signed string) adReply {
	t.Helper()
	return e.call(t, who, "POST", "/ads/iap/transactions", map[string]any{"signed_transaction": signed})
}

// settled runs one campaign from approval to settled through the App Store.
func (e *iapEnv) settled(t *testing.T, d *service.Principal, id string, product string) (token, txn string) {
	t.Helper()
	co := e.must(t, e.payOnIOS(t, d, id), 200)
	token = co.str("checkout", "app_account_token")
	signed := e.purchase(token, product, nil)
	e.must(t, e.send(t, d, signed), 200)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id FROM ad_charge WHERE id = $1`, token).Scan(&txn)
	})
	e.commerceSettles(t, id, co.str("checkout", "reference"), int64(co.num("checkout", "budget_minor")), "USD")
	return token, txn
}

func TestIAPPayIsOneTierInUSDWithNoVatAndNeverAHostedPage(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Iro and buba")
	id := e.approved(t, d, usdBody(post, 2500, nil))

	co := e.must(t, e.payOnIOS(t, d, id), 200)
	if co.str("checkout", "provider") != "apple_iap" || co.str("checkout", "product_id") != iapTier2 ||
		co.num("checkout", "amount_minor") != 2500 || co.num("checkout", "budget_minor") != 2500 || co.str("checkout", "currency") != "USD" ||
		co.num("checkout", "vat", "amount_minor") != 0 || co.str("checkout", "url") != "" || co.str("checkout", "app_account_token") == "" {
		t.Fatalf("checkout: %s", co.Raw)
	}
	if e.provider.sessionCount() != 0 {
		t.Fatalf("a hosted checkout was opened for an App Store payment")
	}

	// The web is unchanged: the same campaign pays through Stripe or Paystack with its VAT.
	web := e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil)
	if web.Status == 200 && web.str("checkout", "provider") == "apple_iap" {
		t.Fatalf("a browser got an App Store checkout: %s", web.Raw)
	}

	// A budget that is no tier, a currency the App Store does not sell in, and a
	// deployment without In-App Purchase are each refused before anything is charged.
	odd := e.approved(t, d, usdBody(post, 2600, map[string]any{"name": "Odd budget"}))
	if r := e.payOnIOS(t, d, odd); r.Status != 409 || r.errCode() != "iap_budget_not_a_tier" {
		t.Fatalf("an odd budget: %d %s", r.Status, r.Raw)
	}
	naira := e.approved(t, d, campaignBody(post, map[string]any{"name": "Naira"}))
	if r := e.payOnIOS(t, d, naira); r.Status != 409 || r.errCode() != "iap_currency_unsupported" {
		t.Fatalf("naira: %d %s", r.Status, r.Raw)
	}
	// An iOS build whose store is not listed in PROMOTION_PURCHASE_STORES is refused first, as before.
	e.s.Config.Capabilities.PromotionStores = nil
	if r := e.payOnIOS(t, d, id); r.Status != 503 || r.Body["error"].(map[string]any)["details"].(map[string]any)["capability"] != "buy_promotion" {
		t.Fatalf("unlisted store: %d %s", r.Status, r.Raw)
	}
	e.s.Config.Capabilities.PromotionStores = []string{"app_store"}
	e.s.Config.Ads.AppleIAP.Enabled = false
	if r := e.payOnIOS(t, d, id); r.Status != 502 {
		t.Fatalf("In-App Purchase off: %d %s", r.Status, r.Raw)
	}
}

func TestIAPRateCardAndProductsOnIOS(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	card := e.must(t, e.call(t, d, "GET", "/ads/rate-card?currency=NGN", nil, iapStore, "app_store"), 200)
	cur, _ := card.Body["supported_currencies"].([]any)
	if card.str("currency") != "USD" || len(cur) != 1 || cur[0].(map[string]any)["provider"] != "apple_iap" || cur[0].(map[string]any)["available"] != true {
		t.Fatalf("iOS rate card: %s", card.Raw)
	}
	web := e.must(t, e.call(t, d, "GET", "/ads/rate-card?currency=NGN", nil), 200)
	if web.str("currency") != "NGN" {
		t.Fatalf("web rate card changed: %s", web.Raw)
	}
	prod := e.must(t, e.call(t, d, "GET", "/ads/iap/products", nil), 200)
	list, _ := prod.Body["products"].([]any)
	if len(list) != len(iap.Tiers()) || prod.str("currency") != "USD" || prod.Body["available"] != true {
		t.Fatalf("products: %s", prod.Raw)
	}
}

func TestIAPVerifySettlesOnceThroughCommerceAndLeavesTheRecords(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Gele")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	co := e.must(t, e.payOnIOS(t, d, id), 200)
	token, ref := co.str("checkout", "app_account_token"), co.str("checkout", "reference")
	signed := e.purchase(token, iapTier2, nil)

	first := e.must(t, e.send(t, d, signed), 200)
	if first.str("status") != "pending" || first.str("campaign_id") != id || first.str("reference") != ref {
		t.Fatalf("first send: %s", first.Raw)
	}
	e.must(t, e.send(t, d, signed), 200) // StoreKit sends an unfinished transaction again
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "apple_iap" {
		t.Fatalf("%d provider events: %v", len(events), events)
	}
	payload, _ := events[0]["payload"].(map[string]any)
	ad, _ := events[0]["ad_charge"].(map[string]any)
	pay, _ := ad["payment"].(map[string]any)
	vat, _ := ad["vat"].(map[string]any)
	if payload["status"] != "success" || payload["reference"] != ref || payload["amount"].(float64) != 2500 || payload["currency"] != "USD" ||
		pay["amount"].(float64) != 2500 || vat["amount"].(float64) != 0 || ad["campaign_id"] != id {
		t.Fatalf("provider event: %v", events[0])
	}

	// Commerce settles it; the app is then told it is settled and finishes the transaction.
	e.commerceSettles(t, id, ref, 2500, "USD")
	if r := e.must(t, e.send(t, d, signed), 200); r.str("status") != "settled" {
		t.Fatalf("after settling: %s", r.Raw)
	}
	camp := e.must(t, e.call(t, d, "GET", "/ads/campaigns/"+id, nil), 200)
	if camp.str("paid_via") != "apple_iap" || camp.Body["paid"] != true {
		t.Fatalf("campaign record: %s", camp.Raw)
	}
	receipts := e.must(t, e.call(t, d, "GET", "/ads/receipts", nil), 200)
	items, _ := receipts.Body["items"].([]any)
	if len(items) != 1 {
		t.Fatalf("receipts: %s", receipts.Raw)
	}
	rc := items[0].(map[string]any)
	if rc["provider"] != "apple_iap" || rc["amount_minor"].(float64) != 2500 || rc["vat"].(map[string]any)["amount_minor"].(float64) != 0 {
		t.Fatalf("receipt: %v", rc)
	}
	if n := e.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1 AND account IN ('ad_escrow', 'vat_payable')`, id); n != 1 {
		t.Fatalf("%d escrow or VAT lines, want only the escrow line", n)
	}
}

func TestIAPVerifyRefusals(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	rival := e.designer(t)
	post := e.post(t, d, "Refuse me")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	co := e.must(t, e.payOnIOS(t, d, id), 200)
	token := co.str("checkout", "app_account_token")
	tampered := func(s string) string { return s[:len(s)-4] + "AAAA" }

	tests := []struct {
		name   string
		who    *service.Principal
		signed string
		status int
		code   string
	}{
		{"wrong bundle", d, e.purchase(token, iapTier2, func(x *iap.Transaction) { x.BundleID = "com.other.app" }), 422, "iap_transaction_invalid"},
		{"bad signature", d, tampered(e.purchase(token, iapTier2, nil)), 422, "iap_transaction_invalid"},
		{"signed by another root", d, iaptest.New(time.Now(), true).Transaction(iap.Transaction{TransactionID: "1", BundleID: iapBundle, ProductID: iapTier2, Type: "Consumable", AppAccountToken: token, Environment: iap.Production, Quantity: 1}), 422, "iap_transaction_invalid"},
		{"sandbox in production", d, e.purchase(token, iapTier2, func(x *iap.Transaction) { x.Environment = iap.Sandbox }), 422, "iap_transaction_invalid"},
		{"a product that is no tier", d, e.purchase(token, "io.cuesoft.apparule.coins", nil), 422, "iap_product_unknown"},
		{"not tied to a payment", d, e.purchase("", iapTier2, nil), 422, "iap_transaction_unbound"},
		{"a tier the charge did not ask for", d, e.purchase(token, iapTier3, nil), 409, "iap_product_mismatch"},
		{"refunded already", d, e.purchase(token, iapTier2, func(x *iap.Transaction) { x.RevocationDate = time.Now().UnixMilli() }), 409, "iap_transaction_revoked"},
		{"someone else's payment", rival, e.purchase(token, iapTier2, nil), 404, "not_found"},
		{"a charge that does not exist", d, e.purchase("00000000-0000-4000-8000-000000000000", iapTier2, nil), 404, "not_found"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if r := e.send(t, tt.who, tt.signed); r.Status != tt.status || r.errCode() != tt.code {
				t.Fatalf("%d %s, want %d %s", r.Status, r.Raw, tt.status, tt.code)
			}
		})
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE apple_transaction_id IS NOT NULL`); n != 0 {
		t.Fatalf("a refused purchase was bound to a charge")
	}
	if len(e.outbox(t, kafka.EventPaymentsProviderEvent)) != 0 {
		t.Fatalf("a refused purchase reached commerce")
	}
}

func TestIAPReplayedTransactionIsRefusedAndCreditsNothingTwice(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Replay me")
	one := e.approved(t, d, usdBody(post, 2500, map[string]any{"name": "One"}))
	two := e.approved(t, d, usdBody(post, 2500, map[string]any{"name": "Two"}))
	tokenOne := e.must(t, e.payOnIOS(t, d, one), 200).str("checkout", "app_account_token")
	tokenTwo := e.must(t, e.payOnIOS(t, d, two), 200).str("checkout", "app_account_token")

	bought := e.purchase(tokenOne, iapTier2, nil)
	e.must(t, e.send(t, d, bought), 200)

	// The same Apple transaction aimed at a second campaign's charge.
	var txn string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id FROM ad_charge WHERE id = $1`, tokenOne).Scan(&txn)
	})
	replay := e.purchase(tokenTwo, iapTier2, func(x *iap.Transaction) { x.TransactionID = txn })
	if r := e.send(t, d, replay); r.Status != 409 || r.errCode() != "iap_transaction_replayed" {
		t.Fatalf("replay on another charge: %d %s", r.Status, r.Raw)
	}
	// Another purchase aimed at the charge the first already paid.
	again := e.purchase(tokenOne, iapTier2, func(x *iap.Transaction) { x.TransactionID = "2000009999" })
	if r := e.send(t, d, again); r.Status != 409 || r.errCode() != "iap_transaction_replayed" {
		t.Fatalf("second purchase on a paid charge: %d %s", r.Status, r.Raw)
	}
	if n := e.count(t, `SELECT count(*) FROM provider_event WHERE provider = 'apple_iap'`); n != 1 {
		t.Fatalf("%d provider events, want 1", n)
	}
}

// signedNotification is what Apple POSTs for a transaction.
func (e *iapEnv) notify(t *testing.T, uuid, kind, txn, token, product string, env string) adReply {
	t.Helper()
	signedTx := e.apple.Transaction(iap.Transaction{TransactionID: txn, OriginalTransactionID: txn, BundleID: iapBundle, ProductID: product,
		Type: "Consumable", AppAccountToken: token, Environment: env, Quantity: 1})
	return e.rawNotification(t, e.apple.Notification(uuid, kind, "", iapBundle, env, signedTx))
}

func (e *iapEnv) rawNotification(t *testing.T, signedPayload string) adReply {
	t.Helper()
	body := []byte(`{"signedPayload":"` + signedPayload + `"}`)
	req, _ := http.NewRequest("POST", e.srv.URL+"/webhooks/apple", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	return adReply{Status: resp.StatusCode}
}

func TestIAPRefundNotificationPausesTheCampaignOnceAndBooksTheLedger(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Refund me")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	token, txn := e.settled(t, d, id, iapTier2)
	e.commerceState(t, id, "active", "USD", 0, 0, time.Now())
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, id)
		return err
	})

	const first = "11111111-1111-4111-8111-111111111111"
	if r := e.notify(t, first, "REFUND", txn, token, iapTier2, iap.Production); r.Status != 200 {
		t.Fatalf("refund notification: %d", r.Status)
	}
	status, _, budget, _, _ := e.campaignRow(t, id)
	if status != "paused" || budget != 1 {
		t.Fatalf("after the refund: status %s budget %d", status, budget)
	}
	camp := e.must(t, e.call(t, d, "GET", "/ads/campaigns/"+id, nil), 200)
	if camp.str("paused_reason") != "dispute" {
		t.Fatalf("paused reason: %s", camp.Raw)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE id = $1 AND state = 'refunded' AND refunded_minor = 2500`, token); n != 1 {
		t.Fatalf("the charge is not refunded")
	}
	escrow := e.count(t, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1 AND account = 'ad_escrow'`, id)
	back := e.count(t, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1 AND account = 'ad_refund'`, id)
	if escrow != 0 || back != 2500 {
		t.Fatalf("ledger: escrow %d refund %d", escrow, back)
	}
	// A resume by the advertiser is refused: only staff lift it.
	if r := e.call(t, d, "POST", "/ads/campaigns/"+id+"/resume", nil); r.Status != 409 {
		t.Fatalf("resume after an Apple refund: %d %s", r.Status, r.Raw)
	}

	// Redelivery of the same notification, and a second one for the same purchase, change nothing.
	e.notify(t, first, "REFUND", txn, token, iapTier2, iap.Production)
	e.notify(t, "22222222-2222-4222-8222-222222222222", "REVOKE", txn, token, iapTier2, iap.Production)
	if n := e.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1 AND account = 'ad_refund'`, id); n != 1 {
		t.Fatalf("%d refund lines, want 1", n)
	}
	if n := e.count(t, `SELECT count(*) FROM apple_iap_notification`); n != 2 {
		t.Fatalf("%d stored notifications, want 2", n)
	}
	if out := e.count(t, `SELECT count(*) FROM apple_iap_notification WHERE outcome = 'already_refunded'`); out != 1 {
		t.Fatalf("the second notification was not recognised as a repeat")
	}
}

func TestIAPRefundOfATopUpReducesTheBudgetAndKeepsTheCampaignRunning(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Top me up")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	e.settled(t, d, id, iapTier2)
	e.commerceState(t, id, "active", "USD", 0, 0, time.Now())
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, id)
		return err
	})

	// Raise the budget to the next tier's worth: the difference is one more purchase of the same tier.
	e.must(t, e.call(t, d, "PATCH", "/ads/campaigns/"+id, map[string]any{"budget_minor": 5000}), 200)
	topUp := e.must(t, e.payOnIOS(t, d, id), 200)
	if topUp.str("checkout", "product_id") != iapTier2 || topUp.num("checkout", "budget_minor") != 2500 {
		t.Fatalf("top-up checkout: %s", topUp.Raw)
	}
	token := topUp.str("checkout", "app_account_token")
	e.must(t, e.send(t, d, e.purchase(token, iapTier2, nil)), 200)
	var txn string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id FROM ad_charge WHERE id = $1`, token).Scan(&txn)
	})
	e.commerceSettles(t, id, topUp.str("checkout", "reference"), 2500, "USD")
	if _, _, budget, _, _ := e.campaignRow(t, id); budget != 5000 {
		t.Fatalf("budget after the top-up: %d", budget)
	}

	if r := e.notify(t, "33333333-3333-4333-8333-333333333333", "REFUND", txn, token, iapTier2, iap.Production); r.Status != 200 {
		t.Fatalf("notification: %d", r.Status)
	}
	status, _, budget, _, _ := e.campaignRow(t, id)
	if status != "active" || budget != 2500 {
		t.Fatalf("after the top-up refund: status %s budget %d", status, budget)
	}
}

func TestIAPNotificationRefusalsAndIgnoredTypes(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Odd notices")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	token, txn := e.settled(t, d, id, iapTier2)

	if r := e.rawNotification(t, "not.a.jws"); r.Status != 401 {
		t.Fatalf("garbage: %d", r.Status)
	}
	other := iaptest.New(time.Now(), true)
	if r := e.rawNotification(t, other.Notification("44444444-4444-4444-8444-444444444444", "REFUND", "", iapBundle, iap.Production, "")); r.Status != 401 {
		t.Fatalf("signed by another root: %d", r.Status)
	}
	// Another app's, or a Sandbox one on a production deployment, is acknowledged and ignored.
	if r := e.rawNotification(t, e.apple.Notification("55555555-5555-4555-8555-555555555555", "REFUND", "", "com.other.app", iap.Production, "")); r.Status != 200 {
		t.Fatalf("another app: %d", r.Status)
	}
	if r := e.notify(t, "66666666-6666-4666-8666-666666666666", "REFUND", txn, token, iapTier2, iap.Sandbox); r.Status != 200 {
		t.Fatalf("sandbox: %d", r.Status)
	}
	// A type that is not a refund is stored and changes nothing; a refund of a purchase no charge holds is noted.
	if r := e.notify(t, "77777777-7777-4777-8777-777777777777", "ONE_TIME_CHARGE", txn, token, iapTier2, iap.Production); r.Status != 200 {
		t.Fatalf("one-time charge: %d", r.Status)
	}
	if r := e.notify(t, "88888888-8888-4888-8888-888888888888", "REFUND", "2000000777", token, iapTier2, iap.Production); r.Status != 200 {
		t.Fatalf("unknown purchase: %d", r.Status)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE id = $1 AND state = 'held'`, token); n != 1 {
		t.Fatalf("a notification that is no refund of this purchase changed the charge")
	}
	if n := e.count(t, `SELECT count(*) FROM apple_iap_notification WHERE outcome = 'unknown_transaction'`); n != 1 {
		t.Fatalf("the unknown purchase was not noted")
	}
}

func TestIAPEndedCampaignAsksCommerceForNoRefundOfAnAppleCharge(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "End me")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	e.settled(t, d, id, iapTier2)
	e.commerceState(t, id, "active", "USD", 0, 0, time.Now())
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, id)
		return err
	})
	e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/end", nil), 200)
	asks := e.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 {
		t.Fatalf("%d refund requests", len(asks))
	}
	if charges, _ := asks[0]["charges"].([]any); len(charges) != 0 {
		t.Fatalf("an App Store charge was offered for a refund from here: %v", charges)
	}
}

// A refund that Apple reports before any charge holds the purchase is kept, so
// the same purchase handed in afterwards earns nothing.
func TestIAPRefundBeforeTheClientSendsItStaysRefunded(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Refunded first")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	token := e.must(t, e.payOnIOS(t, d, id), 200).str("checkout", "app_account_token")

	const txn = "2000077777"
	// The client's copy of the transaction carries no revocation date; Apple's refund notice names it first.
	signed := e.purchase(token, iapTier2, func(x *iap.Transaction) { x.TransactionID, x.OriginalTransactionID = txn, txn })
	if r := e.notify(t, "99999999-9999-4999-8999-999999999999", "REFUND", txn, token, iapTier2, iap.Production); r.Status != 200 {
		t.Fatalf("notification: %d", r.Status)
	}
	if r := e.send(t, d, signed); r.Status != 409 || r.errCode() != "iap_transaction_revoked" {
		t.Fatalf("a refunded purchase was accepted: %d %s", r.Status, r.Raw)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE apple_transaction_id IS NOT NULL`); n != 0 {
		t.Fatalf("a refunded purchase was bound to a charge")
	}
	if len(e.outbox(t, kafka.EventPaymentsProviderEvent)) != 0 {
		t.Fatalf("a refunded purchase reached commerce")
	}
}

// Apple's current answer decides: a copy signed before a refund is not enough.
func TestIAPAppleLookupDecidesBeforeAnythingIsCredited(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Look it up")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	co := e.must(t, e.payOnIOS(t, d, id), 200)
	token, ref := co.str("checkout", "app_account_token"), co.str("checkout", "reference")
	unbound := func() {
		t.Helper()
		if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE apple_transaction_id IS NOT NULL`); n != 0 || len(e.outbox(t, kafka.EventPaymentsProviderEvent)) != 0 {
			t.Fatalf("a purchase Apple did not stand behind was credited")
		}
	}

	revoked := e.purchase(token, iapTier2, nil)
	for id, tx := range e.at { // Apple refunded it after the app's copy was signed
		tx.RevocationDate = time.Now().UnixMilli()
		e.at[id] = tx
	}
	if r := e.send(t, d, revoked); r.Status != 409 || r.errCode() != "iap_transaction_revoked" {
		t.Fatalf("revoked at Apple: %d %s", r.Status, r.Raw)
	}
	unbound()

	forged := e.purchase(token, iapTier2, nil)
	e.at = map[string]iap.Transaction{} // Apple has never heard of it
	if r := e.send(t, d, forged); r.Status != 422 || r.errCode() != "iap_transaction_invalid" {
		t.Fatalf("unknown to Apple: %d %s", r.Status, r.Raw)
	}
	unbound()

	good := e.purchase(token, iapTier2, nil)
	e.down = true
	if r := e.send(t, d, good); r.Status != 502 {
		t.Fatalf("Apple unreachable: %d %s", r.Status, r.Raw)
	}
	unbound()

	e.down = false
	e.must(t, e.send(t, d, good), 200)
	e.send(t, d, good) // the app polls while commerce books it: each call asks Apple again
	if e.lookups < 3 {
		t.Fatalf("a pending purchase was not looked up on every submission: %d lookups", e.lookups)
	}
	e.commerceSettles(t, id, ref, 2500, "USD")
	calls := e.lookups
	if r := e.must(t, e.send(t, d, good), 200); r.str("status") != "settled" || e.lookups != calls {
		t.Fatalf("a settled purchase went back to Apple or was not settled: %s", r.Raw)
	}
}

// A purchase bound to its charge but not yet booked (a crash after the bind) is
// checked again on the next submission: the fast path is only for settled charges.
func TestIAPBoundButPendingPurchaseIsCheckedAgain(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	post := e.post(t, d, "Bound then refunded")
	id := e.approved(t, d, usdBody(post, 2500, nil))
	token := e.must(t, e.payOnIOS(t, d, id), 200).str("checkout", "app_account_token")
	const txn = "2000066666"
	signed := e.purchase(token, iapTier2, func(x *iap.Transaction) { x.TransactionID, x.OriginalTransactionID = txn, txn })
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET apple_transaction_id = $2, apple_original_transaction_id = $2, apple_product_id = $3, apple_environment = 'Production' WHERE id = $1`,
			token, txn, iapTier2)
		return err
	})
	tx := e.at[txn]
	tx.RevocationDate = time.Now().UnixMilli() // Apple has refunded it since
	e.at[txn] = tx
	if r := e.send(t, d, signed); r.Status != 409 || r.errCode() != "iap_transaction_revoked" {
		t.Fatalf("a bound, pending, refunded purchase was credited: %d %s", r.Status, r.Raw)
	}
	if len(e.outbox(t, kafka.EventPaymentsProviderEvent)) != 0 {
		t.Fatalf("a refunded purchase reached commerce")
	}
	// A refund notice kept since the bind refuses it as well.
	tx.RevocationDate = 0
	e.at[txn] = tx
	e.notify(t, "98989898-9898-4989-8989-989898989898", "REFUND", txn, token, iapTier2, iap.Production)
	if r := e.send(t, d, signed); r.Status != 409 {
		t.Fatalf("after the refund notice: %d %s", r.Status, r.Raw)
	}
}
