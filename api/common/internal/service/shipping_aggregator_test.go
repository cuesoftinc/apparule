package service_test

import (
	"context"
	"errors"
	"net/http"
	"sync"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// aggregatorRig is a shipping rig whose carrier is a router over two adapters:
// beta first (the default one, covering Ghana, and failing every track), alpha
// second (covering Nigeria, where the designer ships from).
func aggregatorRig(t *testing.T, tag string) (*env, *shipRig, *shipping.Fake) {
	t.Helper()
	e, r := newShipRig(t, tag)
	r.fake.Alias, r.fake.Origins = "alpha", []string{"NG"}
	beta := shipping.NewFake(shipSecret)
	beta.Alias, beta.Origins, beta.FailTrack = "beta", []string{"GH"}, errors.New("beta cannot track other adapters' parcels")
	router, err := shipping.NewRouter(nil, beta, r.fake)
	if err != nil {
		t.Fatal(err)
	}
	e.s.Shipping = router
	return e, r, beta
}

func TestAShipmentIsBoughtTrackedAndPushedThroughTheAdapterThatQuotedIt(t *testing.T) {
	e, r, _ := aggregatorRig(t, "aggr")
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	var adapter, carrier, rateID string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT adapter, carrier, selected->>'id' FROM shipment WHERE request_id = $1`, id).Scan(&adapter, &carrier, &rateID)
	})
	if adapter != "alpha" || carrier != "alpha" || rateID[:6] != "alpha~" {
		t.Fatalf("stored adapter %q carrier %q rate %q", adapter, carrier, rateID)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	tn := *mine.Tracking

	// A push names its adapter and signs in that adapter's header; beta never signed this parcel.
	body := []byte(`{"tracking_number":"` + tn + `","events":[{"id":"w1","status":"in_transit","description":"Left Lagos","occurred_at":"2026-12-10T08:00:00Z"}]}`)
	h := http.Header{"X-Shipping-Signature": {shipping.Sign(shipSecret, body)}}
	if err := e.s.ReceiveShippingWebhookFor(ctx, "nope", body, h); !errors.Is(err, service.ErrBadSignature) {
		t.Fatalf("an unknown adapter: %v", err)
	}
	if err := e.s.ReceiveShippingWebhookFor(ctx, "alpha", body, h); err != nil {
		t.Fatal(err)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Shipping.Status != shipping.StatusInTransit {
		t.Fatalf("the push: %s", got.Shipping.Status)
	}

	// Polling reads through alpha, though beta is the default and fails every read.
	r.fake.Push(tn, shipping.Event{Key: "p1", Status: shipping.StatusDelivered, Description: "Delivered", OccurredAt: e.s.Now().UTC()})
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET updated_at = now() - interval '1 hour'`)
		return err
	})
	if err := e.s.ShippingPoll(ctx); err != nil {
		t.Fatal(err)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Shipping.Status != shipping.StatusDelivered || got.AutoReleaseAt == nil {
		t.Fatalf("the poll read through the wrong adapter: %s %v", got.Shipping.Status, got.AutoReleaseAt)
	}
}

func TestAnOriginNoAdapterCoversHasNoRates(t *testing.T) {
	e, r, _ := aggregatorRig(t, "aggn")
	ctx := context.Background()
	r.fake.Origins = []string{"KE"} // the designer ships from Lagos
	if _, err := e.s.SetShipFrom(ctx, r.designer, lagosAddress()); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.customer, r.order.ID); code(err) != "no_rates" {
		t.Fatalf("an uncovered origin: %v", err)
	}
}

