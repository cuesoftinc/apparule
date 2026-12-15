package service

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Promotion bought on iOS is paid with Apple In-App Purchase (R109): a
// consumable tier, a StoreKit 2 transaction Apple signed, and a charge with
// provider apple_iap that settles through commerce like any other. Apple
// collects the tax and keeps the refund, so such a charge carries no VAT and
// is never refunded from here.

const (
	appleProvider = "apple_iap"
	// appleVATReason is what the charge's VAT line says in place of a rate.
	appleVATReason = "Tax is collected by Apple"
)

var iapNamespace = uuid.MustParse("5d0e7a3c-2b4f-4a96-8c1d-0f7e9b3a6c52")

// storeIsApple says a request came from the iOS build.
func storeIsApple(store string) bool { return store == "app_store" }

func (s *Services) appleVerifier() (*iap.Verifier, error) {
	if s.IAPVerifier != nil {
		return s.IAPVerifier, nil
	}
	if !s.Config.Ads.AppleIAP.Enabled {
		return nil, newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available right now")
	}
	v, err := iap.NewVerifier(s.Config.Ads.AppleIAP.BundleID, s.Config.Ads.AppleIAP.AllowSandbox)
	if err != nil {
		return nil, err
	}
	s.IAPVerifier = v
	return v, nil
}

// IAPProducts is GET /ads/iap/products: the consumables an iOS build offers
// for a budget, all in USD. The price a buyer sees is the App Store's.
func (s *Services) IAPProducts(ctx context.Context, p *Principal) (*model.AdIAPProducts, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	out := &model.AdIAPProducts{Currency: iap.Currency, Available: s.Config.Ads.AppleIAP.Enabled, Products: []model.AdIAPProduct{}}
	for _, t := range iap.Tiers() {
		out.Products = append(out.Products, model.AdIAPProduct{Tier: t.Tier, ProductID: t.ProductID, BudgetMinor: t.BudgetMinor})
	}
	return out, nil
}

// appleTier is the pay step on an iOS build: the charge is for exactly one
// tier, in USD, with no VAT line and no hosted page.
func (s *Services) appleTier(c *repository.AdCampaignRow, amount int64) (iap.Tier, error) {
	if !s.Config.Ads.AppleIAP.Enabled {
		return iap.Tier{}, newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available for this currency yet")
	}
	if c.Currency != iap.Currency {
		return iap.Tier{}, conflict("iap_currency_unsupported", "This campaign can't be bought with the App Store")
	}
	tier, ok := iap.ByBudget(amount)
	if !ok {
		return iap.Tier{}, conflict("iap_budget_not_a_tier", "Choose one of the App Store budgets for this campaign")
	}
	return tier, nil
}

// IAPTransaction is the answer to POST /ads/iap/transactions.
type IAPTransaction struct {
	// Status is pending until commerce has settled the charge, then settled.
	Status     string `json:"status"`
	CampaignID string `json:"campaign_id"`
	Reference  string `json:"reference"`
}

