package repository

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// ShipFrom is a designer's pickup address; nil when none is set.
func ShipFrom(ctx context.Context, tx pgx.Tx, designerID string) (*shipping.Address, error) {
	var raw []byte
	if err := tx.QueryRow(ctx, `SELECT ship_from FROM designer_profile WHERE id = $1`, designerID).Scan(&raw); err != nil {
		return nil, translate(err)
	}
	if raw == nil {
		return nil, nil
	}
	var a shipping.Address
	if err := json.Unmarshal(raw, &a); err != nil {
		return nil, err
	}
	return &a, nil
}

func SetShipFrom(ctx context.Context, tx pgx.Tx, accountID string, a shipping.Address) error {
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET ship_from = $2 WHERE account_id = $1`, accountID, mustJSON(a))
	if err == nil && tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return err
}

// UpdateDelivery replaces an order's delivery address.
func UpdateDelivery(ctx context.Context, tx pgx.Tx, requestID string, d model.Delivery) error {
	_, err := tx.Exec(ctx, `UPDATE request SET delivery = $2 WHERE id = $1`, requestID, mustJSON(d))
	return err
}

type shipmentCols struct {
	from, to, parcel, customs, rates, selected []byte
}

// GetShipment reads an order's shipment with its tracking events; nil when no
// quote was asked for.
func GetShipment(ctx context.Context, tx pgx.Tx, requestID string) (*model.Shipment, error) {
	var c shipmentCols
	var sh model.Shipment
	err := tx.QueryRow(ctx, `SELECT ship_from, ship_to, parcel, customs, rates, selected, international, currency, carrier, tracking_number, label_url, status
		FROM shipment WHERE request_id = $1`, requestID).
		Scan(&c.from, &c.to, &c.parcel, &c.customs, &c.rates, &c.selected, &sh.International, &sh.Currency, &sh.Carrier, &sh.TrackingNumber, &sh.LabelURL, &sh.Status)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	for raw, dst := range map[*[]byte]any{&c.from: &sh.ShipFrom, &c.to: &sh.ShipTo, &c.parcel: &sh.Parcel, &c.customs: &sh.Customs, &c.rates: &sh.Rates} {
		if err := json.Unmarshal(*raw, dst); err != nil {
			return nil, err
		}
	}
	if c.selected != nil {
		sh.Selected = new(shipping.Rate)
		if err := json.Unmarshal(c.selected, sh.Selected); err != nil {
			return nil, err
		}
	}
	sh.Events = []shipping.Event{}
	rows, err := tx.Query(ctx, `SELECT event_key, status, description, location, occurred_at FROM shipment_event
		WHERE request_id = $1 ORDER BY occurred_at, id`, requestID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var e shipping.Event
		if err := rows.Scan(&e.Key, &e.Status, &e.Description, &e.Location, &e.OccurredAt); err != nil {
			return nil, err
		}
		e.OccurredAt = e.OccurredAt.UTC()
		sh.Events = append(sh.Events, e)
	}
	return &sh, rows.Err()
}

// QuoteShipment stores a fresh set of rates; a chosen rate is dropped, since
// it belongs to the rates it came from. Once a label exists the shipment is
// no longer quotable.
func QuoteShipment(ctx context.Context, tx pgx.Tx, requestID string, sh *model.Shipment) error {
	tag, err := tx.Exec(ctx, `INSERT INTO shipment (request_id, ship_from, ship_to, parcel, customs, international, currency, rates)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (request_id) DO UPDATE SET ship_from = EXCLUDED.ship_from, ship_to = EXCLUDED.ship_to, parcel = EXCLUDED.parcel,
			customs = EXCLUDED.customs, international = EXCLUDED.international, currency = EXCLUDED.currency, rates = EXCLUDED.rates,
			selected = NULL, status = 'quoted', updated_at = now()
		WHERE shipment.status IN ('quoted', 'selected')`,
		requestID, mustJSON(sh.ShipFrom), mustJSON(sh.ShipTo), mustJSON(sh.Parcel), mustJSON(sh.Customs), sh.International, sh.Currency, mustJSON(sh.Rates))
	if err == nil && tag.RowsAffected() == 0 {
		return ErrConflict
	}
	return err
}

func SelectRate(ctx context.Context, tx pgx.Tx, requestID string, r shipping.Rate) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET selected = $2, status = 'selected', updated_at = now()
		WHERE request_id = $1 AND status IN ('quoted', 'selected')`, requestID, mustJSON(r))
	return err
}

// SetParcel and SetCustoms record what the designer measured and declared.
func SetParcel(ctx context.Context, tx pgx.Tx, requestID string, p shipping.Parcel) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET parcel = $2, updated_at = now() WHERE request_id = $1 AND status IN ('quoted', 'selected', 'label_created')`, requestID, mustJSON(p))
	return err
}

func SetCustoms(ctx context.Context, tx pgx.Tx, requestID string, items []shipping.Item) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET customs = $2, updated_at = now() WHERE request_id = $1 AND status IN ('quoted', 'selected', 'label_created')`, requestID, mustJSON(items))
	return err
}

