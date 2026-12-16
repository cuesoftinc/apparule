package repository

import (
	"context"
	"crypto/rand"
	"encoding/base32"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// VisibleKinds gains the organiser and model notices of the activity sheet.
func init() {
	VisibleKinds = append(VisibleKinds, "ticket_paid", "event_invite", "event_invite_reply", "booking_request", "booking_update")
}

// personCols is a PersonRef read from account a with its optional designer profile d.
const personCols = `a.id, a.username, coalesce(d.display_name, a.display_name), a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false)`

const personFrom = ` account a LEFT JOIN designer_profile d ON d.account_id = a.id`

func scanPerson(r pgx.Row, p *model.PersonRef, extra ...any) error {
	return r.Scan(append([]any{&p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified}, extra...)...)
}

// ── Tiers ───────────────────────────────────────────────────────────────

const tierCols = `t.id, t.event_id, t.name, t.price_minor, t.currency, t.quantity, t.sold`

func scanTier(r pgx.Row) (*model.TicketTier, error) {
	var t model.TicketTier
	if err := r.Scan(&t.ID, &t.EventID, &t.Name, &t.PriceMinor, &t.Currency, &t.Quantity, &t.Sold); err != nil {
		return nil, translate(err)
	}
	t.Remaining = t.Quantity - t.Sold
	return &t, nil
}

func TiersOfEvent(ctx context.Context, tx pgx.Tx, eventID string) ([]model.TicketTier, error) {
	rows, err := tx.Query(ctx, `SELECT `+tierCols+` FROM event_ticket_tier t WHERE t.event_id = $1 ORDER BY t.created_at, t.id`, eventID)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanTier)
}

func TierByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*model.TicketTier, error) {
	q := `SELECT ` + tierCols + ` FROM event_ticket_tier t WHERE t.id = $1`
	if forUpdate {
		q += ` FOR UPDATE`
	}
	return scanTier(tx.QueryRow(ctx, q, id))
}

type TierWrite struct {
	Name       string
	PriceMinor int64
	Currency   string
	Quantity   int
}

func InsertTier(ctx context.Context, tx pgx.Tx, eventID string, w TierWrite) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO event_ticket_tier (event_id, name, price_minor, currency, quantity) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
		eventID, w.Name, w.PriceMinor, w.Currency, w.Quantity).Scan(&id)
	return id, translate(err)
}

func UpdateTier(ctx context.Context, tx pgx.Tx, id string, w TierWrite) error {
	_, err := tx.Exec(ctx, `UPDATE event_ticket_tier SET name = $2, price_minor = $3, currency = $4, quantity = $5 WHERE id = $1`,
		id, w.Name, w.PriceMinor, w.Currency, w.Quantity)
	return translate(err)
}

func DeleteTier(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM event_ticket_tier WHERE id = $1`, id)
	return err
}

// ReleaseStaleTicketOrders fails the tier's pending orders older than cutoff and gives their seats back.
func ReleaseStaleTicketOrders(ctx context.Context, tx pgx.Tx, tierID string, cutoff time.Time) error {
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `WITH gone AS (UPDATE ticket_order SET status = 'failed' WHERE tier_id = $1 AND status = 'pending' AND provider <> 'free' AND created_at < $2 RETURNING quantity)
			UPDATE event_ticket_tier SET sold = greatest(sold - coalesce((SELECT sum(quantity) FROM gone), 0), 0) WHERE id = $1`, tierID, cutoff)
		return err
	})
}

// ReserveTier takes seats from a locked tier; false when fewer are left.
func ReserveTier(ctx context.Context, tx pgx.Tx, tierID string, n int) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE event_ticket_tier SET sold = sold + $2 WHERE id = $1 AND sold + $2 <= quantity`, tierID, n)
	return tag.RowsAffected() == 1, err
}

// ReleaseTier gives seats back to a tier.
func ReleaseTier(ctx context.Context, tx pgx.Tx, tierID string, n int) error {
	_, err := tx.Exec(ctx, `UPDATE event_ticket_tier SET sold = greatest(sold - $2, 0) WHERE id = $1`, tierID, n)
	return err
}

// ── Orders and tickets ──────────────────────────────────────────────────

type TicketOrderRow struct {
	model.TicketOrder
	TierID   string
	BuyerID  string
	Provider string
}

const tkOrderCols = `o.id, o.status, o.quantity, o.amount_minor, o.currency, o.reference, o.event_id, o.created_at, o.paid_at, o.tier_id, o.buyer_id, o.provider`

