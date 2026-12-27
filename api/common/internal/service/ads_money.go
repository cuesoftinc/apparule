package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// adCheckoutOf is the checkout of a pending charge, the same shape as an order's.
func (s *Services) adCheckoutOf(p *Principal, ch *repository.AdChargeRow) model.AdCheckoutBody {
	body := model.AdCheckoutBody{Provider: ch.Provider, Reference: ch.Reference, AmountMinor: ch.AmountMinor + ch.VatMinor, BudgetMinor: ch.AmountMinor + ch.CreditMinor,
		CreditMinor: ch.CreditMinor, Currency: ch.Currency, Email: p.Email,
		VAT: &model.AdVat{RateBps: ch.VatRateBps, AmountMinor: ch.VatMinor, Reason: ch.VatReason}}
	if creditOnly(ch.Provider) {
		// The credit pays all of it: nothing for a provider to take.
		body.AmountMinor, body.BudgetMinor, body.CreditMinor = 0, ch.AmountMinor, ch.AmountMinor
	}
	if ch.CheckoutURL != nil {
		body.URL = *ch.CheckoutURL
	}
	if ch.Provider == "paystack" {
		body.PublicKey = s.Config.Paystack.PublicKey
	}
	if appleOnly(ch.Provider) {
		body.AppAccountToken = ch.ID
		if t, ok := iap.ByBudget(ch.AmountMinor); ok {
			body.ProductID = t.ProductID
		}
	}
	return body
}

// PayAdCampaign starts the checkout of an approved campaign: the whole
// budget up front, so a rejected creative is never charged (D76); or, on a
// paid campaign with a raised budget, the top-up. commerce settles it.
func (s *Services) PayAdCampaign(ctx context.Context, p *Principal, id, key string) (*model.AdCheckout, error) {
	return s.PayAdCampaignFor(ctx, p, id, key, "")
}

// PayAdCampaignFor is PayAdCampaign as a build published through store makes
// it: the iOS build (app_store) pays with Apple In-App Purchase, a fixed tier
// in USD with no VAT line; every other caller pays through Paystack or Stripe.
func (s *Services) PayAdCampaignFor(ctx context.Context, p *Principal, id, key, store string) (*model.AdCheckout, error) {
	if err := s.refuseReviewSignUp(p, reviewSignUpBuy); err != nil {
		return nil, err
	}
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
		if owed, err := repository.AdCreditDebtOpen(ctx, tx, c.AccountID); err != nil {
			return err
		} else if owed {
			return conflict("promotion_debt", "Apple refunded promotion credit that was already spent. Returned credit pays it first; new promotions wait until then")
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
		// Promotion credit pays first, wherever it was earned (R112).
		avail, err := s.creditAvailable(ctx, tx, c.AccountID, c.Currency, c.ID)
		if err != nil {
			return err
		}
		credit, cash := splitCredit(avail, amount, storeIsApple(store))
		vat := c.Vat(cash)
		switch {
		case cash == 0:
			provider, vat = creditProvider, model.AdVat{Reason: creditVATReason}
		case storeIsApple(store):
			if _, err := s.appleTier(c, cash); err != nil {
				return err
			}
			provider, vat = appleProvider, model.AdVat{Reason: appleVATReason}
		case !s.adProviderAvailable(provider):
			return newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available for this currency yet")
		}
		if cash == 0 {
			cash, credit = amount, 0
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
			CampaignID: c.ID, Kind: kind, Provider: provider, AmountMinor: cash, CreditMinor: credit, Currency: c.Currency, IdempotencyKey: k,
			VatMinor: vat.AmountMinor, VatRateBps: vat.RateBps, VatReason: vat.Reason,
			Reference: fmt.Sprintf("adc_%s_%d", strings.ReplaceAll(c.ID, "-", ""), n+1)})
		return err
	})
	if err != nil {
		return nil, err
	}
	if creditOnly(charge.Provider) && charge.State == "pending" {
		if err := s.enqueueCreditPaid(ctx, charge); err != nil {
			return nil, err
		}
	}
	if charge.CheckoutURL == nil && !appleOnly(charge.Provider) && !creditOnly(charge.Provider) {
		page, session, err := s.startAdCheckout(ctx, p, row, charge)
		if err != nil {
			slog.WarnContext(ctx, "ad checkout could not start", "step", "ads.pay", "provider", charge.Provider, "error", err)
			return nil, newErr(http.StatusBadGateway, "provider_unavailable", "Payment is not available right now. Try again.")
		}
		if err := s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetAdChargeCheckout(ctx, tx, charge.ID, page, session) }); err != nil {
			return nil, err
		}
		charge.CheckoutURL, charge.ProviderSession = &page, &session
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
	var provider, session string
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
		if ch.CampaignID != c.ID || ch.State != "pending" {
			return conflict("payment_not_pending", "This payment is not pending")
		}
		provider, session = ch.Provider, deref(ch.ProviderSession)
		if creditOnly(provider) {
			return nil
		}
		// Stripe's session read is cheap and the app polls it every few seconds.
		window := time.Minute
		if ch.Provider == "stripe" {
			window = 2 * time.Second
		}
		claimed, err := repository.ClaimAdChargeVerification(ctx, tx, reference, window)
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
	if creditOnly(provider) {
		return "pending", nil // settled by the event queued when it was paid
	}
	if provider == "stripe" {
		return s.verifyStripeAd(ctx, reference, session)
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
	feed, story, err := repository.AdSpendTotals(ctx, tx, c.ID)
	if err != nil {
		return nil, err
	}
	out := map[string]any{"campaign_id": c.ID, "charge_id": ch.ID, "campaign_status": c.Status,
		"spent":   map[string]int64{"total": min(max(c.SpentMinor, feed+story), c.BudgetMinor), "feed": feed, "story": story},
		"payment": money{Amount: ch.AmountMinor, Currency: ch.Currency}, "vat": money{Amount: ch.VatMinor, Currency: ch.Currency}, "reference": ch.Reference}
	if ch.ProviderRef != nil {
		out["provider_ref"] = *ch.ProviderRef
	}
	return out, nil
}

