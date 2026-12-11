package repository

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

func init() {
	VisibleKinds = append(VisibleKinds, "wholesale_order", "wholesale_order_decision", "sample_request", "sample_decision")
}

// WholesaleOffer is what a designer offers for one look: the price a buyer's order is made at.
type WholesaleOffer struct {
	PostID     string
	Caption    string
	ImageKey   *string
	PriceMinor int64
	Currency   string
	MinUnits   int
}

// WholesaleOffers reads the visible wholesale terms of the designer's looks among postIDs.
func WholesaleOffers(ctx context.Context, tx pgx.Tx, designerID string, postIDs []string) (map[string]WholesaleOffer, error) {
	rows, err := tx.Query(ctx, `SELECT p.id, p.caption, (SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
			w.price_minor, w.currency, w.min_units
		FROM post_wholesale w JOIN post p ON p.id = w.post_id
		WHERE p.designer_id = $1 AND p.hidden_at IS NULL AND w.visible AND p.id::text = ANY($2)`, designerID, postIDs)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, func(r pgx.Row) (*WholesaleOffer, error) {
		var o WholesaleOffer
		return &o, r.Scan(&o.PostID, &o.Caption, &o.ImageKey, &o.PriceMinor, &o.Currency, &o.MinUnits)
	})
	out := map[string]WholesaleOffer{}
	for _, o := range list {
		out[o.PostID] = o
	}
	return out, err
}

// OrderLineWrite is a line as the buyer asked for it, priced by the designer's offer.
type OrderLineWrite struct {
	PostID         string
	SizeLabel      string
	Quantity       int
	UnitPriceMinor int64
}

// WholesaleOrderRow is an order with the ids of its parties.
type WholesaleOrderRow struct {
	model.WholesaleOrder
	BuyerID, DesignerAccount, DesignerID string
}

const wholesaleOrderCols = `o.id, o.state, o.inquiry_id, o.currency, o.note, o.decision_note, o.lead_time_days, o.created_at, o.decided_at, o.fulfilled_at, o.cancelled_at,
	o.buyer_id, o.designer_account, o.designer_id, coalesce(b.store_name, '')`

const wholesaleOrderFrom = ` FROM wholesale_order o LEFT JOIN buyer_profile b ON b.account_id = o.buyer_id`

func scanWholesaleOrder(r pgx.Row) (*WholesaleOrderRow, error) {
	var o WholesaleOrderRow
	err := r.Scan(&o.ID, &o.State, &o.InquiryID, &o.Currency, &o.Note, &o.DecisionNote, &o.LeadTimeDays, &o.CreatedAt, &o.DecidedAt, &o.FulfilledAt, &o.CancelledAt,
		&o.BuyerID, &o.DesignerAccount, &o.DesignerID, &o.StoreName)
	return &o, translate(err)
}

