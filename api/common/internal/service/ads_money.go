package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// adCheckoutOf is the checkout of a pending charge, the same shape as an order's.
func (s *Services) adCheckoutOf(p *Principal, ch *repository.AdChargeRow) model.AdCheckoutBody {
	body := model.AdCheckoutBody{Provider: ch.Provider, Reference: ch.Reference, AmountMinor: ch.AmountMinor, Currency: ch.Currency, Email: p.Email}
	if ch.Provider == "paystack" {
		body.PublicKey = s.Config.Paystack.PublicKey
	} else {
		body.PublicKey = s.Config.Ads.StripePublicKey
	}
	return body
}

// PayAdCampaign starts the checkout of an approved campaign: the whole
// budget up front, so a rejected creative is never charged (D76); or, on a
// paid campaign with a raised budget, the top-up. commerce settles it.
func (s *Services) PayAdCampaign(ctx context.Context, p *Principal, id, key string) (*model.AdCheckout, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	id, err := adID(id)
	if err != nil {
		return nil, err
	}
	var row *repository.AdCampaignRow
	var charge *repository.AdChargeRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if c.AccountID != p.AccountID {
			return repository.ErrNotFound
		}
		row = c
		if key != "" {
			// The same key returns the checkout it already made.
			ch, err := repository.AdChargeByKey(ctx, tx, c.ID, key)
			if err == nil {
				if ch.State != "pending" {
					return conflict("payment_not_pending", "This payment is not pending")
				}
				charge = ch
				return nil
			}
			if !errors.Is(err, repository.ErrNotFound) {
				return err
			}
		}
		kind, amount := "budget", c.BudgetMinor
		switch {
		case c.Status == "approved" && c.PaidAt == nil:
		case c.PaidAt != nil && isPaidLive(c.Status) && c.PendingBudgetMinor != nil && *c.PendingBudgetMinor > c.BudgetMinor:
			kind, amount = "top_up", *c.PendingBudgetMinor-c.BudgetMinor
		case c.PaidAt != nil && isPaidLive(c.Status):
			return conflict("payment_not_pending", "Nothing is waiting to be paid")
		default:
			return conflict("campaign_not_approved", "Waiting for review")
		}
		if !c.EndsAt.After(s.Now()) {
			return conflict("campaign_not_approved", "This campaign's dates have passed")
		}
		provider := s.adProvider(c.Currency)
		if !s.adProviderAvailable(provider) {
			return newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available for this currency yet")
		}
		n, err := repository.CountAdCharges(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		var k *string
		if key != "" {
			k = &key
		}
		charge, err = repository.InsertAdCharge(ctx, tx, repository.AdChargeRow{
			CampaignID: c.ID, Kind: kind, Provider: provider, AmountMinor: amount, Currency: c.Currency, IdempotencyKey: k,
			Reference: fmt.Sprintf("adc_%s_%d", strings.ReplaceAll(c.ID, "-", ""), n+1)})
		return err
	})
	if err != nil {
		return nil, err
	}
	return &model.AdCheckout{Campaign: s.adOut(ctx, row), Checkout: s.adCheckoutOf(p, charge)}, nil
}

// VerifyAdPayment is POST /ads/campaigns/{id}/verify-payment: the advertiser's
// return reference is checked with Paystack from here and a success goes to
// commerce as a provider event, exactly as for an order.
func (s *Services) VerifyAdPayment(ctx context.Context, p *Principal, id, reference string) (string, error) {
	if len(reference) < 5 || len(reference) > 100 || !strings.HasPrefix(reference, "adc_") {
		return "", invalid("Invalid payment reference")
	}
	if _, err := s.adsEligible(ctx, p); err != nil {
		return "", err
	}
	id, err := adID(id)
	if err != nil {
		return "", err
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, false)
		if err != nil {
			return err
		}
		if c.AccountID != p.AccountID {
			return repository.ErrNotFound
		}
		ch, err := repository.AdChargeByReference(ctx, tx, reference, false)
		if err != nil {
			return err
		}
		if ch.CampaignID != c.ID || ch.State != "pending" || ch.Provider != "paystack" {
			return conflict("payment_not_pending", "This payment is not pending")
		}
		claimed, err := repository.ClaimAdChargeVerification(ctx, tx, reference, time.Minute)
		if err != nil {
			return err
		}
		if !claimed {
			return rateLimited(time.Minute, "Payment verification is already in progress")
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	data, err := s.verifyReference(ctx, reference)
	if err != nil {
		slog.WarnContext(ctx, "Paystack ad transaction verification failed", "reference", reference, "error", err)
		return "", newErr(http.StatusBadGateway, "provider_unavailable", "Payment status could not be confirmed")
	}
	if data.Reference != reference {
		return "", conflict("payment_reference_mismatch", "Payment reference did not match")
	}
	if data.Status != "success" {
		return "pending", nil
	}
	if err := s.enqueueVerified(ctx, data); err != nil {
		return "", err
	}
	return "verification_started", nil
}

// adChargeLookup is what common attaches to a provider event for an ad: the
// charge the adc_ reference names (a lookup, not a decision).
func adChargeLookup(ctx context.Context, tx pgx.Tx, reference string) (map[string]any, error) {
	ch, err := repository.AdChargeByReference(ctx, tx, reference, false)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, false)
	if err != nil {
		return nil, err
	}
	out := map[string]any{"campaign_id": c.ID, "charge_id": ch.ID, "campaign_status": c.Status,
		"payment": money{Amount: ch.AmountMinor, Currency: ch.Currency}, "reference": ch.Reference}
	if ch.ProviderRef != nil {
		out["provider_ref"] = *ch.ProviderRef
	}
	return out, nil
}