// VerifyAppleTransaction is POST /ads/iap/transactions: the app sends the
// signedTransactionInfo of a purchase (a new one, or one StoreKit still holds
// unfinished) and the server checks Apple's signature, the bundle, the
// environment and the product, binds the transaction id to the charge its
// appAccountToken names, once, and hands it to commerce as a provider event.
// The same transaction sent again answers its charge's state; a transaction
// already bound to another charge is refused. The app finishes the StoreKit
// transaction only once the status is settled.
func (s *Services) VerifyAppleTransaction(ctx context.Context, p *Principal, signed string) (*IAPTransaction, error) {
	if err := s.refuseReviewSignUp(p, reviewSignUpBuy); err != nil {
		return nil, err
	}
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	v, err := s.appleVerifier()
	if err != nil {
		return nil, err
	}
	t, err := v.Transaction(signed)
	if err != nil {
		slog.WarnContext(ctx, "App Store transaction refused", "step", "ads.iap", "error", err)
		return nil, newErr(http.StatusUnprocessableEntity, "iap_transaction_invalid", "That purchase could not be verified")
	}
	tier, ok := iap.ByProduct(t.ProductID)
	switch {
	case !ok:
		return nil, newErr(http.StatusUnprocessableEntity, "iap_product_unknown", "That purchase is not a promotion product")
	case t.Type != "Consumable" || t.Quantity > 1:
		return nil, newErr(http.StatusUnprocessableEntity, "iap_transaction_invalid", "That purchase could not be verified")
	case t.RevocationDate != 0:
		return nil, conflict("iap_transaction_revoked", "Apple refunded that purchase")
	}
	chargeID, err := uuid.Parse(t.AppAccountToken)
	if err != nil {
		return nil, newErr(http.StatusUnprocessableEntity, "iap_transaction_unbound", "That purchase is not tied to a campaign payment")
	}
	var charge *repository.AdChargeRow
	check := func(tx pgx.Tx, bind bool) error {
		ch, err := repository.AdChargeByID(ctx, tx, chargeID.String())
		if err != nil {
			return err
		}
		c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, false)
		if err != nil {
			return err
		}
		if c.AccountID != p.AccountID || ch.Provider != appleProvider {
			return repository.ErrNotFound
		}
		if ch.AmountMinor != tier.BudgetMinor || ch.Currency != iap.Currency {
			return conflict("iap_product_mismatch", "That purchase is not the one this payment asked for")
		}
		if ch.AppleTransactionID != nil && *ch.AppleTransactionID != t.TransactionID {
			return conflict("iap_transaction_replayed", "This payment was already made with another purchase")
		}
		switch ch.State {
		case "pending":
			if ch.AppleTransactionID == nil && bind {
				if err := repository.BindAppleTransaction(ctx, tx, ch.ID, t.TransactionID, t.OriginalTransactionID, t.ProductID, t.Environment); err != nil {
					if errors.Is(err, repository.ErrConflict) {
						return conflict("iap_transaction_replayed", "That purchase was already used")
					}
					return err
				}
			}
		case "held", "partly_refunded":
			if ch.AppleTransactionID == nil {
				return conflict("payment_not_pending", "This payment is not pending")
			}
		default:
			return conflict("payment_not_pending", "This payment is not pending")
		}
		charge = ch
		return nil
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error { return check(tx, false) }); err != nil {
		return nil, err
	}
	if charge.State == "pending" {
		// Until commerce books it, every submission is checked afresh: the
		// refund notices kept so far and Apple's own current answer, never the
		// client's copy and never a check made on an earlier call.
		if err := s.appleStillStands(ctx, t); err != nil {
			return nil, err
		}
		if charge.AppleTransactionID == nil {
			if err := s.as(ctx, p, func(tx pgx.Tx) error { return check(tx, true) }); err != nil {
				return nil, err
			}
			// A refund notice that landed after the check and before the bind committed is found
			// here, and the bind is taken back so the purchase can never be credited later.
			if refunded, err := s.appleRefunded(ctx, t.TransactionID); err != nil || refunded {
				if uerr := s.as(ctx, p, func(tx pgx.Tx) error {
					return repository.UnbindAppleTransaction(ctx, tx, charge.ID, t.TransactionID)
				}); uerr != nil {
					slog.ErrorContext(ctx, "could not take a refunded App Store purchase off its charge", "step", "ads.iap", "error", uerr)
				}
				if err != nil {
					return nil, err
				}
				return nil, conflict("iap_transaction_revoked", "Apple refunded that purchase")
			}
		}
	}
	if charge.State == "pending" {
		if err := s.enqueueApplePaid(ctx, charge, t); err != nil {
			return nil, err
		}
	}
	status := "pending"
	if charge.State != "pending" {
		status = "settled"
	}
	return &IAPTransaction{Status: status, CampaignID: charge.CampaignID, Reference: charge.Reference}, nil
}

