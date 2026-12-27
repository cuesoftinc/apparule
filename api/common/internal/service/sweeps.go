package service

import (
	"context"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// These run inside the sweep's system transaction (sweep package, §6.7).

// ResendCapture queues capture.ready again, once, for a capture whose result
// is overdue: the shared bus may have dropped it (X-11).
func (s *Services) ResendCapture(ctx context.Context, tx pgx.Tx, id string) error {
	row, err := repository.LockSession(ctx, tx, id)
	if err != nil {
		return err
	}
	if row.Status != "processing" || row.ResentAt != nil {
		return nil
	}
	if err := s.sendCaptureReady(ctx, tx, row, row.Attempt); err != nil {
		return err
	}
	now := s.Now()
	// sendCaptureReady restarted the clock; keep the original start so the
	// fail deadline still counts from the first send.
	return repository.UpdateSession(ctx, tx, id, repository.SessionUpdate{Status: "processing", ResentAt: &now, ProcessingSince: row.Processing})
}

// ExpireQuote cancels a quote left for 7 days (A-7) and tells both parties.
func (s *Services) ExpireQuote(ctx context.Context, tx pgx.Tx, id string) error {
	o, err := repository.LockOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	if err := s.move(ctx, tx, o, "cancelled", "system", repository.OrderChange{}); err != nil {
		return err
	}
	text := say("n.quote_expired", "order", o.OrderNumber)
	if err := s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change", text, nil); err != nil {
		return err
	}
	return s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change", text, nil)
}

// EscrowTimeout refunds an order paid 14 days ago and never started; the
// designer is told (order-lifecycle.md §1 "Escrow never waits forever").
func (s *Services) EscrowTimeout(ctx context.Context, tx pgx.Tx, id string) error {
	o, err := repository.LockOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	if err := s.move(ctx, tx, o, "refunded", "system", repository.OrderChange{}); err != nil {
		return err
	}
	if err := s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change",
		say("n.order_escrow_refunded", "order", o.OrderNumber), nil); err != nil {
		return err
	}
	if err := s.recordStrike(ctx, tx, o); err != nil {
		return err
	}
	return s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change",
		say("n.order_refunding", "order", o.OrderNumber), nil)
}

// recordStrike counts the refund against the designer (flows/designer.md §3);
// the third uncleared strike in 90 days pauses their posts until staff clear it.
func (s *Services) recordStrike(ctx context.Context, tx pgx.Tx, o *repository.OrderRow) error {
	strikes, err := repository.RecordDesignerStrike(ctx, tx, o.Designer.ID, o.ID)
	if err != nil || strikes < repository.StrikesBeforePause {
		return err
	}
	opened, err := repository.PauseDesigner(ctx, tx, o.Designer.ID)
	if err != nil || !opened {
		return err
	}
	return s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change",
		say("n.designer_paused"), nil)
}

// ClearDesignerPause is staff lifting a designer's pause and clearing the
// strikes that caused it.
func (s *Services) ClearDesignerPause(ctx context.Context, p *Principal, username string) error {
	if !p.IsStaff {
		return newErr(http.StatusForbidden, "forbidden", "Clearing a pause is staff-only")
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		designer, err := repository.AccountIDByUsername(ctx, tx, username)
		if err != nil {
			return err
		}
		if err := refuseOwnCase(p, designer); err != nil {
			return err
		}
		cleared, err := repository.ClearDesignerStrikes(ctx, tx, username, p.AccountID)
		if err != nil {
			return err
		}
		if !cleared {
			return conflict("not_paused", "This designer is not paused")
		}
		return nil
	})
}

