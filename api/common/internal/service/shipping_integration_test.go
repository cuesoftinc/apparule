package service_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

const shipSecret = "ship-whsec"

type shipRig struct {
	orderRig
	fake  *shipping.Fake
	order *model.Order
	stub  *providerStub
}

func lagosAddress() shipping.Address {
	return shipping.Address{Name: "Ife Studio", Phone: "+234 803 111 2222", Line1: "5 Marina", City: "Lagos", State: "Lagos", PostalCode: "100001", Country: "NG"}
}

// newShipRig is an order to a shopper in the US, quoted at 70 000, with the
// fake carrier on.
func newShipRig(t *testing.T, tag string) (*env, *shipRig) {
	t.Helper()
	e, stub := stripeOrders(t)
	return e, shipRigOn(t, e, stub, tag)
}

func shipRigOn(t *testing.T, e *env, stub *providerStub, tag string) *shipRig {
	t.Helper()
	return shipRigTo(t, e, stub, tag, model.Delivery{RecipientName: "Sam Reed", Phone: "+1 415 555 0100", Line1: "1 Market St", City: "San Francisco", State: "CA", PostalCode: "94107", Country: "US"})
}

// shipRigTo is shipRigOn with the shopper's delivery address given.
func shipRigTo(t *testing.T, e *env, stub *providerStub, tag string, delivery model.Delivery) *shipRig {
	t.Helper()
	fake := shipping.NewFake(shipSecret)
	e.s.Shipping = fake
	r := newOrderRig(t, e, tag)
	r.in.Delivery = &delivery
	r.in.Fabric, r.in.Colour = "Aso Oke", "Rose"
	order, err := e.s.CreateRequest(context.Background(), r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Quote(context.Background(), r.designer, order.ID, 70_000, time.Now().AddDate(0, 0, 14).Format("2006-01-02"), ""); err != nil {
		t.Fatal(err)
	}
	return &shipRig{orderRig: r, fake: fake, order: order, stub: stub}
}

func TestShippingQuoteChooseAndPayAddsShippingToTheCharge(t *testing.T) {
	e, r := newShipRig(t, "shipq")
	ctx := context.Background()
	id := r.order.ID

	if _, err := e.s.Pay(ctx, r.customer, id); code(err) != "shipping_required" {
		t.Fatalf("paying without a shipping choice: %v", err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.customer, id); code(err) != "ship_from_missing" {
		t.Fatalf("no pickup address yet: %v", err)
	}
	if _, err := e.s.SetShipFrom(ctx, r.designer, shipping.Address{Name: "x", Country: "NG"}); code(err) != "address_invalid" {
		t.Fatalf("a bad pickup address: %v", err)
	}
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.designer, id); err == nil {
		t.Fatal("only the shopper asks for quotes")
	}

	quoted, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	sh := quoted.Shipping
	if sh == nil || len(sh.Rates) != 2 || !sh.International || sh.Currency != "USD" {
		t.Fatalf("the quote: %+v", sh)
	}
	if sh.DutiesPayer != shipping.DutiesBuyerPay || !strings.Contains(sh.DutiesNote, "not in this price") {
		t.Fatalf("duties: %q %q", sh.DutiesPayer, sh.DutiesNote)
	}
	if len(sh.Customs) != 1 || sh.Customs[0].HSCode != "621139" || sh.Customs[0].DeclaredCents != 70_000 || sh.Customs[0].OriginCountry != "NG" {
		t.Fatalf("customs: %+v", sh.Customs)
	}
	if sh.ShipFrom.Line1 != "" || sh.ShipFrom.City != "Lagos" {
		t.Fatalf("the shopper sees only the pickup city: %+v", sh.ShipFrom)
	}

	if _, err := e.s.SelectShipping(ctx, r.customer, id, "nope"); err == nil {
		t.Fatal("an unknown rate was accepted")
	}
	rate := sh.Rates[1]
	if _, err := e.s.SelectShipping(ctx, r.customer, id, rate.ID); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	total := 70_000 + rate.Total()
	if c := paid.Checkout; c.AmountCents != total || c.ShippingCents != rate.Total() || c.InsuranceCents != rate.InsuranceCents {
		t.Fatalf("checkout %+v want %d", c, total)
	}

	// Once checkout has started the rate is fixed: the shopper can neither pick another nor ask again.
	if _, err := e.s.SelectShipping(ctx, r.customer, id, sh.Rates[0].ID); code(err) != "payment_in_progress" {
		t.Fatalf("changing the rate mid-payment: %v", err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.customer, id); code(err) != "payment_in_progress" {
		t.Fatalf("re-quoting mid-payment: %v", err)
	}

	// commerce is told what the checkout was started with, and which part is shipping.
	ref := paid.Checkout.Reference
	r.stubPay(t, e, ref)
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 {
		t.Fatalf("%d provider events", len(events))
	}
	order, _ := events[0]["order"].(map[string]any)
	ship, _ := order["shipping"].(map[string]any)
	pay, _ := order["payment"].(map[string]any)
	if ship["amount"] != float64(rate.Total()) || pay["amount"] != float64(total) {
		t.Fatalf("order handed to commerce: %v", order)
	}
}

// stubPay marks the Stripe session paid and verifies, the way the client's return does.
func (r *shipRig) stubPay(t *testing.T, e *env, ref string) {
	t.Helper()
	r.stub.pay(ref)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, ref)
		return err
	})
	if got, err := e.s.VerifyPayment(context.Background(), r.customer, r.order.ID, ref, false); err != nil || got != "verification_started" {
		t.Fatalf("verify: %q %v", got, err)
	}
}

