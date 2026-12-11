package service_test

import (
	"context"
	"errors"
	"net/http"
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