// VerifyPendingAdCharges is the sweep's bounded check of ad checkouts nobody
// returned from; transient answers leave the charge for a later pass.
func (s *Services) VerifyPendingAdCharges(ctx context.Context, limit int) (checked int, err error) {
	if s.Config.Paystack.APIKey == "" {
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
		if err := repository.CloseFailuresNowPaid(ctx, tx, "ad_refund_failed", nil, m.CampaignID, m.Reference); err != nil {
			return err
		}
		return s.settleAdRefund(ctx, tx, m)
	case "ad_credit_issued":
		return s.settleAdCredit(ctx, tx, m)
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
	if vat := int64(0); m.AdVat != nil {
		if vat = m.AdVat.Amount; vat != ch.VatMinor {
			return adRefundNeeded(ctx, tx, m, "vat_mismatch")
		}
	} else if ch.VatMinor != 0 {
		return adRefundNeeded(ctx, tx, m, "vat_mismatch")
	}
	c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, true)
	if err != nil {
		return err
	}
	payable := (ch.Kind == "budget" && c.Status == "approved" && c.PaidAt == nil) || (ch.Kind == "top_up" && c.PaidAt != nil && isPaidLive(c.Status))
	if !payable {
		return adRefundNeeded(ctx, tx, m, "campaign_not_payable")
	}
	// Promotion credit leaves the balance when the charge settles; an account
	// that no longer holds it (another payment used it first) gets no campaign
	// from a credit charge, and a cash charge that counted on it is flagged.
	if ok, err := takeCredit(ctx, tx, c, ch, m.OutcomeID); err != nil {
		return err
	} else if !ok {
		if creditOnly(ch.Provider) {
			slog.Error("promotion credit was spent before it paid", "step", "payments.outcome", "campaign_id", c.ID, "charge", ch.Reference)
			return repository.SetAdChargeState(ctx, tx, ch.ID, "failed", nil, nil)
		}
		return adRefundNeeded(ctx, tx, m, "credit_unavailable")
	}
	if err := repository.AppendAdLedger(ctx, tx, m.OutcomeID, c.ID, m.AdAmount.Currency, m.Ledger); err != nil {
		return err
	}
	if err := repository.SetAdChargeState(ctx, tx, ch.ID, "held", m.ProviderRef, nil); err != nil {
		return err
	}
	if err := bookCreditPart(ctx, tx, c, ch, m.OutcomeID); err != nil {
		return err
	}
	credit := ch.CreditMinor
	if creditOnly(ch.Provider) {
		credit = ch.AmountMinor
	}
	if _, err := repository.InsertAdReceipt(ctx, tx, c.ID, ch.ID, ch.AmountMinor, credit, ch.Currency,
		model.AdVat{RateBps: ch.VatRateBps, AmountMinor: ch.VatMinor, Reason: ch.VatReason}); err != nil {
		return err
	}
	if ch.Kind == "budget" {
		now := s.Now()
		c.PaidAt, c.PaidVia = &now, &ch.Provider
		c.Status = liveStatus(c, now)
	} else {
		c.BudgetMinor += ch.AmountMinor + ch.CreditMinor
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
	provider := ""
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
		provider = ch.Provider
	}
	shown := adMoney(m.AdAmount.Amount+vatOf(m.AdVat), m.AdAmount.Currency)
	return notify(ctx, tx, note{To: c.AccountID, Kind: "ad_ended", PayloadRef: c.ID, RefKind: "campaign", Money: m.AdAmount,
		Msg: withFeeNote(func(lang string) string { return ads.RefundedIn(lang, shown, c.Name) }, provider), Email: true})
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
	AsOf    time.Time `json:"as_of"`
	BatchID string    `json:"batch_id"`
}