func settleShipped(t *testing.T, e *env, r *shipRig, rate shipping.Rate) {
	t.Helper()
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[1].ID); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	ref := paid.Checkout.Reference
	total := paid.Checkout.AmountCents
	r.stubPay(t, e, ref)
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	fee := (total - paid.Checkout.ShippingCents) / 10
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": id,
		"provider_event_id": events[0]["provider_event_id"], "reference": ref, "provider_ref": "pi_" + ref,
		"amount": map[string]any{"amount": total, "currency": "USD"}, "fee": map[string]any{"amount": fee, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": total}, {"account": "customer_funds", "amount": -total}}}, e.s.OnPaymentOutcome)
	if _, err := e.s.SetStatus(ctx, r.designer, id, "in_progress", nil, nil); err != nil {
		t.Fatal(err)
	}
}

func TestLabelIsBoughtWhenTheDesignerShipsAndTrackingDeliversTheOrder(t *testing.T) {
	e, r := newShipRig(t, "shipl")
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{})

	// A carrier that refuses the label leaves the order in progress.
	r.fake.FailLabel = errors.New("carrier down")
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "label_unavailable" {
		t.Fatalf("label failure: %v", err)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "in_progress" {
		t.Fatalf("status after a failed label: %s", got.Status)
	}
	r.fake.FailLabel = nil
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, &shipping.Parcel{GarmentType: "agbada", WeightG: 1800, LengthCM: 50, WidthCM: 40, HeightCM: 12}); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	theirs, _ := e.s.Order(ctx, r.customer, id)
	if mine.Status != "shipped" || mine.Tracking == nil || mine.Shipping.TrackingNumber == nil || *mine.Tracking != *mine.Shipping.TrackingNumber {
		t.Fatalf("tracking on the order: %+v", mine)
	}
	if mine.Shipping.LabelURL == nil || theirs.Shipping.LabelURL != nil || mine.Shipping.Parcel.WeightG != 1800 || mine.Shipping.Status != shipping.StatusLabelCreated {
		t.Fatalf("label: designer %+v shopper %+v", mine.Shipping, theirs.Shipping)
	}
	tn := *mine.Tracking

	// Delivered by tracking is refused while the signature is wrong, and a delivery-less event does not deliver.
	body := func(events string) []byte {
		return []byte(`{"tracking_number":"` + tn + `","events":[` + events + `]}`)
	}
	transit := body(`{"id":"e1","status":"in_transit","description":"Left Lagos","location":"Lagos, NG","occurred_at":"2026-12-10T08:00:00Z"}`)
	if err := e.s.ReceiveShippingWebhook(ctx, transit, "bad"); !errors.Is(err, service.ErrBadSignature) {
		t.Fatalf("bad signature: %v", err)
	}
	for range 2 { // a replay stores nothing twice
		if err := e.s.ReceiveShippingWebhook(ctx, transit, shipping.Sign(shipSecret, transit)); err != nil {
			t.Fatal(err)
		}
	}
	got, _ := e.s.Order(ctx, r.customer, id)
	if got.Status != "shipped" || got.Shipping.Status != shipping.StatusInTransit || len(got.Shipping.Events) != 1 {
		t.Fatalf("in transit: %s %+v", got.Status, got.Shipping)
	}

	done := body(`{"id":"e2","status":"delivered","description":"Delivered, signed Reed","location":"San Francisco, US","occurred_at":"2026-12-12T15:00:00Z"}`)
	if err := e.s.ReceiveShippingWebhook(ctx, done, shipping.Sign(shipSecret, done)); err != nil {
		t.Fatal(err)
	}
	got, _ = e.s.Order(ctx, r.customer, id)
	// The carrier's delivery starts the auto-release clock; the payment stays held and the order shipped.
	if got.Status != "shipped" || got.Shipping.Status != shipping.StatusDelivered || len(got.Shipping.Events) != 2 {
		t.Fatalf("delivered by the carrier: %s %+v", got.Status, got.Shipping)
	}
	arrived := time.Date(2026, 12, 12, 15, 0, 0, 0, time.UTC)
	if got.AutoReleaseAt == nil || !got.AutoReleaseAt.Equal(arrived.Add(service.AutoReleaseAfter)) || got.Payment.State != "held" {
		t.Fatalf("the clock starts at the carrier's delivery: %v, payment %+v", got.AutoReleaseAt, got.Payment)
	}
	// The shopper confirms; the delivery that feeds the payout names the shipping so commerce keeps it out of the designer's share.
	if done, err := e.s.ConfirmDelivery(ctx, r.customer, id); err != nil || done.Status != "delivered" {
		t.Fatalf("confirm: %v", err)
	}
	var delivered map[string]any
	for _, m := range e.outbox(t, kafka.EventOrdersTransition) {
		if m["to"] == "delivered" {
			delivered = m
		}
	}
	ship, _ := delivered["shipping"].(map[string]any)
	if ship == nil || ship["amount"] != float64(got.Payment.ShippingCents) || got.Payment.ShippingCents == 0 {
		t.Fatalf("the delivered transition: %v", delivered)
	}
	// The designer's pending earnings leave shipping out.
	earn, err := e.s.Earnings(ctx, r.designer)
	if err != nil || earn.PendingCents != 70_000-7_000 {
		t.Fatalf("earnings %+v %v", earn, err)
	}
	// A late event after delivery never moves it back.
	late := body(`{"id":"e3","status":"in_transit","description":"Scan","location":"","occurred_at":"2026-12-13T00:00:00Z"}`)
	if err := e.s.ReceiveShippingWebhook(ctx, late, shipping.Sign(shipSecret, late)); err != nil {
		t.Fatal(err)
	}
	if again, _ := e.s.Order(ctx, r.customer, id); again.Shipping.Status != shipping.StatusDelivered {
		t.Fatalf("moved back: %s", again.Shipping.Status)
	}
}

