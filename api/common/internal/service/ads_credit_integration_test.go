package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Promotion credit (R112): unspent budget of an App Store campaign comes back
// as credit on the account and pays the next campaign on any platform.

// creditCase is a campaign paid on iOS, live, spent 640 and ended, with the
// unspent 1 860 of its 2 500 returned as credit the way commerce books it.
type creditCase struct {
	id, reference string
	returned      int64
	outcome       string
}

func (e *iapEnv) endedAppleCampaign(t *testing.T, d *service.Principal, name string) creditCase {
	return e.endedAppleCampaignSpent(t, d, name, 640)
}

func (e *iapEnv) endedAppleCampaignSpent(t *testing.T, d *service.Principal, name string, spent int64) creditCase {
	t.Helper()
	post := e.post(t, d, name)
	id := e.approved(t, d, usdBody(post, 2500, map[string]any{"name": name}))
	token, _ := e.settled(t, d, id, iapTier2)
	var ref string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT reference FROM ad_charge WHERE id = $1`, token).Scan(&ref)
	})
	e.commerceState(t, id, "active", "USD", 0, 0, time.Now())
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, id)
		return err
	})
	e.commerceState(t, id, "active", "USD", spent, 0, time.Now().Add(time.Second))
	e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/end", nil), 200)
	return creditCase{id: id, reference: ref, returned: 2500 - spent}
}

// commerceIssuesCredit is commerce's answer to the refund request of an App Store charge.
func (e *iapEnv) commerceIssuesCredit(t *testing.T, c *creditCase) {
	t.Helper()
	c.outcome = uuid.NewString()
	e.deliverAs(t, kafka.EventPaymentsOutcome, c.id+":credit", map[string]any{
		"outcome_id": c.outcome, "kind": "ad_credit_issued", "campaign_id": c.id, "reference": c.reference,
		"ad_amount": map[string]any{"amount": c.returned, "currency": "USD"},
		"ledger":    []map[string]any{{"account": "ad_escrow", "amount": -c.returned}, {"account": "ad_credit", "amount": c.returned}},
	}, e.s.OnPaymentOutcome)
}

// creditSettles is commerce settling a charge the credit pays: the money moves
// from the credit account, not from customer funds.
func (e *iapEnv) creditSettles(t *testing.T, campaignID, reference string, amount int64) {
	t.Helper()
	e.deliverAs(t, kafka.EventPaymentsOutcome, uuid.NewString(), map[string]any{
		"outcome_id": uuid.NewString(), "kind": "ad_charge_settled", "campaign_id": campaignID, "reference": reference, "provider_ref": "credit:" + reference,
		"ad_amount": map[string]any{"amount": amount, "currency": "USD"},
		"ledger":    []map[string]any{{"account": "ad_credit", "amount": -amount}, {"account": "ad_escrow", "amount": amount}},
	}, e.s.OnPaymentOutcome)
}

func (e *iapEnv) balance(t *testing.T, d *service.Principal, store ...string) int64 {
	t.Helper()
	r := e.must(t, e.call(t, d, "GET", "/ads/credit", nil, store...), 200)
	list, _ := r.Body["balances"].([]any)
	for _, b := range list {
		m, _ := b.(map[string]any)
		if m["currency"] == "USD" {
			return int64(m["balance_minor"].(float64))
		}
	}
	return 0
}

func (e *iapEnv) ledgerSum(t *testing.T, campaignID, account string) int64 {
	t.Helper()
	return e.count(t, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1 AND account = $2`, campaignID, account)
}

func TestCreditEndedAppleCampaignAsksCommerceToReturnItsUnspentBudget(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "End me")
	asks := e.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 {
		t.Fatalf("%d refund requests", len(asks))
	}
	charges, _ := asks[0]["charges"].([]any)
	if len(charges) != 1 {
		t.Fatalf("the App Store charge is not in the request: %v", asks[0])
	}
	ch, _ := charges[0].(map[string]any)
	if ch["provider"] != "apple_iap" || ch["reference"] != c.reference || ch["budget_minor"] != float64(2500) {
		t.Fatalf("the request names the charge wrongly: %v", ch)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("credit before commerce answers: %d", got)
	}
}

