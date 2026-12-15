package service_test

import (
	"context"
	"fmt"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

type point struct {
	kind  string
	name  string
	value float64
	tags  []string
}

// metricSink keeps everything sent through the metrics package.
type metricSink struct {
	mu     sync.Mutex
	points []point
}

func (m *metricSink) add(kind, name string, v float64, tags []string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.points = append(m.points, point{kind, name, v, tags})
	return nil
}
func (m *metricSink) Gauge(n string, v float64, t []string, _ float64) error {
	return m.add("gauge", n, v, t)
}
func (m *metricSink) Count(n string, v int64, t []string, _ float64) error {
	return m.add("count", n, float64(v), t)
}
func (m *metricSink) Distribution(n string, v float64, t []string, _ float64) error {
	return m.add("distribution", n, v, t)
}
func (m *metricSink) Flush() error { return nil }
func (m *metricSink) Close() error { return nil }

// last is the newest point with this name and tag, or false.
func (m *metricSink) last(name, tag string) (point, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for i := len(m.points) - 1; i >= 0; i-- {
		p := m.points[i]
		if p.name == name && (tag == "" || slices.Contains(p.tags, tag)) {
			return p, true
		}
	}
	return point{}, false
}

// The capture, outbox and money measurements of system-design.md §9.3 reach the
// metrics sink with the values the database holds: a result's time to arrive, the
// captures the sweep failed as pipeline_busy, the oldest unpublished outbox row
// and the unresolved money outcomes, each money kind reading 0 when none is open.
func TestCaptureOutboxAndMoneyMetricsAreEmitted(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	sink := &metricSink{}
	metrics.SetSink(sink)
	t.Cleanup(func() { metrics.SetSink(nil) })
	pass := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now, Limits: e.s.Config.Limits, Settle: func(context.Context) {}}

	processing := func(n int, age time.Duration) string {
		p := e.signIn(t, fmt.Sprintf("uid-metrics-%d", n), fmt.Sprintf("metrics-%d@example.com", n))
		ready(e, t, p)
		started, err := e.s.CreateCapture(ctx, p, 168, nil, "")
		if err != nil {
			t.Fatal(err)
		}
		dir := fmt.Sprintf("apparule/test/tmp/metrics/%d/", n)
		e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI, "account_id": p.AccountID,
			"session_id": started.ID, "poses": map[string]any{"front": image(dir + "front.jpg"), "side": image(dir + "side.jpg")}}, e.s.OnCaptureUploaded)
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE measurement_session SET processing_since = now() - make_interval(secs => $2) WHERE id = $1`, started.ID, age.Seconds())
			return err
		})
		return started.ID
	}

	answered := processing(1, 20*time.Second)
	e.deliverAs(t, kafka.EventCaptureMeasured, answered+":1", map[string]any{"session_id": answered, "attempt": 1, "status": "measured",
		"method": "anny_fit_v1", "thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
		"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.8}},
		"meta":         map[string]any{"height_suspect": false}}, e.s.OnCaptureMeasured)
	if p, ok := sink.last(metrics.CaptureTimeToResult, "outcome:measured"); !ok || p.kind != "distribution" || p.value < 19 || p.value > 60 {
		t.Fatalf("time to result = %+v (sent %v); want one distribution near 20 s tagged outcome:measured", p, ok)
	}

	processing(2, 190*time.Second)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE outbox SET created_at = now() - interval '2 minutes' WHERE published_at IS NULL`); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, payload, attention, created_at)
			VALUES (gen_random_uuid(), 'payment_held', '{}', 'refund_needed', now() - interval '1 hour')`)
		return err
	})
	if err := pass.Captures(ctx); err != nil {
		t.Fatal(err)
	}

	if p, ok := sink.last(metrics.PipelineBusy, ""); !ok || p.kind != "count" || p.value != 1 {
		t.Fatalf("pipeline_busy = %+v (sent %v); want a count of 1", p, ok)
	}
	if p, ok := sink.last(metrics.OutboxUnpublishedAge, ""); !ok || p.value < 119 {
		t.Fatalf("outbox age = %+v (sent %v); want at least 119 s", p, ok)
	}
	if p, ok := sink.last(metrics.MoneyUnresolved, "attention:refund_needed"); !ok || p.value != 1 {
		t.Fatalf("unresolved refund_needed = %+v (sent %v); want 1", p, ok)
	}
	if p, ok := sink.last(metrics.MoneyUnresolvedAge, "attention:refund_needed"); !ok || p.value < 3599 {
		t.Fatalf("oldest refund_needed = %+v (sent %v); want at least an hour", p, ok)
	}
	if p, ok := sink.last(metrics.MoneyUnresolved, "attention:not_applied"); !ok || p.value != 0 {
		t.Fatalf("unresolved not_applied = %+v (sent %v); want an explicit 0", p, ok)
	}
}

// A charge booked from its webhook reaches the metrics sink as the seconds from the
// checkout starting to the confirmation (the payment SLO of #413); a second charge
// for the same order is refused and sends nothing.
func TestPaymentConfirmationMetricIsEmitted(t *testing.T) {
	e, _ := stripeOrders(t)
	ctx := context.Background()
	sink := &metricSink{}
	metrics.SetSink(sink)
	t.Cleanup(func() { metrics.SetSink(nil) })

	designer := e.signIn(t, "uid-pay-metric-designer", "pay-metric-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Metric Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-pay-metric-customer", "pay-metric-customer@example.com")
	orderID := insertPaymentOrder(t, e, customer, designer, "apr_metric_1", "pending", "quoted")
	paid, err := e.s.Pay(ctx, customer, orderID)
	if err != nil {
		t.Fatal(err)
	}
	ref := paid.Checkout.Reference
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET created_at = now() - interval '30 seconds' WHERE reference = $1`, ref)
		return err
	})
	settle := func() {
		e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": orderID,
			"reference": ref, "provider_ref": "pi_metric", "amount": map[string]any{"amount": 1000, "currency": "NGN"},
			"fee":    map[string]any{"amount": 100, "currency": "NGN"},
			"ledger": []map[string]any{{"account": "escrow", "amount": 1000}, {"account": "customer_funds", "amount": -1000}}}, e.s.OnPaymentOutcome)
	}
	settle()
	p, ok := sink.last(metrics.PaymentTimeToConfirm, "outcome:held")
	if !ok || p.kind != "distribution" || p.value < 29 || p.value > 90 {
		t.Fatalf("time to confirm = %+v (sent %v); want one distribution near 30 s tagged outcome:held", p, ok)
	}
	sent := len(sink.points)
	settle()
	if len(sink.points) != sent {
		t.Fatalf("a refused duplicate charge sent %d more points", len(sink.points)-sent)
	}
}