func TestPollingBackstopsAMissedWebhook(t *testing.T) {
	e, r := newShipRig(t, "shipp")
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	r.fake.Push(*mine.Tracking, shipping.Event{Key: "p1", Status: shipping.StatusDelivered, Description: "Delivered", OccurredAt: time.Now().UTC()})
	if err := e.s.ShippingPoll(ctx); err != nil { // fresh shipments are left alone for 20 minutes
		t.Fatal(err)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "shipped" {
		t.Fatalf("polled too soon: %s", got.Status)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET updated_at = now() - interval '1 hour'`)
		return err
	})
	if err := e.s.ShippingPoll(ctx); err != nil {
		t.Fatal(err)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "shipped" || got.AutoReleaseAt == nil || got.Shipping.Status != shipping.StatusDelivered {
		t.Fatalf("polling did not record the delivery: %s %v", got.Status, got.AutoReleaseAt)
	}
}

func TestShippingChoiceExpiresAndAddressIsChecked(t *testing.T) {
	e, r := newShipRig(t, "ships")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[0].ID); err != nil {
		t.Fatal(err)
	}
	real := e.s.Now
	e.s.Now = func() time.Time { return real().Add(48 * time.Hour) }
	if _, err := e.s.Pay(ctx, r.customer, id); code(err) != "shipping_expired" {
		t.Fatalf("a day-old price: %v", err)
	}
	if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[0].ID); code(err) != "shipping_expired" {
		t.Fatalf("selecting an expired rate: %v", err)
	}
	e.s.Now = real

	// A new address drops the chosen rate; a postcode of the wrong shape is refused with its field.
	bad := model.Delivery{RecipientName: "Sam", Phone: "+14155550100", Line1: "1 Market St", City: "SF", State: "CA", PostalCode: "9410", Country: "US"}
	_, err = e.s.UpdateDelivery(ctx, r.customer, id, bad)
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "address_invalid" {
		t.Fatalf("bad postcode: %v", err)
	}
	raw, _ := json.Marshal(apiErr.Details)
	if !strings.Contains(string(raw), "postal_code") {
		t.Fatalf("the error names the field: %s", raw)
	}
	bad.PostalCode = "94107"
	moved, err := e.s.UpdateDelivery(ctx, r.customer, id, bad)
	if err != nil || moved.Shipping != nil {
		t.Fatalf("an address change drops the quote: %v %+v", err, moved.Shipping)
	}
	// New orders are checked at creation.
	in := r.in
	in.Delivery = &model.Delivery{RecipientName: "Sam", Phone: "+14155550100", Line1: "1 Market St", City: "SF", State: "CA", PostalCode: "", Country: "US"}
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, in); code(err) != "address_invalid" {
		t.Fatalf("a US address with no postcode: %v", err)
	}
}

func TestShippingIsOffWithoutACarrier(t *testing.T) {
	e := setup(t)
	r := newOrderRig(t, e, "shipoff")
	order, err := e.s.CreateRequest(context.Background(), r.customer, r.post, func() service.RequestInput { in := r.in; in.Fabric, in.Colour = "Aso Oke", "Rose"; return in }())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ShippingQuotes(context.Background(), r.customer, order.ID); code(err) != "shipping_unavailable" {
		t.Fatalf("quotes with no carrier: %v", err)
	}
}

func TestNoLabelIsBoughtForARateOtherThanTheOnePaid(t *testing.T) {
	e, r := newShipRig(t, "shipm")
	ctx := context.Background()
	settleShipped(t, e, r, shipping.Rate{})
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET selected = jsonb_set(selected, '{amount_cents}', '1')`)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, r.order.ID, "shipped", nil, nil); code(err) != "shipping_mismatch" {
		t.Fatalf("a label for an unpaid rate: %v", err)
	}
	if got, _ := e.s.Order(ctx, r.customer, r.order.ID); got.Status != "in_progress" {
		t.Fatalf("status: %s", got.Status)
	}
}