func scanTkOrder(r pgx.Row) (*TicketOrderRow, error) {
	var o TicketOrderRow
	if err := r.Scan(&o.ID, &o.Status, &o.Quantity, &o.AmountMinor, &o.Currency, &o.Reference, &o.EventID, &o.CreatedAt, &o.PaidAt, &o.TierID, &o.BuyerID, &o.Provider); err != nil {
		return nil, translate(err)
	}
	return &o, nil
}

func InsertTicketOrder(ctx context.Context, tx pgx.Tx, o TicketOrderRow) (*TicketOrderRow, error) {
	return scanTkOrder(tx.QueryRow(ctx, `INSERT INTO ticket_order (event_id, tier_id, buyer_id, quantity, amount_minor, currency, status, reference, provider)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING `+strings.ReplaceAll(tkOrderCols, "o.", ""),
		o.EventID, o.TierID, o.BuyerID, o.Quantity, o.AmountMinor, o.Currency, "pending", o.Reference, o.Provider))
}

func TicketOrderByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*TicketOrderRow, error) {
	q := `SELECT ` + tkOrderCols + ` FROM ticket_order o WHERE o.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF o`
	}
	return scanTkOrder(tx.QueryRow(ctx, q, id))
}

func TicketOrderByReference(ctx context.Context, tx pgx.Tx, reference string, forUpdate bool) (*TicketOrderRow, error) {
	q := `SELECT ` + tkOrderCols + ` FROM ticket_order o WHERE o.reference = $1`
	if forUpdate {
		q += ` FOR UPDATE OF o`
	}
	return scanTkOrder(tx.QueryRow(ctx, q, reference))
}

func SetTicketCheckout(ctx context.Context, tx pgx.Tx, id, url, session string) error {
	_, err := tx.Exec(ctx, `UPDATE ticket_order SET checkout_url = $2, provider_session = nullif($3, '') WHERE id = $1`, id, url, session)
	return err
}

// SetTicketOrderProvider moves a pending order to another provider: Paystack's
// account refused its currency before any transaction existed.
func SetTicketOrderProvider(ctx context.Context, tx pgx.Tx, id, provider string) error {
	_, err := tx.Exec(ctx, `UPDATE ticket_order SET provider = $2 WHERE id = $1 AND status = 'pending'`, id, provider)
	return err
}

// TicketOrderSession is the provider's session of an order's hosted checkout ("" for none).
func TicketOrderSession(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var v *string
	err := tx.QueryRow(ctx, `SELECT provider_session FROM ticket_order WHERE id = $1`, id).Scan(&v)
	if v == nil {
		return "", translate(err)
	}
	return *v, translate(err)
}

// FailTicketOrder fails a pending order and gives its seats back; true when it did.
func FailTicketOrder(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var tier string
	var q int
	err := tx.QueryRow(ctx, `UPDATE ticket_order SET status = 'failed' WHERE id = $1 AND status = 'pending' RETURNING tier_id, quantity`, id).Scan(&tier, &q)
	if err == pgx.ErrNoRows {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	return true, ReleaseTier(ctx, tx, tier, q)
}

var ticketCodeEnc = base32.NewEncoding("23456789ABCDEFGHJKLMNPQRSTUVWXYZ").WithPadding(base32.NoPadding)

func newTicketCode() string {
	b := make([]byte, 8)
	_, _ = rand.Read(b)
	return ticketCodeEnc.EncodeToString(b)[:10]
}

// SettleTicketOrder marks a pending order paid and issues its tickets once; a paid order answers its tickets.
func SettleTicketOrder(ctx context.Context, tx pgx.Tx, id string) ([]model.TicketCode, error) {
	var n int
	var event, buyer string
	err := tx.QueryRow(ctx, `UPDATE ticket_order SET status = 'paid', paid_at = now() WHERE id = $1 AND status = 'pending' RETURNING quantity, event_id, buyer_id`, id).Scan(&n, &event, &buyer)
	switch {
	case err == pgx.ErrNoRows:
		return TicketsOfOrder(ctx, tx, id)
	case err != nil:
		return nil, err
	}
	for i := 0; i < n; i++ {
		if _, err := tx.Exec(ctx, `INSERT INTO ticket (order_id, event_id, buyer_id, code) VALUES ($1, $2, $3, $4)`, id, event, buyer, newTicketCode()); err != nil {
			return nil, err
		}
	}
	// A ticket holder is going.
	var state string
	remind := true
	err = tx.QueryRow(ctx, `SELECT state, remind FROM event_rsvp WHERE event_id = $1 AND account_id = $2`, event, buyer).Scan(&state, &remind)
	if err != nil && err != pgx.ErrNoRows {
		return nil, err
	}
	if state != "going" {
		if err := EventRsvpSet(ctx, tx, event, buyer, "going", remind); err != nil {
			return nil, err
		}
	}
	return TicketsOfOrder(ctx, tx, id)
}

func TicketsOfOrder(ctx context.Context, tx pgx.Tx, orderID string) ([]model.TicketCode, error) {
	rows, err := tx.Query(ctx, `SELECT id, code FROM ticket WHERE order_id = $1 ORDER BY created_at, id`, orderID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.TicketCode, error) {
		var t model.TicketCode
		return &t, r.Scan(&t.ID, &t.Code)
	})
}