func TestCreditIssuedOnceFillsTheBalanceAndTellsTheDesigner(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "Credit me")
	e.outbox(t, kafka.EventAdsRefundRequested)
	e.commerceIssuesCredit(t, &c)
	if got := e.balance(t, d); got != 1860 {
		t.Fatalf("balance %d, want 1860", got)
	}
	// The same outcome again, delivered by another message, changes nothing.
	e.deliverAs(t, kafka.EventPaymentsOutcome, c.id+":credit:again", map[string]any{
		"outcome_id": c.outcome, "kind": "ad_credit_issued", "campaign_id": c.id, "reference": c.reference,
		"ad_amount": map[string]any{"amount": c.returned, "currency": "USD"},
		"ledger":    []map[string]any{{"account": "ad_escrow", "amount": -c.returned}, {"account": "ad_credit", "amount": c.returned}},
	}, e.s.OnPaymentOutcome)
	if got := e.balance(t, d); got != 1860 {
		t.Fatalf("balance after a replay %d, want 1860", got)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit_entry WHERE account_id = $1 AND kind = 'issued'`, d.AccountID); n != 1 {
		t.Fatalf("%d issue entries, want 1", n)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1 AND state = 'partly_refunded' AND refunded_minor = 1860 AND credited_minor = 1860`, c.id); n != 1 {
		t.Fatalf("the charge does not show the credit returned")
	}
	if got := e.ledgerSum(t, c.id, "ad_credit"); got != 1860 {
		t.Fatalf("credit liability in the ledger %d, want 1860", got)
	}
	if got := e.ledgerSum(t, c.id, "ad_refund"); got != 0 {
		t.Fatalf("money was refunded: %d", got)
	}
	// The designer reads it as credit, never as a refund; a store build's note names no amount.
	var text string
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
		if m["kind"] == "ad_ended" && m["account_id"] == d.AccountID {
			text, _ = m["text"].(string)
		}
	}
	if !strings.HasSuffix(text, " of unspent budget was returned as promotion credit for Credit me") || strings.Contains(text, "refunded") {
		t.Fatalf("the note: %q", text)
	}
	// A designer does not see another account's credit.
	if got := e.balance(t, e.designer(t)); got != 0 {
		t.Fatalf("another account sees %d", got)
	}
}