func TestAbandonedCheckoutReleasesTheRateAndAddress(t *testing.T) {
	e, r := newShipRig(t, "shipa")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	pick := func(i int) error {
		_, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[i].ID)
		return err
	}
	locked := func(why string) {
		t.Helper()
		if err := pick(0); code(err) != "payment_in_progress" {
			t.Fatalf("%s: rate change %v", why, err)
		}
		if _, err := e.s.UpdateDelivery(ctx, r.customer, id, *r.in.Delivery); code(err) != "payment_in_progress" {
			t.Fatalf("%s: address change %v", why, err)
		}
	}
	if err := pick(1); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	locked("a live checkout")

	// The provider reports the checkout expired: the hold is released.
	r.stub.expire(paid.Checkout.Reference)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, paid.Checkout.Reference)
		return err
	})
	if got, err := e.s.VerifyPayment(ctx, r.customer, id, paid.Checkout.Reference, false); err != nil || got != "pending" {
		t.Fatalf("verify an expired session: %q %v", got, err)
	}
	if err := pick(0); err != nil {
		t.Fatalf("after the checkout expired: %v", err)
	}
	// Paying again takes the hold back, at the new rate.
	again, err := e.s.Pay(ctx, r.customer, id)
	if err != nil || again.Checkout.ShippingCents != q.Shipping.Rates[0].Total() {
		t.Fatalf("pay again: %v %+v", err, again.Checkout)
	}
	locked("a new checkout")

	// With no word from the provider the hold still ends on its own, but the
	// old checkout stays payable: its reference is rotated so a late charge
	// on it no longer settles the order.
	oldRef := again.Checkout.Reference
	real := e.s.Now
	e.s.Now = func() time.Time { return real().Add(31 * time.Minute) }
	if err := pick(1); err != nil {
		t.Fatalf("after the hold ran out: %v", err)
	}
	e.s.Now = real
	var current string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT reference FROM payment WHERE request_id = $1`, id).Scan(&current)
	})
	if current == oldRef {
		t.Fatal("the old checkout's reference was kept after its hold was released")
	}
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": id,
		"reference": oldRef, "provider_ref": "pi_late",
		"amount": map[string]any{"amount": again.Checkout.AmountCents, "currency": "USD"}, "fee": map[string]any{"amount": 1, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": again.Checkout.AmountCents}, {"account": "customer_funds", "amount": -again.Checkout.AmountCents}}}, e.s.OnPaymentOutcome)
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "quoted" {
		t.Fatalf("a late charge on the old checkout paid the order: %s", got.Status)
	}
	var flagged int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND attention = 'refund_needed'`, id).Scan(&flagged)
	})
	if flagged != 1 {
		t.Fatalf("the late charge goes to a human to refund: %d flagged", flagged)
	}

	// A Stripe expiry event for the current checkout releases it too.
	third, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	locked("the third checkout")
	body := []byte(fmt.Sprintf(`{"id":"evt_x","type":"checkout.session.expired","data":{"object":{"id":"cs_x","status":"expired","payment_status":"unpaid","client_reference_id":%q}}}`, third.Checkout.Reference))
	if err := e.s.ReceiveStripeWebhook(ctx, body, stripeSignature(body, stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if err := pick(0); err != nil {
		t.Fatalf("after the expiry event: %v", err)
	}
	// A superseded reference expiring never releases the current one.
	cur, _ := e.s.Pay(ctx, r.customer, id)
	stale := []byte(fmt.Sprintf(`{"id":"evt_y","type":"checkout.session.expired","data":{"object":{"id":"cs_y","status":"expired","payment_status":"unpaid","client_reference_id":%q}}}`, third.Checkout.Reference))
	if err := e.s.ReceiveStripeWebhook(ctx, stale, stripeSignature(stale, stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if cur.Checkout.Reference == third.Checkout.Reference {
		t.Fatal("a new checkout gets a new reference")
	}
	locked("an old checkout expiring")
}

func TestLabelCostDifferenceIsBookedAndReported(t *testing.T) {
	for name, delta := range map[string]int64{"dearer": 5_000_000, "cheaper": -1_000_000} {
		t.Run(name, func(t *testing.T) {
			e, r := newShipRig(t, "shipv"+name)
			ctx := context.Background()
			r.fake.LabelCostDelta = delta
			settleShipped(t, e, r, shipping.Rate{})
			if _, err := e.s.SetStatus(ctx, r.designer, r.order.ID, "shipped", nil, nil); err != nil {
				t.Fatal(err)
			}
			var payable, variance, entries int64
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT coalesce(sum(amount) FILTER (WHERE account = 'shipping_payable'), 0),
					coalesce(sum(amount) FILTER (WHERE account = 'shipping_variance'), 0), count(*)
					FROM ledger_entry WHERE request_id = $1 AND account IN ('shipping_payable', 'shipping_variance')`, r.order.ID).Scan(&payable, &variance, &entries)
			})
			if payable != delta || variance != -delta || entries != 2 {
				t.Fatalf("ledger: payable %d variance %d entries %d, want %d", payable, variance, entries, delta)
			}
			staff := staffOf(t, e)
			rep, err := e.s.ShippingVariance(ctx, staff, time.Time{}, time.Time{})
			if err != nil || len(rep.Items) != 1 || rep.Items[0].Variance != delta || rep.Totals["USD"] != delta {
				t.Fatalf("report: %+v %v", rep, err)
			}
			if _, err := e.s.ShippingVariance(ctx, r.designer, time.Time{}, time.Time{}); code(err) != "forbidden" {
				t.Fatalf("a designer reads staff reporting: %v", err)
			}
		})
	}
}

func TestNoVarianceWhenTheLabelCostsTheRatePaid(t *testing.T) {
	e, r := newShipRig(t, "shipn")
	ctx := context.Background()
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, r.order.ID, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	rep, err := e.s.ShippingVariance(ctx, staffOf(t, e), time.Time{}, time.Time{})
	if err != nil || len(rep.Items) != 0 || len(rep.Totals) != 0 {
		t.Fatalf("report: %+v %v", rep, err)
	}
}

// A charge settles only while the order still reads as it did when the
// checkout started: price, shipping, rate and address.
func TestChargeThatNoLongerFitsTheOrderIsFlaggedForRefund(t *testing.T) {
	cases := map[string]func(t *testing.T, e *env, id string){
		"the address changed since checkout": func(t *testing.T, e *env, id string) {
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				_, err := tx.Exec(ctx, `UPDATE request SET delivery = jsonb_set(delivery, '{line1}', '"9 Elsewhere Rd"') WHERE id = $1`, id)
				return err
			})
		},
		"the quote changed since checkout": func(t *testing.T, e *env, id string) {
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				_, err := tx.Exec(ctx, `UPDATE request SET quote_cents = quote_cents + 1000 WHERE id = $1`, id)
				return err
			})
		},
		"the rate changed since checkout": func(t *testing.T, e *env, id string) {
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				_, err := tx.Exec(ctx, `UPDATE shipment SET selected = jsonb_set(selected, '{amount_cents}', '1') WHERE request_id = $1`, id)
				return err
			})
		},
	}
	for name, change := range cases {
		t.Run(name, func(t *testing.T) {
			e, r := newShipRig(t, "shipd"+strings.ReplaceAll(name[:9], " ", ""))
			ctx := context.Background()
			id := r.order.ID
			if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
				t.Fatal(err)
			}
			q, err := e.s.ShippingQuotes(ctx, r.customer, id)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[1].ID); err != nil {
				t.Fatal(err)
			}
			paid, err := e.s.Pay(ctx, r.customer, id)
			if err != nil {
				t.Fatal(err)
			}
			change(t, e, id)
			total := paid.Checkout.AmountCents
			e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": id,
				"reference": paid.Checkout.Reference, "provider_ref": "pi_x",
				"amount": map[string]any{"amount": total, "currency": "USD"}, "fee": map[string]any{"amount": 1, "currency": "USD"},
				"ledger": []map[string]any{{"account": "escrow", "amount": total}, {"account": "customer_funds", "amount": -total}}}, e.s.OnPaymentOutcome)
			got, _ := e.s.Order(ctx, r.customer, id)
			var flagged int
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND attention = 'refund_needed'`, id).Scan(&flagged)
			})
			if got.Status != "quoted" || flagged != 1 {
				t.Fatalf("%s: status %s, flagged %d", name, got.Status, flagged)
			}
		})
	}
}