// MyTickets lists the caller's tickets, newest first, with their order and event.
func MyTickets(ctx context.Context, tx pgx.Tx, buyerID string, offset, limit int) ([]model.MyTicket, error) {
	rows, err := tx.Query(ctx, `SELECT k.id, k.code, k.created_at, `+tkOrderCols+`, e.title, e.starts_at, e.ends_at, cm.object_key,
			t.id, t.event_id, t.name, t.price_minor, t.currency, t.quantity, t.sold,
			ha.id, ha.username, coalesce(hd.display_name, ha.display_name), ha.avatar_url, (hd.id IS NOT NULL AND hd.kind = 'designer'), coalesce(hd.verified, false)
		FROM ticket k JOIN ticket_order o ON o.id = k.order_id JOIN event e ON e.id = k.event_id JOIN event_ticket_tier t ON t.id = o.tier_id
		LEFT JOIN media cm ON cm.id = e.cover_media_id
		LEFT JOIN designer_profile hd ON hd.id = e.host_id LEFT JOIN account ha ON ha.id = coalesce(hd.account_id, e.organiser_id)
		WHERE k.buyer_id = $1 ORDER BY k.created_at DESC, k.id OFFSET $2 LIMIT $3`, buyerID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.MyTicket, error) {
		var m model.MyTicket
		var o TicketOrderRow
		var t model.TicketTier
		var hID, hUser, hName *string
		var hAvatar *string
		var hDesigner, hVerified bool
		if err := r.Scan(&m.Ticket.ID, &m.Ticket.Code, &m.CreatedAt,
			&o.ID, &o.Status, &o.Quantity, &o.AmountMinor, &o.Currency, &o.Reference, &o.EventID, &o.CreatedAt, &o.PaidAt, &o.TierID, &o.BuyerID, &o.Provider,
			&m.Event.Title, &m.Event.StartsAt, &m.Event.EndsAt, &m.Event.CoverKey,
			&t.ID, &t.EventID, &t.Name, &t.PriceMinor, &t.Currency, &t.Quantity, &t.Sold,
			&hID, &hUser, &hName, &hAvatar, &hDesigner, &hVerified); err != nil {
			return nil, err
		}
		t.Remaining = t.Quantity - t.Sold
		m.Order = o.TicketOrder
		m.Order.Tier = &t
		m.Event.ID = o.EventID
		if hID != nil {
			m.Event.Host = &model.PersonRef{ID: *hID, Username: *hUser, DisplayName: *hName, AvatarURL: hAvatar, IsDesigner: hDesigner, Verified: hVerified}
		}
		return &m, nil
	})
}

// EventSalesOf sums the paid orders of an event by tier.
func EventSalesOf(ctx context.Context, tx pgx.Tx, eventID string) (*model.EventSales, error) {
	tiers, err := TiersOfEvent(ctx, tx, eventID)
	if err != nil {
		return nil, err
	}
	out := &model.EventSales{ByTier: []model.TierSales{}}
	for _, t := range tiers {
		s := model.TierSales{Tier: t}
		if err := tx.QueryRow(ctx, `SELECT coalesce(sum(quantity), 0), coalesce(sum(amount_minor), 0) FROM ticket_order WHERE tier_id = $1 AND status = 'paid'`, t.ID).
			Scan(&s.Sold, &s.GrossMinor); err != nil {
			return nil, err
		}
		out.Sold += s.Sold
		out.GrossMinor += s.GrossMinor
		if out.Currency == "" {
			out.Currency = t.Currency
		}
		out.ByTier = append(out.ByTier, s)
	}
	return out, nil
}