func TestCreditPaysTheNextCampaignInFullOnAnyPlatformAndGoesOnce(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	e.outbox(t, kafka.EventPaymentsProviderEvent)

	// A campaign that costs less than the credit, paid from the web (no store header).
	post := e.post(t, d, "Second")
	id := e.approved(t, d, usdBody(post, 1500, map[string]any{"name": "Second"}))
	r := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	co := r.Body["checkout"].(map[string]any)
	if co["provider"] != "promo_credit" || co["amount_minor"] != float64(0) || co["budget_minor"] != float64(1500) || co["credit_minor"] != float64(1500) || co["url"] != nil {
		t.Fatalf("a credit checkout: %s", r.Raw)
	}
	ref, _ := co["reference"].(string)
	// The credit pays through commerce like any charge: one event queued.
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "promo_credit" {
		t.Fatalf("provider events: %v", events)
	}
	// Until commerce settles it the credit is held: the balance already shows less, and a repeat of the call is the same charge.
	if got := e.balance(t, d); got != 360 {
		t.Fatalf("balance while pending %d, want 360", got)
	}
	e.creditSettles(t, id, ref, 1500)
	status, _, budget, _, _ := e.campaignRow(t, id)
	if budget != 1500 || (status != "scheduled" && status != "active") {
		t.Fatalf("after settling: %s budget %d", status, budget)
	}
	if got := e.balance(t, d); got != 360 {
		t.Fatalf("balance after %d, want 360", got)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit_entry WHERE account_id = $1 AND kind = 'applied' AND amount_minor = -1500`, d.AccountID); n != 1 {
		t.Fatalf("%d apply entries, want 1", n)
	}
	// The receipt says the credit paid, not a card.
	rc := e.must(t, e.call(t, d, "GET", "/ads/receipts", nil), 200)
	if !strings.Contains(string(rc.Raw), `"credit_minor":1500`) {
		t.Fatalf("receipts: %s", rc.Raw)
	}
	if got := e.ledgerSum(t, id, "customer_funds"); got != 0 {
		t.Fatalf("a credit payment moved customer funds: %d", got)
	}
	if got := e.ledgerSum(t, id, "ad_credit"); got != -1500 {
		t.Fatalf("credit account in the ledger %d, want -1500", got)
	}
}

func TestCreditCannotPayTwiceWhatItHolds(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	pay := func(name string) adReply {
		post := e.post(t, d, name)
		id := e.approved(t, d, usdBody(post, 1500, map[string]any{"name": name}))
		return e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	}
	first := pay("Two")
	if first.str("checkout", "provider") != "promo_credit" {
		t.Fatalf("the first: %s", first.Raw)
	}
	// 360 of credit is left: the second is a cash payment that takes it as part, and never more than is held.
	second := pay("Three")
	if second.str("checkout", "provider") == "promo_credit" {
		t.Fatalf("the credit was promised twice: %s", second.Raw)
	}
	if second.num("checkout", "credit_minor") != 360 || second.num("checkout", "budget_minor") != 1500 {
		t.Fatalf("the second: %s", second.Raw)
	}
	if second.num("checkout", "amount_minor") <= 1140 { // the cash is the rest of the budget plus its VAT
		t.Fatalf("the second cash: %s", second.Raw)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("balance with all of it held %d", got)
	}
}

func TestCreditPartOfACashPaymentIsBookedWhenTheCashSettles(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	post := e.post(t, d, "Bigger")
	id := e.approved(t, d, usdBody(post, 4000, map[string]any{"name": "Bigger"}))
	r := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	co := r.Body["checkout"].(map[string]any)
	if co["provider"] != "paystack" || co["credit_minor"] != float64(1860) || co["budget_minor"] != float64(4000) {
		t.Fatalf("a mixed checkout: %s", r.Raw)
	}
	cash := int64(4000 - 1860)
	vat := (cash*750 + 5000) / 10000
	if co["amount_minor"] != float64(cash+vat) {
		t.Fatalf("the cash is %v, want %d", co["amount_minor"], cash+vat)
	}
	ref := co["reference"].(string)
	e.vats[ref] = vat
	e.commerceSettles(t, id, ref, cash, "USD")
	status, _, budget, _, _ := e.campaignRow(t, id)
	if budget != 4000 || (status != "scheduled" && status != "active") {
		t.Fatalf("budget %d status %s, want the whole 4000 paid", budget, status)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("balance %d after the credit was used", got)
	}
	if got := e.ledgerSum(t, id, "ad_credit"); got != -1860 {
		t.Fatalf("credit account %d, want -1860", got)
	}
	if got := e.ledgerSum(t, id, "ad_escrow"); got != 4000 {
		t.Fatalf("escrow %d, want the whole budget 4000", got)
	}
	// The unspent part of a mixed payment is asked back in two parts: the cash as money, the credit as credit.
	e.outbox(t, kafka.EventAdsRefundRequested)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', status = 'active' WHERE id = $1`, id)
		return err
	})
	e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/end", nil), 200)
	asks := e.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 {
		t.Fatalf("%d refund requests", len(asks))
	}
	got := map[string]float64{}
	for _, x := range asks[0]["charges"].([]any) {
		m := x.(map[string]any)
		got[m["provider"].(string)] = m["budget_minor"].(float64)
	}
	if got["paystack"] != float64(cash) || got["promo_credit"] != 1860 {
		t.Fatalf("the request charges: %v", got)
	}
}