func TestChargeOfAnotherAmountIsFlaggedForRefund(t *testing.T) {
	e, r := newShipRig(t, "shipamt")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, _ := e.s.ShippingQuotes(ctx, r.customer, id)
	if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[1].ID); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	short := paid.Checkout.AmountCents - paid.Checkout.ShippingCents // the goods only
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": id,
		"reference": paid.Checkout.Reference, "provider_ref": "pi_y",
		"amount": map[string]any{"amount": short, "currency": "USD"}, "fee": map[string]any{"amount": 1, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": short}, {"account": "customer_funds", "amount": -short}}}, e.s.OnPaymentOutcome)
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "quoted" {
		t.Fatalf("a charge short of the shipping paid the order: %s", got.Status)
	}
}

// Deleting the shopper or the designer removes the addresses a kept order's
// shipment held, and the carrier's tracking of it.
func TestDeletingAnAccountScrubsTheShipmentsOfItsKeptOrders(t *testing.T) {
	for _, who := range []string{"shopper", "designer"} {
		t.Run(who, func(t *testing.T) {
			se := signinSetup(t)
			testPayoutCountry = "US" // only Stripe is configured here: dollar designers
			t.Cleanup(func() { testPayoutCountry = "NG" })
			stub := newProviderStub()
			se.s.StripeHTTPClient = &http.Client{Transport: stub}
			se.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_orders", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
			se.s.Config.Ads.PublicWebURL = "https://apparule.test"
			r := shipRigOn(t, se.env, stub, "shipdel"+who)
			ctx := context.Background()
			id := r.order.ID
			if _, err := se.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
				t.Fatal(err)
			}
			settleShipped(t, se.env, r, shipping.Rate{})
			if _, err := se.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
				t.Fatal(err)
			}
			mine, _ := se.s.Order(ctx, r.designer, id)
			tn := *mine.Tracking
			body := []byte(`{"tracking_number":"` + tn + `","events":[{"id":"e1","status":"in_transit","description":"Left","location":"Lagos","occurred_at":"2026-12-10T08:00:00Z"},{"id":"e2","status":"delivered","description":"Delivered","location":"SF","occurred_at":"2026-12-12T08:00:00Z"}]}`)
			if err := se.s.ReceiveShippingWebhook(ctx, body, shipping.Sign(shipSecret, body)); err != nil {
				t.Fatal(err)
			}
			if _, err := se.s.ConfirmDelivery(ctx, r.customer, id); err != nil {
				t.Fatal(err)
			}
			gone := r.customer
			if who == "designer" {
				gone = r.designer
			}
			if kept := se.one(t, `SELECT count(*) FROM shipment_label_intent WHERE request_id = $1`, id); kept != 1 {
				t.Fatalf("the purchase intent of the shipped order: %d rows", kept)
			}
			se.deleteAndAge(t, gone)
			if err := se.sweeper().Retention(ctx); err != nil {
				t.Fatal(err)
			}
			ship := se.text(t, `SELECT coalesce(ship_to->>'line1', '') || '|' || coalesce(ship_from->>'line1', '') || '|' || coalesce(tracking_number, '') || '|' || coalesce(label_url, '') FROM shipment WHERE request_id = $1`, id)
			events := se.one(t, `SELECT count(*) FROM shipment_event WHERE request_id = $1`, id)
			if kept := se.one(t, `SELECT count(*) FROM shipment_label_intent WHERE request_id = $1`, id); kept != 0 {
				t.Fatalf("the purge left %d purchase intents", kept)
			}
			switch who {
			case "shopper":
				if strings.Contains(ship, "1 Market St") || strings.Contains(ship, tn) || events != 0 {
					t.Fatalf("the shopper's address or tracking stayed: %q, %d events", ship, events)
				}
			case "designer":
				if strings.Contains(ship, "5 Marina") {
					t.Fatalf("the designer's pickup address stayed: %q", ship)
				}
			}
		})
	}
}

