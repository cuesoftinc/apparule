package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"github.com/jackc/pgx/v5"
)

// shipServer serves the real router over the services under test.
func shipServer(t *testing.T, e *env) *httptest.Server {
	t.Helper()
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return srv
}

func postShipping(t *testing.T, srv *httptest.Server, path string, body []byte, headers map[string]string) int {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, srv.URL+path, strings.NewReader(string(body)))
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	_, _ = io.Copy(io.Discard, res.Body)
	return res.StatusCode
}

func TestEachCarrierSignsItsWebhookInItsOwnHeaderAndTheOldRouteStillWorks(t *testing.T) {
	e, r := newShipRig(t, "shiph")
	ctx := context.Background()
	id := r.order.ID
	terminal := shipping.NewTerminal(shipping.Config{WebhookSecret: "t-secret"}, nil)
	router, err := shipping.NewRouter(nil, r.fake, terminal)
	if err != nil {
		t.Fatal(err)
	}
	e.s.Shipping = router
	srv := shipServer(t, e)
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	tn := *mine.Tracking
	status := func() string {
		got, _ := e.s.Order(ctx, r.customer, id)
		return got.Shipping.Status
	}

	// Terminal signs HMAC-SHA512 in X-Terminal-Signature; the route names the adapter.
	terminalBody := []byte(`{"event":"shipment.in-transit","data":{"shipment_id":"SH-1","status":"in-transit","extras":{"tracking_number":"` + tn + `"},"events":[{"id":"t1","status":"in-transit","description":"Picked up","created_at":"2026-12-10T08:00:00Z"}]}}`)
	m := hmac.New(sha512.New, []byte("t-secret"))
	m.Write(terminalBody)
	terminalSig := hex.EncodeToString(m.Sum(nil))
	if code := postShipping(t, srv, "/webhooks/shipping/terminal", terminalBody, map[string]string{"X-Terminal-Signature": "forged"}); code != 401 {
		t.Fatalf("a forged Terminal signature: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping/terminal", terminalBody, map[string]string{"X-Shipping-Signature": terminalSig}); code != 200 {
		t.Fatalf("the legacy header still carries a signature the adapter accepts: %d", code)
	}
	if status() != shipping.StatusInTransit {
		t.Fatalf("Terminal's push: %s", status())
	}

	// The old route still takes the default adapter's push in the old header.
	oldBody := []byte(`{"tracking_number":"` + tn + `","events":[{"id":"o1","status":"in_transit","description":"Scan","occurred_at":"2026-12-13T08:00:00Z"}]}`)
	if code := postShipping(t, srv, "/webhooks/shipping", oldBody, map[string]string{"X-Shipping-Signature": shipping.Sign(shipSecret, oldBody)}); code != 200 {
		t.Fatalf("the legacy route: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping", oldBody, map[string]string{"X-Shipping-Signature": "nope"}); code != 401 {
		t.Fatalf("the legacy route with a forged signature: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping/pigeon", oldBody, map[string]string{"X-Shipping-Signature": shipping.Sign(shipSecret, oldBody)}); code != 401 {
		t.Fatalf("an adapter that is not running: %d", code)
	}
}

func ukDelivery() model.Delivery {
	return model.Delivery{RecipientName: "Amy Clarke", Phone: "+44 20 7946 0958", Line1: "10 Downing St", City: "London", State: "England", PostalCode: "SW1A 2AA", Country: "GB"}
}

func TestACustomsLineWithNoRealHSCodeStopsTheLabelBeforeTheCarrierIsAsked(t *testing.T) {
	e, r := newShipRig(t, "shiph2")
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{})
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET customs = jsonb_set(customs, '{0,hs_code}', '"12"') WHERE request_id = $1`, id)
		return err
	})
	// A carrier asked to sell the label would answer with this error, so the status code below proves it was not asked.
	r.fake.FailLabel = errors.New("the carrier must not be asked")
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "customs_invalid" {
		t.Fatalf("an HS code with 2 digits: %v", err)
	}
	if got, _ := e.s.Order(ctx, r.designer, id); got.Status != "in_progress" {
		t.Fatalf("status %s", got.Status)
	}
}
