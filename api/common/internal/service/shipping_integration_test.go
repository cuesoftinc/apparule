package service_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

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
	fake := shipping.NewFake(shipSecret)
	e.s.Shipping = fake
	r := newOrderRig(t, e, tag)
	r.in.Delivery = &model.Delivery{RecipientName: "Sam Reed", Phone: "+1 415 555 0100", Line1: "1 Market St", City: "San Francisco", State: "CA", PostalCode: "94107", Country: "US"}
	r.in.Fabric, r.in.Colour = "Aso Oke", "Rose"
	order, err := e.s.CreateRequest(context.Background(), r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Quote(context.Background(), r.designer, order.ID, 70_000, time.Now().AddDate(0, 0, 14).Format("2006-01-02")); err != nil {
		t.Fatal(err)
	}
	return e, &shipRig{orderRig: r, fake: fake, order: order, stub: stub}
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
	if sh == nil || len(sh.Rates) != 2 || !sh.International || sh.Currency != "NGN" {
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
	total := 70_000 + rate.AmountCents
	if c := paid.Checkout; c.AmountCents != total || c.ShippingCents != rate.AmountCents {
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
	if ship["amount"] != float64(rate.AmountCents) || pay["amount"] != float64(total) {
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
	if got, err := e.s.VerifyPayment(context.Background(), r.customer, r.order.ID, ref); err != nil || got != "verification_started" {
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
		"amount": map[string]any{"amount": total, "currency": "NGN"}, "fee": map[string]any{"amount": fee, "currency": "NGN"},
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
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "shipping_unavailable" {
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
	if got.Status != "delivered" || got.Shipping.Status != shipping.StatusDelivered || len(got.Shipping.Events) != 2 {
		t.Fatalf("delivered: %s %+v", got.Status, got.Shipping)
	}

	// The delivery that feeds the payout names the shipping so commerce keeps it out of the designer's share.
	var delivered map[string]any
	for _, m := range e.outbox(t, kafka.EventOrdersTransition) {
		if m["to"] == "delivered" {
			delivered = m
		}
	}
	ship, _ := delivered["shipping"].(map[string]any)
	if delivered["actor"] != "system" || ship == nil || ship["amount"] != float64(got.Payment.ShippingCents) || got.Payment.ShippingCents == 0 {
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
	if got, _ := e.s.Order(ctx, r.customer, id); got.Status != "delivered" {
		t.Fatalf("polling did not deliver: %s", got.Status)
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
	if got, err := e.s.VerifyPayment(ctx, r.customer, id, paid.Checkout.Reference); err != nil || got != "pending" {
		t.Fatalf("verify an expired session: %q %v", got, err)
	}
	if err := pick(0); err != nil {
		t.Fatalf("after the checkout expired: %v", err)
	}
	// Paying again takes the hold back, at the new rate.
	again, err := e.s.Pay(ctx, r.customer, id)
	if err != nil || again.Checkout.ShippingCents != q.Shipping.Rates[0].AmountCents {
		t.Fatalf("pay again: %v %+v", err, again.Checkout)
	}
	locked("a new checkout")

	// With no word from the provider the hold still ends on its own.
	real := e.s.Now
	e.s.Now = func() time.Time { return real().Add(31 * time.Minute) }
	if err := pick(1); err != nil {
		t.Fatalf("after the hold ran out: %v", err)
	}
	e.s.Now = real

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
			if err != nil || len(rep.Items) != 1 || rep.Items[0].Variance != delta || rep.Totals["NGN"] != delta {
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