// R57 and R58: the shopper pays the carrier's rate exactly, and every parcel
// is insured at its declared value, the premium added to shipping at checkout.
func TestEveryParcelIsInsuredAtItsDeclaredValueAndTheRateCarriesNoMargin(t *testing.T) {
	e, r := newShipRig(t, "shipi")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	// The declared value is the customs total, 70 000 here; the fake insures at 1.5 %.
	for _, rate := range q.Shipping.Rates {
		if rate.InsuredCents != 70_000 || rate.InsuranceCents != 1_050 {
			t.Fatalf("%s: insured %d for %d", rate.Service, rate.InsuredCents, rate.InsuranceCents)
		}
	}
	// What the carrier quotes is what the shopper is charged: no margin on top.
	carrier, _ := r.fake.Quote(ctx, shipping.QuoteRequest{From: q.Shipping.ShipFrom, To: q.Shipping.ShipTo, Parcel: q.Shipping.Parcel, Currency: "USD", International: true, InsuredCents: 70_000})
	rate := q.Shipping.Rates[1]
	if rate.AmountCents != carrier[1].AmountCents || rate.InsuranceCents != carrier[1].InsuranceCents {
		t.Fatalf("a margin was added: %+v against the carrier's %+v", rate, carrier[1])
	}
	if _, err := e.s.SelectShipping(ctx, r.customer, id, rate.ID); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	c := paid.Checkout
	if c.ShippingCents != carrier[1].AmountCents+carrier[1].InsuranceCents || c.InsuranceCents != 1_050 || c.AmountCents != 70_000+c.ShippingCents {
		t.Fatalf("checkout %+v", c)
	}
	// Commerce is told the insurance inside the shipping.
	r.stubPay(t, e, c.Reference)
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	order, _ := events[0]["order"].(map[string]any)
	ins, _ := order["insurance"].(map[string]any)
	if ins["amount"] != float64(1_050) {
		t.Fatalf("order handed to commerce: %v", order)
	}
}

