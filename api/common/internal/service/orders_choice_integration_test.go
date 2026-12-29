package service_test

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// orderRig is a verified designer with one priced look that lists fabrics and
// colours, and a shopper with a measurement session and a delivery address.
type orderRig struct {
	designer, customer *service.Principal
	post               string
	in                 service.RequestInput
}

func newOrderRig(t *testing.T, e *env, tag string) orderRig {
	t.Helper()
	ctx := context.Background()
	designer := e.signIn(t, "uid-"+tag+"-designer", tag+"-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Designer "+tag, ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-"+tag+"-customer", tag+"-customer@example.com")
	ready(e, t, customer)
	sess, err := e.s.CreateManualSession(ctx, customer, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 70}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	var post string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified' WHERE id = $1`, *designer.DesignerID); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days, base_price_cents, currency)
			VALUES ($1, 'Agbada set', 14, 65000, $2) RETURNING id`, *designer.DesignerID, testPayoutCurrency()).Scan(&post)
	})
	if _, err := e.s.SetTryOnGarment(ctx, designer, post, model.TryOnGarment{
		Title:   "Agbada set",
		Fabrics: []model.TryOnFabric{{ID: "f1", Name: "Aso Oke"}, {ID: "f2", Name: "Ankara"}},
		Colours: []model.TryOnColour{{ID: "c1", Name: "Indigo", Tone: "indigo"}, {ID: "c2", Name: "Rose", Tone: "rose"}},
	}); err != nil {
		t.Fatal(err)
	}
	var in service.RequestInput
	raw, _ := json.Marshal(map[string]any{"session_id": sess.ID, "delivery": map[string]string{
		"recipient_name": "Kiki", "phone": "+2348000000000", "line1": "1 Road", "city": "Lagos", "state": "Lagos", "country": "NG"}})
	_ = json.Unmarshal(raw, &in)
	return orderRig{designer: designer, customer: customer, post: post, in: in}
}

func TestRequestTakesOneOfTheLooksFabricsAndColours(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "choice")
	in := r.in
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, in); code(err) != "choice_invalid" {
		t.Fatalf("no fabric or colour on a look that lists them: %v", err)
	}
	in.Fabric, in.Colour = "Velvet", "Rose"
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, in); code(err) != "choice_invalid" {
		t.Fatalf("a fabric the look does not list: %v", err)
	}
	past := time.Now().AddDate(0, 0, -3).Format("2006-01-02")
	in.Fabric, in.TargetDate = "Aso Oke", &past
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, in); code(err) != "invalid_request" && err == nil {
		t.Fatalf("a date already gone: %v", err)
	}
	needed := time.Now().AddDate(0, 0, 30).Format("2006-01-02")
	in.TargetDate = &needed
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
	if err != nil {
		t.Fatal(err)
	}
	if order.Fabric != "Aso Oke" || order.Colour != "Rose" || order.TargetDate == nil || *order.TargetDate != needed {
		t.Fatalf("the order: fabric %q colour %q date %v", order.Fabric, order.Colour, order.TargetDate)
	}
	if len(order.Snapshot.Values.Measurements) != 2 {
		t.Fatalf("the measurements attached: %+v", order.Snapshot.Values)
	}
	for _, v := range order.Snapshot.Values.Measurements {
		if v.Source != "manual_correction" {
			t.Fatalf("a typed value is filed as read from photos: %+v", v)
		}
	}
}

func TestOrderThreadOpensWithTheChoiceAndMeasurements(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "thread")
	in := r.in
	needed := time.Now().AddDate(0, 0, 21).Format("2006-01-02")
	in.Fabric, in.Colour, in.TargetDate = "Ankara", "Indigo", &needed
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
	if err != nil {
		t.Fatal(err)
	}
	for _, who := range []*service.Principal{r.customer, r.designer} {
		got, err := e.s.Messages(ctx, who, order.ID, service.Paging{Limit: 20}, false)
		if err != nil {
			t.Fatal(err)
		}
		raw, _ := json.Marshal(got)
		var list struct {
			Items []model.ThreadMessage `json:"items"`
		}
		_ = json.Unmarshal(raw, &list)
		if len(list.Items) != 1 {
			t.Fatalf("%d messages in a new thread: %s", len(list.Items), raw)
		}
		for _, want := range []string{"Fabric: Ankara.", "Colour: Indigo.", "Needed by " + needed, "measurements (2,", "attached"} {
			if !strings.Contains(list.Items[0].Body, want) {
				t.Fatalf("opening message %q lacks %q", list.Items[0].Body, want)
			}
		}
	}
}

// The whole order, the way a shopper meets it: request with a choice, the
// designer prices it in the thread, the shopper pays through hosted checkout
// with the provider's test card, the charge settles, and the order runs to
// delivered.
func TestOrderRunsFromRequestToDelivered(t *testing.T) {
	e, stub := stripeOrders(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "e2e")
	in := r.in
	needed := time.Now().AddDate(0, 0, 21).Format("2006-01-02")
	in.Fabric, in.Colour, in.TargetDate = "Ankara", "Indigo", &needed
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
	if err != nil {
		t.Fatal(err)
	}
	if order.Status != "requested" {
		t.Fatalf("status %q", order.Status)
	}
	if _, err := e.s.Quote(ctx, r.designer, order.ID, 70_000, time.Now().AddDate(0, 0, 14).Format("2006-01-02"), ""); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, order.ID)
	if err != nil || paid.Checkout == nil || paid.Checkout.AmountCents != 70_000 || paid.Checkout.Currency != "USD" {
		t.Fatalf("pay: %v %+v", err, paid)
	}
	ref := paid.Checkout.Reference
	stub.pay(ref) // the provider's test card goes through on its hosted page
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, ref)
		return err
	})
	if got, err := e.s.VerifyPayment(ctx, r.customer, order.ID, ref, false); err != nil || got != "verification_started" {
		t.Fatalf("verify: %q %v", got, err)
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 {
		t.Fatalf("%d provider events", len(events))
	}
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": order.ID,
		"provider_event_id": events[0]["provider_event_id"], "reference": ref, "provider_ref": "pi_" + ref,
		"amount": map[string]any{"amount": 70_000, "currency": "USD"}, "fee": map[string]any{"amount": 7_000, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": 70_000}, {"account": "customer_funds", "amount": -70_000}}}, e.s.OnPaymentOutcome)
	for _, step := range []string{"in_progress", "shipped"} {
		if _, err := e.s.SetStatus(ctx, r.designer, order.ID, step, nil, nil); err != nil {
			t.Fatal(step, err)
		}
	}
	done, err := e.s.ConfirmDelivery(ctx, r.customer, order.ID)
	if err != nil || done.Status != "delivered" {
		t.Fatalf("delivery: %v %+v", err, done)
	}
	if !strings.Contains(fmt.Sprint(done.Events), "delivered") {
		t.Fatalf("timeline: %+v", done.Events)
	}
}

// The same order through Paystack: hosted page from initialize, the test card
// pays on it, the verify call and the signed webhook reach commerce once each.
func TestOrderRunsThroughPaystackToDelivered(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	stub := newProviderStub()
	paid := map[string]bool{}
	var mu sync.Mutex
	stub.verify = func(r *http.Request) (*http.Response, error) {
		ref := strings.TrimPrefix(r.URL.EscapedPath(), "/transaction/verify/")
		mu.Lock()
		ok := paid[ref]
		mu.Unlock()
		status := "abandoned"
		if ok {
			status = "success"
		}
		return respond(r, 200, fmt.Sprintf(`{"status":true,"data":{"id":4242,"status":%q,"reference":%q,"amount":70000,"currency":"NGN","domain":"test"}}`, status, ref))
	}
	e.s.PaystackHTTPClient = &http.Client{Transport: stub}
	e.s.PaystackBaseURL = "https://api.paystack.test"
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	r := newOrderRig(t, e, "pstack")
	in := r.in
	needed := time.Now().AddDate(0, 0, 21).Format("2006-01-02")
	in.Fabric, in.Colour, in.TargetDate = "Aso Oke", "Rose", &needed
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Quote(ctx, r.designer, order.ID, 70_000, time.Now().AddDate(0, 0, 14).Format("2006-01-02"), ""); err != nil {
		t.Fatal(err)
	}
	got, err := e.s.Pay(ctx, r.customer, order.ID)
	if err != nil || got.Checkout == nil {
		t.Fatalf("pay: %v %+v", err, got)
	}
	c := got.Checkout
	if c.Provider != "paystack" || c.Currency != "NGN" || c.AmountCents != 70_000 || c.PublicKey == "" || !strings.HasPrefix(c.URL, "https://checkout.paystack.test/") {
		t.Fatalf("the checkout: %+v", c)
	}
	if st, err := e.s.VerifyPayment(ctx, r.customer, order.ID, c.Reference, false); err != nil || st != "pending" {
		t.Fatalf("verify before the card is used: %q %v", st, err)
	}
	mu.Lock()
	paid[c.Reference] = true // the published test card is accepted on the hosted page
	mu.Unlock()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, c.Reference)
		return err
	})
	if st, err := e.s.VerifyPayment(ctx, r.customer, order.ID, c.Reference, false); err != nil || st != "verification_started" {
		t.Fatalf("verify after: %q %v", st, err)
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "paystack" {
		t.Fatalf("provider events: %v", events)
	}
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": order.ID,
		"provider_event_id": events[0]["provider_event_id"], "reference": c.Reference, "provider_ref": "4242",
		"amount": map[string]any{"amount": 70_000, "currency": "NGN"}, "fee": map[string]any{"amount": 7_000, "currency": "NGN"},
		"ledger": []map[string]any{{"account": "escrow", "amount": 70_000}, {"account": "customer_funds", "amount": -70_000}}}, e.s.OnPaymentOutcome)
	for _, step := range []string{"in_progress", "shipped"} {
		if _, err := e.s.SetStatus(ctx, r.designer, order.ID, step, nil, nil); err != nil {
			t.Fatal(step, err)
		}
	}
	done, err := e.s.ConfirmDelivery(ctx, r.customer, order.ID)
	if err != nil || done.Status != "delivered" || done.Payment == nil || done.Payment.Provider != "paystack" {
		t.Fatalf("delivery: %v %+v", err, done)
	}
}