func TestCreditSpentBeforeItSettlesFailsTheCreditChargeAndNeverGoesNegative(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	post := e.post(t, d, "Raced")
	id := e.approved(t, d, usdBody(post, 1500, map[string]any{"name": "Raced"}))
	r := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	ref := r.str("checkout", "reference")
	// The balance goes (Apple takes the first purchase back) before commerce settles the charge.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_credit SET balance_minor = 0 WHERE account_id = $1`, d.AccountID)
		return err
	})
	e.creditSettles(t, id, ref, 1500)
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE reference = $1 AND state = 'failed'`, ref); n != 1 {
		t.Fatalf("the credit charge did not fail")
	}
	if status, _, _, _, _ := e.campaignRow(t, id); status != "approved" {
		t.Fatalf("a campaign started on credit that was no longer there: %s", status)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit WHERE balance_minor < 0`); n != 0 {
		t.Fatalf("a balance went negative")
	}
}

func TestCreditAppleCheckoutTakesCreditOnlyWhenItPaysAllOfIt(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	// 1 860 is less than a $25 tier: iOS buys the whole tier and leaves the credit alone.
	post := e.post(t, d, "Tier")
	id := e.approved(t, d, usdBody(post, 2500, map[string]any{"name": "Tier"}))
	co := e.must(t, e.payOnIOS(t, d, id), 200)
	if co.str("checkout", "provider") != "apple_iap" || co.num("checkout", "credit_minor") != 0 || co.num("checkout", "budget_minor") != 2500 {
		t.Fatalf("an iOS checkout used credit it cannot split: %s", co.Raw)
	}
	if got := e.balance(t, d, iapStore, "app_store"); got != 1860 {
		t.Fatalf("the credit changed: %d", got)
	}
	// A $15 campaign the credit covers needs no purchase at all, even on iOS.
	post2 := e.post(t, d, "Small")
	id2 := e.approved(t, d, usdBody(post2, 1500, map[string]any{"name": "Small"}))
	co2 := e.must(t, e.payOnIOS(t, d, id2), 200)
	if co2.str("checkout", "provider") != "promo_credit" || co2.num("checkout", "amount_minor") != 0 {
		t.Fatalf("an iOS checkout the credit covers: %s", co2.Raw)
	}
}

func TestCreditIsClawedBackWhenAppleTakesTheSpentPurchaseBack(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	var txn string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id FROM ad_charge WHERE reference = $1`, c.reference).Scan(&txn)
	})
	var token string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id FROM ad_charge WHERE reference = $1`, c.reference).Scan(&token)
	})
	if r := e.notify(t, uuid.NewString(), "REFUND", txn, token, iapTier2, "Production"); r.Status != 200 {
		t.Fatalf("refund notification: %d %s", r.Status, r.Raw)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("the credit of a refunded purchase stays: %d", got)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit_entry WHERE account_id = $1 AND kind = 'clawed_back' AND amount_minor = -1860`, d.AccountID); n != 1 {
		t.Fatalf("%d claw-back entries, want 1", n)
	}
	// Apple repeats itself: nothing is taken twice.
	e.notify(t, uuid.NewString(), "REFUND", txn, token, iapTier2, "Production")
	if n := e.count(t, `SELECT count(*) FROM ad_credit_entry WHERE account_id = $1 AND kind = 'clawed_back'`, d.AccountID); n != 1 {
		t.Fatalf("%d claw-back entries after a repeat, want 1", n)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit WHERE balance_minor < 0`); n != 0 {
		t.Fatalf("a balance went negative")
	}
}