func TestACarrierThatCannotInsureAtTheDeclaredValueHasNoRate(t *testing.T) {
	e, r := newShipRig(t, "shipin")
	ctx := context.Background()
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	r.fake.InsuredAt = 1 // quotes cover 1 minor unit, not the declared value
	if _, err := e.s.ShippingQuotes(ctx, r.customer, r.order.ID); code(err) != "no_rates" {
		t.Fatalf("an under-insured rate was offered: %v", err)
	}
}

func TestChangingTheParcelOrTheDeclaredValueQuotesAgain(t *testing.T) {
	e, r := newShipRig(t, "shipre")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	q, _ := e.s.ShippingQuotes(ctx, r.customer, id)
	if _, err := e.s.SelectShipping(ctx, r.customer, id, q.Shipping.Rates[1].ID); err != nil {
		t.Fatal(err)
	}
	lines := []shipping.Item{{Description: "Aso Oke agbada set", HSCode: "621139", OriginCountry: "NG", Quantity: 1, DeclaredCents: 60_000}}
	got, err := e.s.SetShippingCustoms(ctx, r.designer, id, lines)
	if err != nil {
		t.Fatal(err)
	}
	if got.Shipping.Selected != nil || len(got.Shipping.Rates) != 0 {
		t.Fatalf("the old choice survived a change of declared value: %+v", got.Shipping)
	}
	if _, err := e.s.Pay(ctx, r.customer, id); code(err) != "shipping_required" {
		t.Fatalf("paying on a dropped quote: %v", err)
	}
	again, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	if rate := again.Shipping.Rates[1]; rate.InsuredCents != 60_000 || rate.InsuranceCents != 900 {
		t.Fatalf("insured at the new declared value: %+v", rate)
	}
	// A checkout in flight blocks the change.
	if _, err := e.s.SelectShipping(ctx, r.customer, id, again.Shipping.Rates[1].ID); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Pay(ctx, r.customer, id); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.SetShippingParcel(ctx, r.designer, id, shipping.Parcel{GarmentType: "dress", WeightG: 900, LengthCM: 40, WidthCM: 30, HeightCM: 8}); code(err) != "payment_in_progress" {
		t.Fatalf("a parcel change during checkout: %v", err)
	}
}