// appleRefunded reports whether a REFUND or REVOKE notification names the
// transaction, even one that arrived before any charge held it.
func (s *Services) appleRefunded(ctx context.Context, id string) (bool, error) {
	var n int
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM apple_iap_notification WHERE transaction_id = $1 AND kind IN ('REFUND', 'REVOKE')`, id).Scan(&n)
	})
	return n > 0, err
}

// appleLookup is the App Store Server API client, built from the config.
func (s *Services) appleLookup() (iap.Lookup, error) {
	if s.IAPLookup != nil {
		return s.IAPLookup, nil
	}
	v, err := s.appleVerifier()
	if err != nil {
		return nil, err
	}
	a := s.Config.Ads.AppleIAP
	api, err := iap.NewServerAPI(a.IssuerID, a.KeyID, a.PrivateKey, v)
	if err != nil {
		slog.Error("App Store Server API key is not usable", "step", "ads.iap", "error", err)
		return nil, newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available right now")
	}
	s.IAPLookup = api
	return api, nil
}

// appleStillStands refuses a transaction that a notification refunded or that
// Apple now reports revoked, or does not know. Only Apple's answer counts: the
// copy the client holds is signed at purchase and never shows a later refund.
func (s *Services) appleStillStands(ctx context.Context, t *iap.Transaction) error {
	gone := conflict("iap_transaction_revoked", "Apple refunded that purchase")
	refunded, err := s.appleRefunded(ctx, t.TransactionID)
	if err != nil {
		return err
	}
	if refunded {
		return gone
	}
	lookup, err := s.appleLookup()
	if err != nil {
		return err
	}
	now, err := lookup.Transaction(ctx, t.TransactionID, t.Environment)
	switch {
	case errors.Is(err, iap.ErrUnknownTransaction):
		return newErr(http.StatusUnprocessableEntity, "iap_transaction_invalid", "That purchase could not be verified")
	case err != nil:
		slog.WarnContext(ctx, "App Store lookup failed", "step", "ads.iap", "error", err)
		return newErr(http.StatusBadGateway, "provider_unavailable", "Payment isn't available right now")
	case now.RevocationDate != 0:
		return gone
	case now.TransactionID != t.TransactionID || now.ProductID != t.ProductID || now.AppAccountToken != t.AppAccountToken:
		return newErr(http.StatusUnprocessableEntity, "iap_transaction_invalid", "That purchase could not be verified")
	}
	return nil
}

// enqueueApplePaid hands a verified purchase to commerce once, as a provider
// event; the transaction id is the event's key, so a repeat adds nothing.
func (s *Services) enqueueApplePaid(ctx context.Context, ch *repository.AdChargeRow, t *iap.Transaction) error {
	raw, err := json.Marshal(map[string]any{"id": t.TransactionID, "status": "success", "reference": ch.Reference,
		"amount": ch.AmountMinor + ch.VatMinor, "currency": ch.Currency, "domain": t.Environment, "provider_ref": t.TransactionID})
	if err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, appleProvider, "transaction:"+t.TransactionID, "charge.success", raw)
		if err != nil || !stored {
			return err
		}
		adCharge, err := adChargeLookup(ctx, tx, ch.Reference)
		if err != nil || adCharge == nil {
			return err
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, map[string]any{
			"provider_event_id": id, "provider": appleProvider, "event": "charge.success",
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(raw), "ad_charge": adCharge})
	})
}

// ReceiveAppleNotification takes an App Store Server Notification v2 (the
// signedPayload Apple POSTs). A payload Apple did not sign is ErrBadSignature;
// one for another app or environment is acknowledged and ignored. REFUND and
// REVOKE take the purchase's budget back from its campaign; every other type
// is stored and acknowledged. Each notification is handled once.
func (s *Services) ReceiveAppleNotification(ctx context.Context, signedPayload string) error {
	v, err := s.appleVerifier()
	if err != nil {
		return err
	}
	n, t, err := v.Notification(signedPayload)
	switch {
	case errors.Is(err, iap.ErrWrongBundle), errors.Is(err, iap.ErrWrongEnvironment):
		slog.WarnContext(ctx, "App Store notification for another app or environment ignored", "step", "ads.iap", "error", err)
		return nil
	case err != nil:
		return ErrBadSignature
	}
	nid, err := uuid.Parse(n.NotificationUUID)
	if err != nil {
		return ErrBadSignature
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		outcome := "ignored"
		var txid *string
		if t != nil {
			txid = &t.TransactionID
		}
		tag, err := tx.Exec(ctx, `INSERT INTO apple_iap_notification (notification_uuid, kind, subtype, transaction_id, environment, outcome)
			VALUES ($1, $2, $3, $4, $5, 'received') ON CONFLICT (notification_uuid) DO NOTHING`,
			nid, n.NotificationType, n.Subtype, txid, n.Data.Environment)
		if err != nil || tag.RowsAffected() == 0 {
			return err
		}
		if (n.NotificationType == "REFUND" || n.NotificationType == "REVOKE") && t != nil {
			if outcome, err = s.onAppleRefund(ctx, tx, nid, t); err != nil {
				return err
			}
		} else if n.NotificationType == "REFUND_REVERSED" {
			slog.ErrorContext(ctx, "App Store refund was reversed; a person decides whether the campaign resumes", "step", "ads.iap",
				"notification", nid.String())
			outcome = "refund_reversed_needs_attention"
		}
		_, err = tx.Exec(ctx, `UPDATE apple_iap_notification SET outcome = $2 WHERE notification_uuid = $1`, nid, outcome)
		return err
	})
}

// onAppleRefund books Apple taking a purchase back: the charge is refunded and
// its budget leaves the campaign, which is paused when the first payment was
// the one refunded. It answers the outcome stored with the notification.
func (s *Services) onAppleRefund(ctx context.Context, tx pgx.Tx, nid uuid.UUID, t *iap.Transaction) (string, error) {
	ch, err := repository.AdChargeByAppleTransaction(ctx, tx, t.TransactionID)
	if errors.Is(err, repository.ErrNotFound) {
		slog.ErrorContext(ctx, "App Store refund for a purchase no charge holds", "step", "ads.iap", "transaction", t.TransactionID)
		return "unknown_transaction", nil
	}
	if err != nil {
		return "", err
	}
	if ch, err = repository.AdChargeByReference(ctx, tx, ch.Reference, true); err != nil {
		return "", err
	}
	switch ch.State {
	case "refunded":
		if ch.CreditedMinor == 0 {
			return "already_refunded", nil
		}
		// Its unspent budget already came back as promotion credit; Apple now takes the money too.
		c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, true)
		if err != nil {
			return "", err
		}
		return "credit_clawed_back", s.clawBackCredit(ctx, tx, c, ch, nid)
	case "pending":
		// Refunded before commerce settled it: the later settlement finds a charge that is no longer pending and is flagged.
		return "refunded_before_settled", repository.SetAdChargeState(ctx, tx, ch.ID, "failed", nil, nil)
	case "failed":
		return "ignored", nil
	}
	c, err := repository.GetAdCampaign(ctx, tx, ch.CampaignID, true)
	if err != nil {
		return "", err
	}
	back := ch.AmountMinor - ch.RefundedMinor
	outcomeID := uuid.NewSHA1(iapNamespace, []byte("refund:"+nid.String())).String()
	reason := "apple_refund"
	payload, _ := json.Marshal(map[string]string{"notification": nid.String(), "transaction": t.TransactionID, "reference": ch.Reference})
	if _, err := repository.RecordAdOutcome(ctx, tx, outcomeID, "ad_refund_by_apple", c.ID, &reason, payload); err != nil {
		return "", err
	}
	if err := repository.AppendAdLedger(ctx, tx, outcomeID, c.ID, ch.Currency,
		[]repository.LedgerLine{{Account: "ad_escrow", Amount: -back}, {Account: "ad_refund", Amount: back}}); err != nil {
		return "", err
	}
	if err := repository.SetAdChargeState(ctx, tx, ch.ID, "refunded", nil, &ch.AmountMinor); err != nil {
		return "", err
	}
	if err := s.clawBackCredit(ctx, tx, c, ch, nid); err != nil {
		return "", err
	}
	// A budget is at least one minor unit, so a campaign whose every payment was refunded keeps that one and has nothing left to serve.
	c.BudgetMinor = max(c.BudgetMinor-back, c.SpentMinor, 1)
	c.PendingBudgetMinor = nil
	text := say("n.ad_apple_refund_reduced", "name", c.Name)
	live := c.Status == "active" || c.Status == "scheduled" || c.Status == "paused"
	switch {
	case ch.Kind == "budget" && live:
		paused := "dispute"
		c.Status, c.PausedReason = "paused", &paused
		text = say("n.ad_apple_refund_paused", "name", c.Name)
	case c.BudgetMinor <= c.SpentMinor && live:
		c.Status, c.PausedReason = "budget_used", nil
	}
	if err := repository.SaveAdCampaign(ctx, tx, c); err != nil {
		return "", err
	}
	return "refunded", s.adNote(ctx, tx, c, "ad_ended", text)
}

// appleOnly says a charge was paid through the App Store: its VAT is Apple's and
// its unspent budget comes back as promotion credit, never as money.
func appleOnly(provider string) bool { return provider == appleProvider }