func TestADocumentTheCarrierReturnsInlineIsKeptInStorageAndShownAsALink(t *testing.T) {
	e, r := newShipRig(t, "shipd")
	ctx := context.Background()
	id := r.order.ID
	r.fake.Inline = true
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	theirs, _ := e.s.Order(ctx, r.customer, id)
	tn := *mine.Tracking
	if mine.Shipping.LabelURL == nil || *mine.Shipping.LabelURL != "https://signed.test/shipping/"+id+"/label.pdf" ||
		mine.Shipping.InvoiceURL == nil || *mine.Shipping.InvoiceURL != "https://signed.test/shipping/"+id+"/invoice.pdf" {
		t.Fatalf("the designer opens a link, never a data URL: %+v", mine.Shipping)
	}
	if got := string(e.store.objects["shipping/"+id+"/label.pdf"]); got != "%PDF-label "+tn {
		t.Fatalf("the stored label: %q", got)
	}
	if theirs.Shipping.LabelURL != nil || theirs.Shipping.InvoiceURL != nil {
		t.Fatalf("the shopper gets no documents: %+v", theirs.Shipping)
	}
	if theirs.Shipping.TrackingURL == nil || *theirs.Shipping.TrackingURL != "https://track.apparule.invalid/"+tn {
		t.Fatalf("the shopper gets the carrier's tracking page: %+v", theirs.Shipping.TrackingURL)
	}
}

// counting is a carrier that tells how often each parcel was asked about.
type counting struct {
	shipping.Carrier
	mu   sync.Mutex
	seen map[string]int
}

func (c *counting) Track(ctx context.Context, tracking, ref string) ([]shipping.Event, error) {
	c.mu.Lock()
	c.seen[tracking]++
	c.mu.Unlock()
	return c.Carrier.Track(ctx, tracking, ref)
}

func (c *counting) distinctAndMost() (distinct, most int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	for _, n := range c.seen {
		distinct++
		most = max(most, n)
	}
	return distinct, most
}

func TestThePollTakesEveryOpenShipmentInTurnAndNeverTheSameBatchTwice(t *testing.T) {
	e, r := newShipRig(t, "shipf")
	ctx := context.Background()
	carrier := &counting{Carrier: r.fake, seen: map[string]int{}}
	e.s.Shipping = carrier
	const open = 120 // more than two batches of 50
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO request (post_id, post_caption, customer_account_id, designer_id, designer_account_id, status, quote_cents, currency, delivery, snapshot)
			SELECT post_id, post_caption, customer_account_id, designer_id, designer_account_id, 'shipped', quote_cents, currency, delivery, snapshot
			FROM request r CROSS JOIN generate_series(1, $2) WHERE r.id = $1`, r.order.ID, open)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `INSERT INTO shipment (request_id, ship_from, ship_to, parcel, international, currency, carrier, adapter, carrier_ref, tracking_number, status, updated_at)
			SELECT id, '{}', '{}', '{}', true, 'NGN', 'fake', 'fake', 'ref-' || id, 'TN-' || id, 'in_transit', now() - interval '5 hours' - (row_number() OVER (ORDER BY id)) * interval '1 second'
			FROM request WHERE status = 'shipped' AND id <> $1`, r.order.ID)
		return err
	})
	later := func() {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE shipment SET polled_at = polled_at - interval '1 hour', updated_at = updated_at - interval '1 hour'`)
			return err
		})
	}
	if err := e.s.ShippingPoll(ctx); err != nil {
		t.Fatal(err)
	}
	if d, m := carrier.distinctAndMost(); d != 50 || m != 1 {
		t.Fatalf("the first batch: %d parcels, one asked %d times", d, m)
	}
	later()
	if err := e.s.ShippingPoll(ctx); err != nil {
		t.Fatal(err)
	}
	if d, m := carrier.distinctAndMost(); d != 100 || m != 1 {
		t.Fatalf("the second batch repeated the first: %d distinct parcels, one asked %d times", d, m)
	}
	later()
	if err := e.s.ShippingPoll(ctx); err != nil {
		t.Fatal(err)
	}
	if d, _ := carrier.distinctAndMost(); d != open {
		t.Fatalf("after three batches %d of %d parcels were asked about", d, open)
	}
}