// VerifyPendingAdCharges is the sweep's bounded check of ad checkouts nobody
// returned from; transient answers leave the charge for a later pass.
func (s *Services) VerifyPendingAdCharges(ctx context.Context, limit int) (checked int, err error) {
	if s.Config.Paystack.SecretKey == "" {
		return 0, nil
	}
	var refs []string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		refs, err = repository.PendingAdChargeReferences(ctx, tx, limit)
		return err
	}); err != nil {
		return 0, err
	}
	for _, ref := range refs {
		claimed := false
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
			claimed, err = repository.ClaimAdChargeVerification(ctx, tx, ref, 30*time.Minute)
			return err
		}); err != nil || !claimed {
			continue
		}
		data, err := s.verifyReference(ctx, ref)
		if err != nil {
			slog.WarnContext(ctx, "ad charge verification failed", "step", "sweep", "reference", ref, "error", err)
			continue
		}
		checked++
		if data.Reference == ref && data.Status == "success" {
			if err := s.enqueueVerified(ctx, data); err != nil {
				slog.WarnContext(ctx, "ad charge hand-off failed", "step", "sweep", "reference", ref, "error", err)
			}
		}
	}
	return checked, nil
}

// ── commerce's decisions on ad money (payments.outcome, ad_* kinds) ─────

func (s *Services) onAdOutcome(ctx context.Context, tx pgx.Tx, m outcomeMsg, raw json.RawMessage) error {
	if m.CampaignID == nil || m.AdAmount == nil {
		return errors.New("incomplete ad outcome")
	}
	fresh, err := repository.RecordAdOutcome(ctx, tx, m.OutcomeID, m.Kind, *m.CampaignID, m.Reason, raw)
	if err != nil {
		return err
	}
	if m.ProviderEventID != nil {
		if err := repository.MarkProviderEvent(ctx, tx, *m.ProviderEventID, m.Kind); err != nil {
			return err
		}
	}
	if !fresh {
		return nil
	}
	switch m.Kind {
	case "ad_charge_rejected":
		slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
			"campaign_id", *m.CampaignID, "reason", deref(m.Reason))
		if m.Reference != nil {
			if ch, err := repository.AdChargeByReference(ctx, tx, *m.Reference, true); err == nil && ch.State == "pending" {
				return repository.SetAdChargeState(ctx, tx, ch.ID, "failed", nil, nil)
			}
		}
		return nil
	case "ad_refund_failed":
		slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
			"campaign_id", *m.CampaignID, "reason", deref(m.Reason))
		return nil
	case "ad_charge_settled":
		return s.settleAdCharge(ctx, tx, m)
	case "ad_refund_issued":
		return s.settleAdRefund(ctx, tx, m)
	}
	return nil
}

func adRefundNeeded(ctx context.Context, tx pgx.Tx, m outcomeMsg, reason string) error {
	slog.Error("ad charge settled that escrow must not hold; refund needed", "step", "payments.outcome",
		"campaign_id", *m.CampaignID, "outcome_id", m.OutcomeID, "reason", reason)
	return repository.FlagOutcome(ctx, tx, m.OutcomeID, "refund_needed", reason)
}

// settleAdCharge books the escrow of a charge that matches the checkout it was
// started for. Any other charge is money escrow must not hold: it is flagged
// for a human to refund and nothing is booked.
func (s *Services) settleAdCharge(ctx context.Context, tx pgx.Tx, m outcomeMsg) error {
	if m.Reference == nil {
		return adRefundNeeded(ctx, tx, m, "unknown_reference")
	}
	ch, err := repository.AdChargeByReference(ctx, tx, *m.Reference, true)
	if errors.Is(err, repository.ErrNotFound) || (err == nil && ch.CampaignID != *m.CampaignID) {
		return adRefundNeeded(ctx, tx, m, "unknown_reference")
	}
	if err != nil {
		return err
	}
	if ch.State != "pending" {
		return adRefundNeeded(ctx, tx, m, "duplicate_charge")
	}
	if ch.AmountMinor != m.AdAmount.Amount {
		return adRefundNeeded(ctx, tx, m, "amount_mismatch")
	}
	if ch.Currency != m.AdAmount.Currency {
		return adRefundNeeded(ctx, tx, m, "currency_mismatch")
	}
	c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, true)
	if err != nil {
		return err
	}
	payable := (ch.Kind == "budget" && c.Status == "approved" && c.PaidAt == nil) || (ch.Kind == "top_up" && c.PaidAt != nil && isPaidLive(c.Status))
	if !payable {
		return adRefundNeeded(ctx, tx, m, "campaign_not_payable")
	}
	if err := repository.AppendAdLedger(ctx, tx, m.OutcomeID, c.ID, m.AdAmount.Currency, m.Ledger); err != nil {
		return err
	}
	if err := repository.SetAdChargeState(ctx, tx, ch.ID, "held", m.ProviderRef, nil); err != nil {
		return err
	}
	if _, err := repository.InsertAdReceipt(ctx, tx, c.ID, ch.ID, ch.AmountMinor, ch.Currency); err != nil {
		return err
	}
	if ch.Kind == "budget" {
		now := s.Now()
		c.PaidAt = &now
		c.Status = liveStatus(c, now)
	} else {
		c.BudgetMinor += ch.AmountMinor
		if c.PendingBudgetMinor != nil && *c.PendingBudgetMinor <= c.BudgetMinor {
			c.PendingBudgetMinor = nil
		}
	}
	return repository.SaveAdCampaign(ctx, tx, c)
}