// OnAdsCampaignState stores what commerce says about a campaign's budget.
// common only reads it (D77): serving needs `active`, and the spend is written
// back into the rollups so spent_minor equals their sum and never passes the
// budget. The totals are cumulative and a spend batch's state is dated by the
// batch, so a replay or an old message changes nothing.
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
		at := m.AsOf
		if m.BatchID != "" {
			// A spend batch's word is as old as the batch, not as old as commerce's reading of it:
			// a redelivered batch then loses to every later batch and charge instead of reopening
			// or closing the campaign on stale totals.
			if at, err = repository.AdSpendBatchAt(ctx, tx, c.ID, m.BatchID); errors.Is(err, repository.ErrNotFound) {
				slog.Warn("campaign state for an unknown spend batch ignored", "step", "ads.campaign_state", "campaign_id", c.ID)
				return nil
			} else if err != nil {
				return err
			}
		}
		applied, err := repository.ClaimAdCommerceState(ctx, tx, c.ID, m.State, at)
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
			if err := s.adNote(ctx, tx, c, "ad_budget_used", say("n.ad_budget_used", "name", c.Name)); err != nil {
				return err
			}
		case m.State == "active" && c.Status == "budget_used" && c.EndsAt.After(s.Now()):
			c.Status = liveStatus(c, s.Now())
		}
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}

func vatOf(m *money) int64 {
	if m == nil {
		return 0
	}
	return m.Amount
}

// startAdCheckout makes the provider's hosted page for a pending charge: the
// budget plus VAT in the campaign's currency.
func (s *Services) startAdCheckout(ctx context.Context, p *Principal, c *repository.AdCampaignRow, ch *repository.AdChargeRow) (page, session string, err error) {
	total := ch.AmountMinor + ch.VatMinor
	title := "Apparule ad: " + c.Name
	if ch.Provider == "stripe" {
		se, err := s.createStripeCheckout(ctx, ch.Reference, p.Email, title, ch.Currency, total)
		if err != nil {
			return "", "", err
		}
		return se.URL, se.ID, nil
	}
	page, err = s.paystackInitialize(ctx, p.Email, total, ch.Currency, ch.Reference, s.Config.Ads.PublicWebURL+"/ads/paid")
	if refusedCurrency(err) && s.Config.Ads.Stripe.Enabled() {
		// Paystack's account does not take this currency and created nothing: the charge
		// moves to Stripe, which takes it, under the same reference.
		slog.WarnContext(ctx, "Paystack refused the currency; ad charge moves to Stripe", "step", "ads.pay", "reference", ch.Reference, "currency", ch.Currency)
		if err := s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetAdChargeProvider(ctx, tx, ch.ID, "stripe") }); err != nil {
			return "", "", err
		}
		ch.Provider = "stripe"
		se, err := s.createStripeCheckout(ctx, ch.Reference, p.Email, title, ch.Currency, total)
		if err != nil {
			return "", "", err
		}
		return se.URL, se.ID, nil
	}
	return page, ch.Reference, err
}