func TestCreditIsInTheBoostAndCreateFlowsAsAPlainBalanceEndpoint(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	if r := e.call(t, nil, "GET", "/ads/credit", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	r := e.must(t, e.call(t, d, "GET", "/ads/credit", nil), 200)
	if list, ok := r.Body["balances"].([]any); !ok || len(list) != 0 {
		t.Fatalf("an account with no credit: %s", r.Raw)
	}
}

func TestCreditHeldByAnAbandonedPaymentIsReleasedAfterAnHourAndByPayingTheSameCampaignAgain(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c)
	post := e.post(t, d, "Abandoned")
	id := e.approved(t, d, usdBody(post, 4000, map[string]any{"name": "Abandoned"}))
	r := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	if r.num("checkout", "credit_minor") != 1860 {
		t.Fatalf("the first payment: %s", r.Raw)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("a pending payment holds %d, want all of it", got)
	}
	// Paying the same campaign again starts over with all of the credit.
	again := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	if again.num("checkout", "credit_minor") != 1860 {
		t.Fatalf("a second try on the same campaign: %s", again.Raw)
	}
	// The same key is the same charge.
	k1 := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "key-1"), 200)
	k2 := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "key-1"), 200)
	if k1.str("checkout", "reference") != k2.str("checkout", "reference") {
		t.Fatalf("one key opened two charges")
	}
	// After an hour an unfinished payment lets the credit go.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET created_at = now() - interval '2 hours' WHERE campaign_id = $1`, id)
		return err
	})
	if got := e.balance(t, d); got != 1860 {
		t.Fatalf("balance after the hold ran out %d, want 1860", got)
	}
}

func TestCreditOfAnUnspentCampaignIsClawedBackWhenAppleRefundsTheWholePurchase(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.endedAppleCampaignSpent(t, d, "Nothing spent", 0)
	e.commerceIssuesCredit(t, &c)
	if got := e.balance(t, d); got != 2500 {
		t.Fatalf("balance %d, want 2500", got)
	}
	var txn, token string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id, id FROM ad_charge WHERE reference = $1 AND state = 'refunded'`, c.reference).Scan(&txn, &token)
	})
	e.notify(t, uuid.NewString(), "REFUND", txn, token, iapTier2, "Production")
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("the credit of a refunded purchase stays: %d", got)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE reference = $1 AND credited_minor = 0`, c.reference); n != 1 {
		t.Fatalf("the charge still counts credit it no longer gave")
	}
}

// creditSpentCase is an account whose credit was spent on a live campaign before
// Apple took the purchase that earned it back: A's unspent 1 860 came back as
// credit, B was paid with 1 500 of it and has spent bSpent, and the balance is 360.
type creditSpentCase struct {
	a        creditCase
	b        string
	bRef     string
	waiting  string // an approved campaign that has not been paid
	txn, tok string
}