func (s *Services) settleAdRefund(ctx context.Context, tx pgx.Tx, m outcomeMsg) error {
	c, err := repository.GetAdCampaign(ctx, tx, *m.CampaignID, true)
	if err != nil {
		return err
	}
	if err := repository.AppendAdLedger(ctx, tx, m.OutcomeID, c.ID, m.AdAmount.Currency, m.Ledger); err != nil {
		return err
	}
	charges, err := repository.SettledAdCharges(ctx, tx, c.ID)
	if err != nil {
		return err
	}
	left := m.AdAmount.Amount
	for _, ch := range charges {
		if left <= 0 {
			break
		}
		if m.Reference != nil && ch.Reference != *m.Reference {
			continue
		}
		take := min(left, ch.AmountMinor-ch.RefundedMinor)
		if take <= 0 {
			continue
		}
		refunded := ch.RefundedMinor + take
		state := "partly_refunded"
		if refunded == ch.AmountMinor {
			state = "refunded"
		}
		if err := repository.SetAdChargeState(ctx, tx, ch.ID, state, nil, &refunded); err != nil {
			return err
		}
		left -= take
	}
	shown := adMoney(m.AdAmount.Amount, m.AdAmount.Currency)
	return notify(ctx, tx, note{To: c.AccountID, Kind: "ad_ended", PayloadRef: c.ID, RefKind: "campaign", Money: m.AdAmount,
		Text: fmt.Sprintf("%s of unspent budget was refunded for %s", shown, c.Name), Email: true})
}

// ── commerce's word on a campaign (ads.campaign_state) ──────────────────

type adStateMsg struct {
	CampaignID string `json:"campaign_id"`
	State      string `json:"state"`
	Spent      struct {
		Total money `json:"total"`
		Feed  int64 `json:"feed"`
		Story int64 `json:"story"`
	} `json:"spent"`
	AsOf time.Time `json:"as_of"`
}

// OnAdsCampaignState stores what commerce says about a campaign's budget.
// common only reads it (D77): serving needs `active`, and the spend is written
// back into the rollups so spent_minor equals their sum and never passes the
// budget. The totals are cumulative, so a replay or an old message changes nothing.
func (s *Services) OnAdsCampaignState(ctx context.Context, raw json.RawMessage) error {
	var m adStateMsg
	if err := json.Unmarshal(raw, &m); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, m.CampaignID, true)
		if errors.Is(err, repository.ErrNotFound) {
			slog.Warn("campaign state for an unknown campaign", "step", "ads.campaign_state", "campaign_id", m.CampaignID)
			return nil
		}
		if err != nil {
			return err
		}
		if c.PaidAt == nil {
			slog.Error("campaign state for an unpaid campaign ignored", "step", "ads.campaign_state", "campaign_id", c.ID)
			return nil
		}
		applied, err := repository.ClaimAdCommerceState(ctx, tx, c.ID, m.State, m.AsOf)
		if err != nil || !applied {
			return err
		}
		c.CommerceState = m.State
		feedSpent, storySpent, err := repository.AdSpendTotals(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		if err := repository.AddAdSpend(ctx, tx, c.ID, ads.PlacementFeed, m.Spent.Feed-feedSpent); err != nil {
			return err
		}
		if err := repository.AddAdSpend(ctx, tx, c.ID, ads.PlacementStory, m.Spent.Story-storySpent); err != nil {
			return err
		}
		c.SpentMinor = min(max(c.SpentMinor, m.Spent.Total.Amount), c.BudgetMinor)
		switch {
		case m.State == "budget_used" && (c.Status == "active" || c.Status == "paused" || c.Status == "scheduled"):
			c.Status, c.PausedReason = "budget_used", nil
			if err := s.adNote(ctx, tx, c, "ad_budget_used", fmt.Sprintf("%s has used its whole budget", c.Name)); err != nil {
				return err
			}
		case m.State == "active" && c.Status == "budget_used" && c.EndsAt.After(s.Now()):
			c.Status = liveStatus(c, s.Now())
		}
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}
