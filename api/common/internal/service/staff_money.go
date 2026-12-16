package service

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Money outcomes that need a human (deploy-runbook §10):
// staff read the list and close each one with a note.

// MoneyOutcomes is GET /moderation/money (staff only): the outcomes nobody has resolved, longest waiting first.
func (s *Services) MoneyOutcomes(ctx context.Context, p *Principal, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	var list []model.StaffMoneyOutcome
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		list, err = repository.UnresolvedMoney(ctx, tx, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// ResolveMoneyInput is POST /moderation/money/{id}/resolve: what was done about it, 1 to 500 characters.
type ResolveMoneyInput struct {
	Note string `json:"note"`
}

// ResolveMoney is POST /moderation/money/{id}/resolve (staff only): it records who closed the outcome and why.
func (s *Services) ResolveMoney(ctx context.Context, p *Principal, id string, in ResolveMoneyInput) (*model.StaffMoneyOutcome, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	note := strings.TrimSpace(in.Note)
	if n := len([]rune(note)); n < 1 || n > 500 {
		return nil, invalid("note must be 1-500 characters")
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.StaffMoneyOutcome
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		out, err = repository.ResolveMoney(ctx, tx, id, p.AccountID, note)
		return err
	})
	if errors.Is(err, repository.ErrMoneyResolved) {
		return nil, newErr(http.StatusConflict, "already_resolved", "This money outcome was already resolved")
	}
	return out, err
}

// ResendPayoutResult is what POST /moderation/money/{id}/resend-payout answers.
type ResendPayoutResult struct {
	OrderID   string `json:"order_id"`
	Attempt   int    `json:"attempt"`
	Reference string `json:"reference"`
}

// ResendPayout is POST /moderation/money/{id}/resend-payout (staff only): a failed payout of a delivered order is sent
// again, as a new transfer under a new reference (po_<request>_<n>). In one transaction it
//   - takes the payout from failed to its next attempt (only a failed payout begins one, so a double click does nothing),
//   - reverses the failed attempt's ledger lines with compensating entries and puts the payment back to held, when the
//     attempt had been booked, so the new payout_released books the payout once and the ledger nets to one payout,
//   - records an audit event, closes the queue items of the dead attempt, and asks commerce to pay again.
func (s *Services) ResendPayout(ctx context.Context, p *Principal, id string) (*ResendPayoutResult, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var out *ResendPayoutResult
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		requestID, err := repository.OutcomeRequest(ctx, tx, id)
		if err != nil {
			return err
		}
		o, err := repository.LockOrder(ctx, tx, requestID)
		if err != nil {
			return err
		}
		if o.Status != "delivered" || o.Payment == nil || (o.Payment.State != "released" && o.Payment.State != "held") ||
			o.Payment.Chargeback == "open" || o.Payment.Chargeback == "lost" {
			return conflict("payout_not_resendable", "This order's payout cannot be resent")
		}
		attempt, ok, err := repository.BeginPayoutResend(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if !ok {
			return conflict("payout_not_failed", "This payout is not failed, or was already resent")
		}
		if o.Payment.State == "released" {
			if _, err := repository.ReversePayoutLedger(ctx, tx, o.ID, p.AccountID, attempt); err != nil {
				return err
			}
			if err := repository.SetPaymentState(ctx, tx, o.ID, "held", nil, nil); err != nil {
				return err
			}
		}
		if err := repository.CloseFailedPayoutItems(ctx, tx, o.ID, p.AccountID, "payout resent as attempt "+strconv.Itoa(attempt)); err != nil {
			return err
		}
		eventID, at, err := repository.AddOrderEvent(ctx, tx, o.ID, "payout_resend", "moderator")
		if err != nil {
			return err
		}
		slog.Info("payout resent by staff", "step", "staff.resend_payout", "request_id", o.ID, "staff_id", p.AccountID, "attempt", attempt)
		fresh, err := repository.GetOrder(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if err := s.publishTransition(ctx, tx, fresh, "delivered", "delivered", "moderator", eventID, at); err != nil {
			return err
		}
		out = &ResendPayoutResult{OrderID: o.ID, Attempt: attempt, Reference: payoutReference(o.ID, attempt)}
		return nil
	})
	return out, err
}

// payoutReference is commerce's transfer reference for an attempt: po_<request id hex>, then _<n> from the first resend.
func payoutReference(requestID string, attempt int) string {
	ref := "po_" + strings.ReplaceAll(requestID, "-", "")
	if attempt > 0 {
		ref += "_" + strconv.Itoa(attempt)
	}
	return ref
}