// verifyStripeAd asks Stripe about the session of a charge and hands a paid
// one to commerce, as a webhook would.
func (s *Services) verifyStripeAd(ctx context.Context, reference, session string) (string, error) {
	if session == "" {
		return "", conflict("payment_not_pending", "This payment is not pending")
	}
	se, err := s.stripeSessionByID(ctx, session)
	if err != nil {
		slog.WarnContext(ctx, "Stripe ad session verification failed", "reference", reference, "error", err)
		return "", newErr(http.StatusBadGateway, "provider_unavailable", "Payment status could not be confirmed")
	}
	if se.ClientReference != reference {
		return "", conflict("payment_reference_mismatch", "Payment reference did not match")
	}
	if se.PaymentStatus != "paid" {
		return "pending", nil
	}
	if err := s.enqueueStripePaid(ctx, se); err != nil {
		return "", err
	}
	return "verification_started", nil
}

// enqueueStripePaid hands a paid Checkout Session to commerce once, whichever
// of the webhook and the verify call sees it first. The reference names an ad
// charge (adc_) or an order's checkout (apr_); one that names neither is stored
// and goes no further.
func (s *Services) enqueueStripePaid(ctx context.Context, se *stripeSession) error {
	raw, err := json.Marshal(stripeVerified(se))
	if err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, "stripe", "session:"+se.ID, "charge.success", raw)
		if err != nil || !stored {
			return err
		}
		msg := map[string]any{"provider_event_id": id, "provider": "stripe", "event": "charge.success",
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(raw)}
		if strings.HasPrefix(se.ClientReference, "apr_") {
			order, err := orderLookup(ctx, tx, se.ClientReference)
			if err != nil {
				return err
			}
			msg["order"] = order
		} else {
			adCharge, err := adChargeLookup(ctx, tx, se.ClientReference)
			if err != nil || adCharge == nil {
				return err
			}
			msg["ad_charge"] = adCharge
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, msg)
	})
}