// RecordLabel stores the bought label and moves the shipment to label_created.
func RecordLabel(ctx context.Context, tx pgx.Tx, requestID string, l shipping.Label) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET carrier = $2, carrier_ref = $3, tracking_number = $4, label_url = $5, label_cents = $6,
		status = 'label_created', updated_at = now() WHERE request_id = $1 AND status = 'selected'`,
		requestID, l.Carrier, l.CarrierRef, l.TrackingNumber, l.LabelURL, l.CostCents)
	return err
}

// AddShipmentEvents stores new tracking events (a repeated event key is
// skipped) and returns the shipment's status after them: the newest event's,
// never moving back from delivered. changed says the status moved.
func AddShipmentEvents(ctx context.Context, tx pgx.Tx, requestID string, events []shipping.Event) (status string, changed bool, err error) {
	for _, e := range events {
		if _, err := tx.Exec(ctx, `INSERT INTO shipment_event (request_id, event_key, status, description, location, occurred_at)
			VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (request_id, event_key) DO NOTHING`,
			requestID, e.Key, e.Status, e.Description, e.Location, e.OccurredAt); err != nil {
			return "", false, err
		}
	}
	var current string
	var newest *string
	if err := tx.QueryRow(ctx, `SELECT s.status, (SELECT e.status FROM shipment_event e WHERE e.request_id = s.request_id ORDER BY e.occurred_at DESC, e.id DESC LIMIT 1)
		FROM shipment s WHERE s.request_id = $1 FOR UPDATE`, requestID).Scan(&current, &newest); err != nil {
		return "", false, translate(err)
	}
	if newest == nil || current == shipping.StatusDelivered || *newest == current {
		return current, false, nil
	}
	if _, err := tx.Exec(ctx, `UPDATE shipment SET status = $2, updated_at = now() WHERE request_id = $1`, requestID, *newest); err != nil {
		return "", false, err
	}
	return *newest, true, nil
}

// RequestByTracking finds the order a tracking number was bought for.
func RequestByTracking(ctx context.Context, tx pgx.Tx, tracking string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT request_id FROM shipment WHERE tracking_number = $1`, tracking).Scan(&id)
	return id, translate(err)
}

// TrackedShipment is one open shipment the poller asks the carrier about.
type TrackedShipment struct {
	RequestID, Tracking string
}

// OpenShipments lists shipments still travelling, the least recently updated first.
func OpenShipments(ctx context.Context, tx pgx.Tx, limit int, olderThan time.Duration) ([]TrackedShipment, error) {
	rows, err := tx.Query(ctx, `SELECT request_id, tracking_number FROM shipment
		WHERE status IN ('label_created', 'in_transit', 'out_for_delivery', 'exception') AND tracking_number IS NOT NULL
			AND updated_at < now() - make_interval(secs => $2) ORDER BY updated_at LIMIT $1`, limit, olderThan.Seconds())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []TrackedShipment
	for rows.Next() {
		var t TrackedShipment
		if err := rows.Scan(&t.RequestID, &t.Tracking); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// TouchShipment marks a poll so the same shipment is not asked again at once.
func TouchShipment(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET updated_at = now() WHERE request_id = $1`, requestID)
	return err
}

// SetPaymentShipping records the shipping inside a checkout, on the attempt
// and on the pending payment.
func SetPaymentShipping(ctx context.Context, tx pgx.Tx, requestID, reference string, cents int64) error {
	if _, err := tx.Exec(ctx, `UPDATE payment_attempt SET shipping_cents = $2 WHERE reference = $1`, reference, cents); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE payment SET shipping_cents = $2 WHERE request_id = $1 AND state = 'pending'`, requestID, cents)
	return err
}

// PaymentAttemptShipping is the shipping inside the checkout a reference started.
func PaymentAttemptShipping(ctx context.Context, tx pgx.Tx, reference string) (int64, error) {
	var n int64
	err := tx.QueryRow(ctx, `SELECT shipping_cents FROM payment_attempt WHERE reference = $1`, reference).Scan(&n)
	return n, translate(err)
}

// ShipFromOfOrder reads the pickup address of an order's designer; the shopper
// asking for a quote cannot read the designer's profile themselves.
func ShipFromOfOrder(ctx context.Context, tx pgx.Tx, requestID string) (*shipping.Address, error) {
	var raw []byte
	if err := tx.QueryRow(ctx, `SELECT d.ship_from FROM request r JOIN designer_profile d ON d.id = r.designer_id WHERE r.id = $1`, requestID).Scan(&raw); err != nil {
		return nil, translate(err)
	}
	if raw == nil {
		return nil, nil
	}
	var a shipping.Address
	return &a, json.Unmarshal(raw, &a)
}

// ResetShipment drops a quote that no longer fits the order; a shipment with
// a label stays.
func ResetShipment(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM shipment WHERE request_id = $1 AND status IN ('quoted', 'selected')`, requestID)
	return err
}
