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
		parties, err := repository.MoneyOutcomeParties(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := refuseOwnCase(p, parties...); err != nil {
			return err
		}
		// The order first, as an outcome being applied takes them, so the two never wait for each other; its lock also
		// keeps the sweep from asking in between.
		orderID, err := repository.OutcomeRequest(ctx, tx, id)
		if err == nil {
			_, err = repository.LockOrder(ctx, tx, orderID)
		}
		if err != nil && !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		out, err = repository.ResolveMoney(ctx, tx, id, p.AccountID, note)
		if err != nil || out.OrderID == nil || (out.Kind != "payout_failed" && (out.Kind != "mismatch" || deref(out.Reason) != "transfer_failed")) {
			return err
		}
		// Closing a failed payout says it is settled by hand, so nothing may still be on its way to pay it.
		if err := refuseWhilePayoutAsked(ctx, tx, *out.OrderID); err != nil {
			return err
		}
		return repository.SettleFailedPayoutItems(ctx, tx, *out.OrderID, p.AccountID, note)
	})
	if errors.Is(err, repository.ErrMoneyResolved) {
		return nil, newErr(http.StatusConflict, "already_resolved", "This money outcome was already resolved")
	}
	return out, err
}

// refuseWhilePayoutAsked refuses a staff decision on a payout while a request for it has no answer: it may still pay.
func refuseWhilePayoutAsked(ctx context.Context, tx pgx.Tx, orderID string) error {
	pending, err := repository.PayoutAskPending(ctx, tx, orderID, PayoutRetryAfter)
	if err != nil {
		return err
	}
	if pending {
		return conflict("payout_ask_pending", "This payout was just asked for again and has no answer yet: try again later")
	}
	return nil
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
	// First read, then ask the provider, then act: a transfer that may have gone out must never be paid twice.
	var requestID string
	var o *repository.OrderRow
	var failure string
	var attempt int
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if requestID, err = repository.OutcomeRequest(ctx, tx, id); err != nil {
			return err
		}
		if o, err = repository.GetOrder(ctx, tx, requestID); err != nil {
			return err
		}
		if err := refuseOwnCase(p, o.CustomerAccountID, o.DesignerAccountID); err != nil {
			return err
		}
		var resends int
		var state string
		state, failure, resends, err = repository.PayoutFailure(ctx, tx, requestID)
		if state != "failed" {
			return conflict("payout_not_failed", "This payout is not failed, or was already resent")
		}
		attempt = resends + 1
		return err
	})
	if err != nil {
		return nil, err
	}
	if !repository.IsDefinitiveFailure(failure) {
		return nil, conflict("payout_check_provider_first", "This payout may have gone out: check the transfer at the provider before anything is sent again")
	}
	if err := s.requireNoLiveTransfer(ctx, o, attempt); err != nil {
		return nil, err
	}
	var out *ResendPayoutResult
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		o, err := repository.LockOrder(ctx, tx, requestID)
		if err != nil {
			return err
		}
		if o.Status != "delivered" || o.Payment == nil || (o.Payment.State != "released" && o.Payment.State != "held") ||
			o.Payment.Chargeback == "open" || o.Payment.Chargeback == "lost" {
			return conflict("payout_not_resendable", "This order's payout cannot be resent")
		}
		// The sweep may have asked for this payout a moment ago, under the attempt being given up: wait for its answer.
		if err := refuseWhilePayoutAsked(ctx, tx, o.ID); err != nil {
			return err
		}
		attempt, previous, ok, err := repository.BeginPayoutResend(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if !ok {
			return conflict("payout_not_failed", "This payout is not failed, or was already resent")
		}
		if o.Payment.State == "released" {
			// The failed attempt was booked: its entries are reversed or the resend is abandoned (the transaction rolls
			// back), never sent on top of a payout the ledger still holds.
			reversed, err := repository.ReversePayoutLedger(ctx, tx, o.ID, previous, p.AccountID, attempt)
			if err != nil {
				return err
			}
			if !reversed {
				return conflict("payout_not_resendable", "The failed attempt's ledger entries could not be found to reverse")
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

// requireNoLiveTransfer asks the provider about every earlier attempt's reference and refuses unless each is absent
// or final and sent no money: a transfer that exists and is pending, waiting for an OTP, received or successful may
// still pay the designer. When the provider cannot be asked the answer is no.
func (s *Services) requireNoLiveTransfer(ctx context.Context, o *repository.OrderRow, attempt int) error {
	stripe := payoutRecipient(o)["provider"] == "stripe"
	for k := 0; k < attempt; k++ {
		ref := payoutReference(o.ID, k)
		var status string
		var found bool
		var err error
		if stripe {
			status, found, err = s.stripeTransferStatus(ctx, ref)
		} else {
			status, found, err = s.paystackTransferStatus(ctx, ref)
		}
		if err != nil {
			slog.Warn("payout resend: provider lookup failed", "step", "staff.resend_payout", "request_id", o.ID, "reference", ref, "error", err)
			return newErr(http.StatusBadGateway, "provider_check_failed", "Couldn't check the earlier transfer at the provider; try again")
		}
		if found && !finalNotSent(status) {
			return conflict("previous_transfer_live", "The earlier transfer exists at the provider ("+status+") and may still pay; settle it there first")
		}
	}
	return nil
}

// finalNotSent says a transfer's status at the provider is final and sent no money.
func finalNotSent(status string) bool {
	switch strings.ToLower(status) {
	case "failed", "reversed", "abandoned", "rejected", "blocked":
		return true
	}
	return false
}

// payoutReference is commerce's transfer reference for an attempt: po_<request id hex>, then _<n> from the first resend.
func payoutReference(requestID string, attempt int) string {
	ref := "po_" + strings.ReplaceAll(requestID, "-", "")
	if attempt > 0 {
		ref += "_" + strconv.Itoa(attempt)
	}
	return ref
}