// A designer cannot make the shopper insure, or the platform carry a claim, for
// more than the order cost.
func TestDeclaredValueIsCappedAtTheOrdersPrice(t *testing.T) {
	e, r := newShipRig(t, "shipcap")
	ctx := context.Background()
	id := r.order.ID
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.customer, id); err != nil {
		t.Fatal(err)
	}
	line := func(cents int64, qty int) []shipping.Item {
		return []shipping.Item{{Description: "Aso Oke agbada set", HSCode: "621139", OriginCountry: "NG", Quantity: qty, DeclaredCents: cents}}
	}
	for name, items := range map[string][]shipping.Item{
		"one piece above the price": line(70_001, 1),
		"pieces that add up above":  line(40_000, 2),
		"an absurd value":           line(math.MaxInt64, 99),
	} {
		if _, err := e.s.SetShippingCustoms(ctx, r.designer, id, items); code(err) != "customs_invalid" {
			t.Fatalf("%s: %v", name, err)
		}
	}
	if _, err := e.s.SetShippingCustoms(ctx, r.designer, id, line(70_000, 1)); err != nil {
		t.Fatalf("a declaration equal to the price: %v", err)
	}

	// Whatever got into the stored declaration, the insured value never passes the price.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET customs = '[{"description":"x y z","hs_code":"621139","origin_country":"NG","quantity":99,"declared_cents":900000}]' WHERE request_id = $1`, id)
		return err
	})
	q, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	for _, rate := range q.Shipping.Rates {
		if rate.InsuredCents != 70_000 || rate.InsuranceCents != 1_050 {
			t.Fatalf("%s insured %d for %d: more than the price", rate.Service, rate.InsuredCents, rate.InsuranceCents)
		}
	}
	// An overflowing stored declaration falls back to the price too.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET customs = '[{"description":"x y z","hs_code":"621139","origin_country":"NG","quantity":99,"declared_cents":9223372036854775807}]' WHERE request_id = $1`, id)
		return err
	})
	q, err = e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	if q.Shipping.Rates[0].InsuredCents != 70_000 {
		t.Fatalf("an overflowing declaration insured %d", q.Shipping.Rates[0].InsuredCents)
	}
}

// A Paystack order's shipping reaches commerce on the webhook too, so the platform's fee is taken on the goods
// alone: the webhook settles from Paystack's verify answer, with the order shape the checkout started.
func TestPaystackWebhookHandsCommerceTheShippingPart(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := shipRigTo(t, e, nil, "shipps", model.Delivery{RecipientName: "Ada Obi", Phone: "+234 803 000 0000", Line1: "2 Broad St", City: "Lagos", State: "Lagos", PostalCode: "100001", Country: "NG"})
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	quoted, err := e.s.ShippingQuotes(ctx, r.customer, r.order.ID)
	if err != nil || quoted.Shipping == nil || len(quoted.Shipping.Rates) == 0 {
		t.Fatalf("quotes: %v %+v", err, quoted)
	}
	rate := quoted.Shipping.Rates[0]
	if _, err := e.s.SelectShipping(ctx, r.customer, r.order.ID, rate.ID); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, r.customer, r.order.ID)
	if err != nil {
		t.Fatal(err)
	}
	ref, total := paid.Checkout.Reference, paid.Checkout.AmountCents
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(req *http.Request) (*http.Response, error) {
		body := fmt.Sprintf(`{"status":true,"data":{"id":4099261001,"status":"success","reference":%q,"amount":%d,"currency":%q,"domain":"test"}}`, ref, total, paid.Checkout.Currency)
		return &http.Response{StatusCode: http.StatusOK, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: req}, nil
	})}
	event := []byte(fmt.Sprintf(`{"event":"charge.success","data":{"id":4099261001,"reference":%q,"status":"success","amount":%d,"currency":%q}}`, ref, total, paid.Checkout.Currency))
	if err := e.s.ReceiveWebhook(ctx, event, legacySign(event)); err != nil {
		t.Fatal(err)
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 {
		t.Fatalf("%d provider events", len(events))
	}
	order, _ := events[0]["order"].(map[string]any)
	ship, _ := order["shipping"].(map[string]any)
	if ship == nil || ship["amount"] != float64(rate.Total()) {
		t.Fatalf("order handed to commerce without its shipping part: %v", order)
	}
}