// orderLookup is what common attaches to a provider event for an order: the
// order its reference names and the amount that checkout was started for (a
// lookup, not a decision). An unknown reference answers nil.
func orderLookup(ctx context.Context, tx pgx.Tx, reference string) (any, error) {
	o, err := repository.OrderByReference(ctx, tx, reference)
	if errors.Is(err, repository.ErrNotFound) || err == nil && o.QuoteCents == nil {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	amount, currency, err := repository.PaymentAttemptAmount(ctx, tx, reference)
	if err != nil {
		return nil, err
	}
	order := map[string]any{"request_id": o.ID, "status": o.Status, "reference": deref(o.Reference), "provider_ref": deref(o.ProviderRef),
		"quote": money{Amount: *o.QuoteCents, Currency: o.Currency}, "payment": money{Amount: amount, Currency: currency}}
	shipping, insurance, err := repository.PaymentAttemptShipping(ctx, tx, reference)
	if err != nil {
		return nil, err
	}
	if shipping > 0 {
		order["shipping"] = money{Amount: shipping, Currency: currency}
	}
	if insurance > 0 {
		order["insurance"] = money{Amount: insurance, Currency: currency}
	}
	return order, nil
}

// verifyStripeOrder asks Stripe about the session behind an order's checkout
// and hands a paid one to commerce, as a webhook would.
func (s *Services) verifyStripeOrder(ctx context.Context, reference, session string, cancelled bool) (string, error) {
	if session == "" {
		return "", conflict("payment_not_pending", "This payment is not pending")
	}
	se, err := s.stripeSessionByID(ctx, session)
	if err != nil {
		slog.WarnContext(ctx, "Stripe order session verification failed", "reference", reference, "error", err)
		return "", newErr(http.StatusBadGateway, "provider_unavailable", "Payment status could not be confirmed")
	}
	if se.ClientReference != reference {
		return "", conflict("payment_reference_mismatch", "Payment reference did not match")
	}
	if se.Status == "expired" && se.PaymentStatus != "paid" {
		s.releaseCheckout(ctx, reference)
		return "pending", nil
	}
	if se.PaymentStatus != "paid" && cancelled && se.Status == "open" {
		// The customer left the hosted page. Release the order only once the session
		// can no longer be paid: expire it first, and keep the hold if Stripe will not.
		var done stripeSession
		if err := s.stripeDo(ctx, http.MethodPost, "/v1/checkout/sessions/"+url.PathEscape(session)+"/expire", url.Values{}, &done); err != nil {
			slog.WarnContext(ctx, "Stripe order session not expired", "reference", reference, "error", err)
			return "pending", nil
		}
		if done.Status == "expired" {
			s.releaseCheckout(ctx, reference)
		}
		return "pending", nil
	}
	if se.PaymentStatus != "paid" {
		return "pending", nil
	}
	if err := s.enqueueStripePaid(ctx, se); err != nil {
		return "", err
	}
	return "verification_started", nil
}

// ReceiveStripeWebhook takes a signed Stripe event: a paid Checkout Session
// settles its ad charge or its order; every other event is acknowledged and
// ignored.
func (s *Services) ReceiveStripeWebhook(ctx context.Context, body []byte, signature string) error {
	if !stripeSigned(s.Config.Ads.Stripe.WebhookSecret, s.Config.Ads.Stripe.ConnectWebhookSecret, body, signature, s.Now()) {
		return ErrBadSignature
	}
	var evt struct {
		ID   string `json:"id"`
		Type string `json:"type"`
		Data struct {
			Object json.RawMessage `json:"object"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &evt); err != nil {
		return ErrBadSignature
	}
	switch {
	case evt.Type == "account.updated":
		return s.onConnectAccountUpdated(ctx, evt.Data.Object)
	case strings.HasPrefix(evt.Type, "transfer."):
		return s.onStripeTransfer(ctx, evt.ID, evt.Type, evt.Data.Object)
	case strings.HasPrefix(evt.Type, "charge.dispute."):
		c, ok := stripeChargeback(evt.Type, evt.Data.Object)
		if !ok {
			return nil
		}
		return s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return s.onChargeback(ctx, tx, c) })
	}
	var se stripeSession
	if err := json.Unmarshal(evt.Data.Object, &se); err != nil {
		return nil
	}
	if evt.Type == "checkout.session.expired" && strings.HasPrefix(se.ClientReference, "apr_") {
		s.releaseCheckout(ctx, se.ClientReference)
		return nil
	}
	if (evt.Type != "checkout.session.completed" && evt.Type != "checkout.session.async_payment_succeeded") || se.PaymentStatus != "paid" ||
		!strings.HasPrefix(se.ClientReference, "adc_") && !strings.HasPrefix(se.ClientReference, "apr_") && !strings.HasPrefix(se.ClientReference, "tkt_") {
		return nil
	}
	if strings.HasPrefix(se.ClientReference, "tkt_") {
		return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return s.settleTicketCharge(ctx, tx, se.ClientReference, se.AmountTotal, se.Currency)
		})
	}
	return s.enqueueStripePaid(ctx, &se)
}

// stripeSigned accepts an event signed by the platform endpoint or the connected-accounts endpoint.
func stripeSigned(platform, connect string, body []byte, signature string, now time.Time) bool {
	return verifyStripeSignature(body, signature, platform, now) || verifyStripeSignature(body, signature, connect, now)
}