// PausedDesigners lists the paused designers for staff.
func (s *Services) PausedDesigners(ctx context.Context, p *Principal, pg Paging) (any, error) {
	if !p.IsStaff {
		return nil, newErr(http.StatusForbidden, "forbidden", "The paused list is staff-only")
	}
	var list []model.PausedDesigner
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		list, err = repository.PausedDesigners(ctx, tx, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// AutoConfirm delivers an order shipped 14 days ago (A-7).
func (s *Services) AutoConfirm(ctx context.Context, tx pgx.Tx, id string) error {
	o, err := repository.LockOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	if o.Status != "shipped" {
		return nil // disputed or moved on since the lookup: the clock never releases it
	}
	return s.deliver(ctx, tx, o, "system")
}

// Remind sends a reminder once per kind: the customer's T+7 and T+12
// delivery reminders, the quote's T-2d expiry reminder, and the designer's
// due_at and due_at+7 reminders on an order not yet shipped.
func (s *Services) Remind(ctx context.Context, tx pgx.Tx, id, kind string) error {
	done, err := repository.HasOrderEvent(ctx, tx, id, kind)
	if err != nil || done {
		return err
	}
	o, err := repository.GetOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	to, noteKind := o.CustomerAccountID, "status_change"
	text := say("n.reminder_arrival", "order", o.OrderNumber)
	switch kind {
	case "quote_reminder":
		text = say("n.reminder_quote", "order", o.OrderNumber)
		noteKind = "quote"
	case "due_reminder", "due_reminder_7":
		if o.Status != "paid" && o.Status != "in_progress" {
			return nil // shipped or closed since the lookup
		}
		to = o.DesignerAccountID
		text = say("n.reminder_due", "order", o.OrderNumber)
		if kind == "due_reminder_7" {
			text = say("n.reminder_due_week", "order", o.OrderNumber)
		}
	}
	if _, _, err := repository.AddOrderEvent(ctx, tx, id, kind, "system"); err != nil {
		return err
	}
	return s.partyNote(ctx, tx, o, to, noteKind, text, nil)
}

// OpenRefund opens the shopper's one-tap refund on an order 14 days past its
// due_at and not shipped (order-lifecycle.md §1), once, and tells both sides.
func (s *Services) OpenRefund(ctx context.Context, tx pgx.Tx, id string) error {
	o, err := repository.LockOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	if o.Status != "paid" && o.Status != "in_progress" || refundOpen(o) {
		return nil
	}
	if _, _, err := repository.AddOrderEvent(ctx, tx, id, "refund_open", "system"); err != nil {
		return err
	}
	if err := s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change",
		say("n.refund_open_customer", "order", o.OrderNumber), nil); err != nil {
		return err
	}
	return s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change",
		say("n.refund_open_designer", "order", o.OrderNumber), nil)
}

// PayoutRetryAfter is how long a delivered order's payment may stay held, and
// between one retry and the next, before the payout is sent again; PayoutRetries
// bounds the attempts, after which the order waits for a human (payment_outcome
// rows flagged payout_failed). A payout waiting for available money has its own
// limit, PayoutBalanceRetryFor.
const (
	PayoutRetryAfter = 6 * time.Hour
	PayoutRetries    = 5
	// PayoutBalanceRetryFor is how long after the delivery a payout is still retried while Stripe says the card money is
	// not available yet; a human is told after PayoutPendingAfter.
	PayoutBalanceRetryFor = 14 * 24 * time.Hour
	// PayoutPendingAfter is how long a transfer the provider accepted may stay unfinished before a human is told.
	// Live Paystack payouts are automatic but land the next working day, so a pending transfer is normal for a
	// weekend; 72 hours covers it. A transfer waiting for an OTP, or failed, is raised at once instead.
	PayoutPendingAfter = 72 * time.Hour
)

// FlagStalePayouts raises, once each, the payouts whose transfer is still not final after PayoutPendingAfter.
func (s *Services) FlagStalePayouts(ctx context.Context, tx pgx.Tx) (int, error) {
	orders, err := repository.FlagStalePayouts(ctx, tx, PayoutPendingAfter)
	if err != nil {
		return 0, err
	}
	for _, id := range orders {
		slog.Error("money needs attention", "step", "sweep.payouts", "kind", "payout_released", "request_id", id, "reason", "transfer_pending_timeout")
	}
	return len(orders), nil
}

// RetryPayout asks commerce again to release the payment of a delivered order
// whose payout failed or never arrived (a designer who added a payout account
// after the delivery, a provider that was down). The provider references derive
// from the order, so a payout that had gone out is not paid twice.
func (s *Services) RetryPayout(ctx context.Context, tx pgx.Tx, id string) error {
	o, err := repository.LockOrder(ctx, tx, id)
	if err != nil {
		return err
	}
	if o.Status != "delivered" || o.Payment == nil || o.Payment.State != "held" {
		return nil
	}
	if payoutQueued(o) {
		return repository.QueuePayout(ctx, tx, id)
	}
	if err := repository.UnqueuePayout(ctx, tx, id); err != nil {
		return err
	}
	eventID, at, err := repository.AddOrderEvent(ctx, tx, id, "payout_retry", "system")
	if err != nil {
		return err
	}
	return s.publishTransition(ctx, tx, o, "delivered", "delivered", "system", eventID, at)
}

// OnCarrierDelivered records a tracked delivery for the auto-release clock;
// the shipping work calls it when a carrier's delivered event arrives.
func (s *Services) OnCarrierDelivered(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	return repository.RecordCarrierDelivery(ctx, tx, id, at)
}