func InsertWholesaleOrder(ctx context.Context, tx pgx.Tx, buyerID, designerID, designerAccount string, inquiryID *string, currency, note string, lines []OrderLineWrite) (string, error) {
	var id string
	if err := tx.QueryRow(ctx, `INSERT INTO wholesale_order (buyer_id, designer_id, designer_account, inquiry_id, currency, note) VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
		buyerID, designerID, designerAccount, inquiryID, currency, note).Scan(&id); err != nil {
		return "", translate(err)
	}
	for _, l := range lines {
		if _, err := tx.Exec(ctx, `INSERT INTO wholesale_order_line (order_id, post_id, size_label, quantity, unit_price_minor) VALUES ($1, $2, $3, $4, $5)`,
			id, l.PostID, l.SizeLabel, l.Quantity, l.UnitPriceMinor); err != nil {
			return "", translate(err)
		}
	}
	return id, nil
}

func WholesaleOrderByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*WholesaleOrderRow, error) {
	q := `SELECT ` + wholesaleOrderCols + wholesaleOrderFrom + ` WHERE o.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF o`
	}
	o, err := scanWholesaleOrder(tx.QueryRow(ctx, q, id))
	if err != nil {
		return nil, err
	}
	o.Lines, err = WholesaleOrderLines(ctx, tx, o.ID)
	return o, err
}

// WholesaleOrderLines lists an order's lines with the look each is for.
func WholesaleOrderLines(ctx context.Context, tx pgx.Tx, orderID string) ([]model.WholesaleOrderLine, error) {
	rows, err := tx.Query(ctx, `SELECT l.id, l.post_id, p.caption, (SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
			l.size_label, l.quantity, l.unit_price_minor, l.accepted_unit_price_minor
		FROM wholesale_order_line l JOIN post p ON p.id = l.post_id WHERE l.order_id = $1 ORDER BY p.created_at, l.post_id, l.size_label`, orderID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.WholesaleOrderLine, error) {
		var l model.WholesaleOrderLine
		return &l, r.Scan(&l.ID, &l.PostID, &l.Caption, &l.ImageKey, &l.SizeLabel, &l.Quantity, &l.UnitPriceMinor, &l.AcceptedUnitPriceMinor)
	})
}

// WholesaleOrdersOf lists the orders the account is a party to; as is buyer, designer or "" for both.
func WholesaleOrdersOf(ctx context.Context, tx pgx.Tx, accountID, as, state string, offset, limit int) ([]WholesaleOrderRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+wholesaleOrderCols+wholesaleOrderFrom+` WHERE
			(($2 = 'buyer' AND o.buyer_id = $1) OR ($2 = 'designer' AND o.designer_account = $1) OR ($2 = '' AND (o.buyer_id = $1 OR o.designer_account = $1)))
			AND ($3 = '' OR o.state = $3)
		ORDER BY o.created_at DESC, o.id OFFSET $4 LIMIT $5`, accountID, as, state, offset, limit)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, scanWholesaleOrder)
	if err != nil {
		return nil, err
	}
	for i := range list {
		if list[i].Lines, err = WholesaleOrderLines(ctx, tx, list[i].ID); err != nil {
			return nil, err
		}
	}
	return list, nil
}

// MoveOrder changes the state of an order that is in one of the states from; it reports whether it was.
func MoveOrder(ctx context.Context, tx pgx.Tx, id, to string, from []string, note string, leadTime *int) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE wholesale_order SET state = $2, decision_note = CASE WHEN $4 <> '' THEN $4 ELSE decision_note END,
			lead_time_days = coalesce($5, lead_time_days),
			decided_at = CASE WHEN $2 IN ('accepted', 'declined') THEN now() ELSE decided_at END,
			fulfilled_at = CASE WHEN $2 = 'fulfilled' THEN now() ELSE fulfilled_at END,
			cancelled_at = CASE WHEN $2 = 'cancelled' THEN now() ELSE cancelled_at END, updated_at = now()
		WHERE id = $1 AND state = ANY($3)`, id, to, from, note, leadTime)
	return tag.RowsAffected() > 0, err
}

// ConfirmLinePrices sets each line's accepted price to the requested one, then applies the designer's adjustments by line id.
func ConfirmLinePrices(ctx context.Context, tx pgx.Tx, orderID string, adjust map[string]int64) error {
	if _, err := tx.Exec(ctx, `UPDATE wholesale_order_line SET accepted_unit_price_minor = unit_price_minor WHERE order_id = $1`, orderID); err != nil {
		return err
	}
	for id, price := range adjust {
		if _, err := tx.Exec(ctx, `UPDATE wholesale_order_line SET accepted_unit_price_minor = $3 WHERE order_id = $1 AND id = $2`, orderID, id, price); err != nil {
			return err
		}
	}
	return nil
}

// ── Samples ─────────────────────────────────────────────────────────────

// SampleRow is a sample request with the ids of its parties.
type SampleRow struct {
	model.SampleRequest
	BuyerID, DesignerAccount, DesignerID string
}

const sampleCols = `s.id, s.state, s.post_id, p.caption, (SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
	s.size_label, s.note, s.decision_note, s.created_at, s.decided_at, s.shipped_at, s.buyer_id, s.designer_account, s.designer_id, coalesce(b.store_name, '')`

const sampleFrom = ` FROM sample_request s JOIN post p ON p.id = s.post_id LEFT JOIN buyer_profile b ON b.account_id = s.buyer_id`

func scanSample(r pgx.Row) (*SampleRow, error) {
	var s SampleRow
	err := r.Scan(&s.ID, &s.State, &s.PostID, &s.Caption, &s.ImageKey, &s.SizeLabel, &s.Note, &s.DecisionNote, &s.CreatedAt, &s.DecidedAt, &s.ShippedAt,
		&s.BuyerID, &s.DesignerAccount, &s.DesignerID, &s.StoreName)
	return &s, translate(err)
}

func InsertSampleRequest(ctx context.Context, tx pgx.Tx, buyerID, designerID, designerAccount, postID, size, note string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO sample_request (buyer_id, designer_id, designer_account, post_id, size_label, note) VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
		buyerID, designerID, designerAccount, postID, size, note).Scan(&id)
	return id, translate(err)
}

// OpenSampleExists reports whether the buyer already has an unanswered or approved request for the look in that size.
func OpenSampleExists(ctx context.Context, tx pgx.Tx, buyerID, postID, size string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM sample_request WHERE buyer_id = $1 AND post_id = $2 AND size_label = $3 AND state IN ('requested', 'approved'))`,
		buyerID, postID, size).Scan(&ok)
	return ok, err
}

func SampleByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*SampleRow, error) {
	q := `SELECT ` + sampleCols + sampleFrom + ` WHERE s.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF s`
	}
	return scanSample(tx.QueryRow(ctx, q, id))
}

// SamplesOf lists the sample requests the account is a party to; as is buyer, designer or "" for both.
func SamplesOf(ctx context.Context, tx pgx.Tx, accountID, as, state string, offset, limit int) ([]SampleRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+sampleCols+sampleFrom+` WHERE
			(($2 = 'buyer' AND s.buyer_id = $1) OR ($2 = 'designer' AND s.designer_account = $1) OR ($2 = '' AND (s.buyer_id = $1 OR s.designer_account = $1)))
			AND ($3 = '' OR s.state = $3)
		ORDER BY s.created_at DESC, s.id OFFSET $4 LIMIT $5`, accountID, as, state, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanSample)
}

// MoveSample changes the state of a sample request that is in one of the states from; it reports whether it was.
func MoveSample(ctx context.Context, tx pgx.Tx, id, to string, from []string, note string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE sample_request SET state = $2, decision_note = CASE WHEN $4 <> '' THEN $4 ELSE decision_note END,
			decided_at = CASE WHEN $2 IN ('approved', 'declined') THEN now() ELSE decided_at END,
			shipped_at = CASE WHEN $2 = 'shipped' THEN now() ELSE shipped_at END
		WHERE id = $1 AND state = ANY($3)`, id, to, from, note)
	return tag.RowsAffected() > 0, err
}