func (e *iapEnv) creditSpent(t *testing.T, d *service.Principal, bSpent int64) creditSpentCase {
	t.Helper()
	var c creditSpentCase
	c.a = e.endedAppleCampaign(t, d, "First")
	e.commerceIssuesCredit(t, &c.a)
	e.outbox(t, kafka.EventPaymentsProviderEvent)
	post := e.post(t, d, "Second")
	c.b = e.approved(t, d, usdBody(post, 1500, map[string]any{"name": "Second"}))
	co := e.must(t, e.call(t, d, "POST", "/ads/campaigns/"+c.b+"/pay", nil), 200)
	c.bRef = co.str("checkout", "reference")
	e.creditSettles(t, c.b, c.bRef, 1500)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days', status = 'active' WHERE id = $1`, c.b)
		return err
	})
	e.commerceState(t, c.b, "active", "USD", bSpent, 0, time.Now().Add(2*time.Second))
	c.waiting = e.approved(t, d, usdBody(e.post(t, d, "Third"), 2500, map[string]any{"name": "Third"}))
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT apple_transaction_id, id FROM ad_charge WHERE reference = $1`, c.a.reference).Scan(&c.txn, &c.tok)
	})
	if got := e.balance(t, d); got != 360 {
		t.Fatalf("balance before the refund %d, want 360", got)
	}
	return c
}

func (e *iapEnv) appleRefunds(t *testing.T, c creditSpentCase) {
	t.Helper()
	if r := e.notify(t, uuid.NewString(), "REFUND", c.txn, c.tok, iapTier2, "Production"); r.Status != 200 {
		t.Fatalf("refund notification: %d %s", r.Status, r.Raw)
	}
}

func (e *iapEnv) debt(t *testing.T, d *service.Principal) int64 {
	t.Helper()
	r := e.must(t, e.call(t, d, "GET", "/ads/credit", nil), 200)
	list, _ := r.Body["debts"].([]any)
	for _, b := range list {
		if m, _ := b.(map[string]any); m["currency"] == "USD" {
			return int64(m["balance_minor"].(float64))
		}
	}
	return 0
}

func TestCreditSpentBeforeAnAppleRefundIsTakenBackFromTheCampaignItPaid(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	c := e.creditSpent(t, d, 0)
	e.appleRefunds(t, c)

	// The 360 still in the balance goes back; the 1 500 spent comes off campaign B, which stops.
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("balance %d, want 0", got)
	}
	status, _, budget, _, _ := e.campaignRow(t, c.b)
	if status != "paused" || budget != 1 {
		t.Fatalf("the campaign that spent the credit: %s with budget %d, want paused and 1", status, budget)
	}
	var reason string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(paused_reason, '') FROM ad_campaign WHERE id = $1`, c.b).Scan(&reason)
	})
	if reason != "dispute" {
		t.Fatalf("paused for %q, want dispute", reason)
	}
	if n := e.count(t, `SELECT refunded_minor FROM ad_charge WHERE campaign_id = $1 AND provider = 'promo_credit'`, c.b); n != 1500 {
		t.Fatalf("its credit charge counts %d refunded, want 1500", n)
	}
	// Ledger: its escrow is released to the refund, as for any campaign Apple refunds.
	if got := e.ledgerSum(t, c.b, "ad_escrow"); got != 0 {
		t.Fatalf("escrow of the campaign %d, want 0", got)
	}
	if got := e.ledgerSum(t, c.b, "ad_refund"); got != 1500 {
		t.Fatalf("refund of the campaign %d, want 1500", got)
	}
	if got := e.debt(t, d); got != 0 {
		t.Fatalf("debt %d, want none: the campaign covered it", got)
	}
	// The same notification again, or another for the same purchase, takes nothing twice.
	e.appleRefunds(t, c)
	if n := e.count(t, `SELECT count(*) FROM ad_credit_debt_entry WHERE account_id = $1`, d.AccountID); n != 0 {
		t.Fatalf("%d debt entries, want 0", n)
	}
	if n := e.count(t, `SELECT count(*) FROM payment_outcome WHERE campaign_id = $1 AND kind = 'ad_credit_cut'`, c.b); n != 1 {
		t.Fatalf("%d cuts of the campaign, want 1", n)
	}
}

func TestCreditSpentThatNoCampaignCanGiveBackBecomesADebtThatBlocksNewPurchases(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	// B served 1 000 of its 1 500, so only 500 can come off it.
	c := e.creditSpent(t, d, 1000)
	e.appleRefunds(t, c)

	status, spent, budget, _, _ := e.campaignRow(t, c.b)
	if status != "budget_used" || budget != 1000 || spent != 1000 {
		t.Fatalf("campaign B: %s budget %d spent %d, want budget_used 1000 1000", status, budget, spent)
	}
	if got := e.debt(t, d); got != 1000 {
		t.Fatalf("debt %d, want 1000", got)
	}
	if got := e.balance(t, d); got != 0 {
		t.Fatalf("balance %d, want 0", got)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit_debt_entry WHERE account_id = $1 AND kind = 'opened' AND amount_minor = 1000`, d.AccountID); n != 1 {
		t.Fatalf("%d debt entries, want 1", n)
	}
	// Nothing new is sold while the debt is open: on iOS and on the web alike.
	for _, store := range [][]string{{iapStore, "app_store"}, nil} {
		r := e.call(t, d, "POST", "/ads/campaigns/"+c.waiting+"/pay", nil, store...)
		if r.Status != 409 || r.str("error", "code") != "promotion_debt" {
			t.Fatalf("a purchase with a debt open (%v): %d %s", store, r.Status, r.Raw)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, c.waiting); n != 0 {
		t.Fatalf("a blocked purchase left %d charges", n)
	}
	// A repeat of the refund adds no debt.
	e.appleRefunds(t, c)
	if got := e.debt(t, d); got != 1000 {
		t.Fatalf("debt after a repeat %d, want 1000", got)
	}
}

func TestCreditThatComesBackPaysTheDebtFirstAndThenOpensPurchasesAgain(t *testing.T) {
	e := iapSetup(t)
	d := e.designer(t)
	// Another ended App Store campaign whose unspent budget commerce has not returned yet.
	later := e.endedAppleCampaign(t, d, "Fourth")
	c := e.creditSpent(t, d, 1000)
	e.appleRefunds(t, c)
	if got := e.debt(t, d); got != 1000 {
		t.Fatalf("debt %d, want 1000", got)
	}
	// 300 of campaign B's budget comes back: all of it goes to the debt, none reaches the balance.
	e.deliverAs(t, kafka.EventPaymentsOutcome, uuid.NewString(), map[string]any{
		"outcome_id": uuid.NewString(), "kind": "ad_credit_issued", "campaign_id": c.b, "reference": c.bRef,
		"ad_amount": map[string]any{"amount": 300, "currency": "USD"},
		"ledger":    []map[string]any{{"account": "ad_escrow", "amount": -300}, {"account": "ad_credit", "amount": 300}},
	}, e.s.OnPaymentOutcome)
	if debt, bal := e.debt(t, d), e.balance(t, d); debt != 700 || bal != 0 {
		t.Fatalf("after 300: debt %d balance %d, want 700 and 0", debt, bal)
	}
	if r := e.call(t, d, "POST", "/ads/campaigns/"+c.waiting+"/pay", nil, iapStore, "app_store"); r.Status != 409 {
		t.Fatalf("a purchase with 700 still owed: %d", r.Status)
	}
	// 1 860 comes back from the other campaign: 700 pays the rest of the debt, 1 160 is credit.
	e.commerceIssuesCredit(t, &later)
	if debt, bal := e.debt(t, d), e.balance(t, d); debt != 0 || bal != 1160 {
		t.Fatalf("after 1860 more: debt %d balance %d, want 0 and 1160", debt, bal)
	}
	if n := e.count(t, `SELECT -sum(amount_minor) FROM ad_credit_entry WHERE account_id = $1 AND kind = 'debt_paid'`, d.AccountID); n != 1000 {
		t.Fatalf("%d paid off the debt, want 1000", n)
	}
	// What paid the debt is Apple's refund, not credit: the campaign's ledger shows it leaving the credit account.
	if got := e.ledgerSum(t, later.id, "ad_refund"); got != 700 {
		t.Fatalf("refund account of the campaign that paid %d, want 700", got)
	}
	if r := e.call(t, d, "POST", "/ads/campaigns/"+c.waiting+"/pay", nil, iapStore, "app_store"); r.Status != 200 {
		t.Fatalf("a purchase with the debt paid: %d %s", r.Status, r.Raw)
	}
	if n := e.count(t, `SELECT count(*) FROM ad_credit WHERE balance_minor < 0`) + e.count(t, `SELECT count(*) FROM ad_credit_debt WHERE owed_minor < 0`); n != 0 {
		t.Fatalf("a balance or a debt went negative")
	}
}
