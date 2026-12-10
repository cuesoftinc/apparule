package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Promotion credit (R112): what an App Store purchase (or credit) paid for and
// the campaign did not spend comes back as credit on the designer's account,
// never as money. The balance is per currency and pays the next campaign in
// that currency on any platform. Paying with it is a charge with provider
// promo_credit (the credit alone) or a cash charge that carries credit_minor
// (the credit and a cash payment together); both settle through commerce.

const (
	creditProvider  = "promo_credit"
	creditVATReason = "Paid with promotion credit"
	// creditMinCash is the least cash a payment that also uses credit may take,
	// so a hosted checkout is never asked for a sliver.
	creditMinCash = int64(100)
)

var creditNamespace = uuid.MustParse("c4b6a0d2-7e1f-4a53-9b8c-2d6f1e0a9b37")

func creditOutcomeID(parts ...string) string {
	key := ""
	for _, p := range parts {
		key += p + ":"
	}
	return uuid.NewSHA1(creditNamespace, []byte(key)).String()
}

// creditOnly says a charge is paid with credit alone and has no checkout.
func creditOnly(provider string) bool { return provider == creditProvider }

// splitCredit is how much of a payment of amount the credit available pays and
// how much is left for cash. An App Store purchase is a fixed tier, so credit
// there pays a whole payment or none of it; elsewhere it pays what it can,
// leaving at least creditMinCash for the checkout unless it covers everything.
func splitCredit(available, amount int64, apple bool) (credit, cash int64) {
	if available <= 0 || amount <= 0 {
		return 0, amount
	}
	if available >= amount {
		return amount, 0
	}
	if apple {
		return 0, amount
	}
	credit = min(available, amount-creditMinCash)
	if credit <= 0 {
		return 0, amount
	}
	return credit, amount - credit
}

// creditAvailable is the balance in a currency less what the account's other
// pending payments already count on; exceptCampaign is the one being paid.
func (s *Services) creditAvailable(ctx context.Context, tx pgx.Tx, accountID, currency, exceptCampaign string) (int64, error) {
	bal, err := repository.AdCreditBalance(ctx, tx, accountID, currency)
	if err != nil {
		return 0, err
	}
	held, err := repository.AdCreditPending(ctx, tx, accountID, currency, exceptCampaign)
	if err != nil {
		return 0, err
	}
	return max(bal-held, 0), nil
}

// AdCredit is GET /ads/credit: the promotion credit the account holds, per currency.
func (s *Services) AdCredit(ctx context.Context, p *Principal) (*model.AdCredit, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	out := &model.AdCredit{Balances: []model.AdCreditBalance{}, Debts: []model.AdCreditBalance{}}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		debts, err := repository.AdCreditDebts(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		out.Debts = debts
		list, err := repository.AdCreditBalances(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		for _, b := range list {
			avail, err := s.creditAvailable(ctx, tx, p.AccountID, b.Currency, uuid.Nil.String())
			if err != nil {
				return err
			}
			if avail > 0 {
				out.Balances = append(out.Balances, model.AdCreditBalance{Currency: b.Currency, BalanceMinor: avail})
			}
		}
		return nil
	})
	return out, err
}

// enqueueCreditPaid hands a charge the credit pays in full to commerce once,
// as a provider event, so it settles and the campaign goes live like any other.
func (s *Services) enqueueCreditPaid(ctx context.Context, ch *repository.AdChargeRow) error {
	raw, err := json.Marshal(map[string]any{"id": "credit:" + ch.Reference, "status": "success", "reference": ch.Reference,
		"amount": ch.AmountMinor, "currency": ch.Currency, "provider_ref": "credit:" + ch.Reference})
	if err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, creditProvider, "charge:"+ch.Reference, "charge.success", raw)
		if err != nil || !stored {
			return err
		}
		adCharge, err := adChargeLookup(ctx, tx, ch.Reference)
		if err != nil || adCharge == nil {
			return err
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, map[string]any{
			"provider_event_id": id, "provider": creditProvider, "event": "charge.success",
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(raw), "ad_charge": adCharge})
	})
}

// takeCredit is the debit a settling charge makes: the whole charge for a
// credit charge, the credit_minor beside the cash otherwise. It answers false
// when the account no longer holds that much.
func takeCredit(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, ch *repository.AdChargeRow, outcomeID string) (bool, error) {
	amount := ch.CreditMinor
	if creditOnly(ch.Provider) {
		amount = ch.AmountMinor
	}
	if amount == 0 {
		return true, nil
	}
	_, err := repository.MoveAdCredit(ctx, tx, c.AccountID, ch.Currency, "applied", -amount, &c.ID, &ch.ID, creditOutcomeID("apply", outcomeID))
	if errors.Is(err, repository.ErrNoCredit) {
		return false, nil
	}
	return err == nil, err
}

// bookCreditPart records the credit beside a cash charge that just settled:
// its own held charge (so a refund request counts the whole budget paid and
// returns that part as credit) and its ledger lines.
func bookCreditPart(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, ch *repository.AdChargeRow, outcomeID string) error {
	if ch.CreditMinor == 0 {
		return nil
	}
	part, err := repository.InsertAdCharge(ctx, tx, repository.AdChargeRow{CampaignID: c.ID, Kind: ch.Kind, Provider: creditProvider,
		AmountMinor: ch.CreditMinor, Currency: ch.Currency, VatReason: creditVATReason, Reference: ch.Reference + "c"})
	if err != nil {
		return err
	}
	if err := repository.SetAdChargeState(ctx, tx, part.ID, "held", nil, nil); err != nil {
		return err
	}
	id := creditOutcomeID("applied", outcomeID)
	reason := "credit_applied"
	payload, _ := json.Marshal(map[string]string{"charge": ch.Reference, "credit_charge": part.Reference})
	if _, err := repository.RecordAdOutcome(ctx, tx, id, "ad_credit_applied", c.ID, &reason, payload); err != nil {
		return err
	}
	return repository.AppendAdLedger(ctx, tx, id, c.ID, ch.Currency,
		[]repository.LedgerLine{{Account: "ad_credit", Amount: -ch.CreditMinor}, {Account: "ad_escrow", Amount: ch.CreditMinor}})
}

// settleAdCredit books commerce's decision to give unspent budget back as
// credit (ad_credit_issued): the charge it came from is refunded as far as the
// credit goes and the account's balance grows once.
func (s *Services) settleAdCredit(ctx context.Context, tx pgx.Tx, m outcomeMsg) error {
	if m.Reference == nil {
		return errors.New("credit outcome without a reference")
	}
	c, err := repository.GetAdCampaign(ctx, tx, *m.CampaignID, true)
	if err != nil {
		return err
	}
	ch, err := repository.AdChargeByReference(ctx, tx, *m.Reference, true)
	if err != nil {
		return err
	}
	if ch.CampaignID != c.ID || ch.AmountMinor-ch.RefundedMinor < m.AdAmount.Amount {
		slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
			"campaign_id", c.ID, "reason", "credit_more_than_unreturned")
		return repository.FlagOutcomeAs(ctx, tx, m.OutcomeID, "not_applied", "credit_more_than_unreturned")
	}
	if err := repository.AppendAdLedger(ctx, tx, m.OutcomeID, c.ID, m.AdAmount.Currency, m.Ledger); err != nil {
		return err
	}
	refunded := ch.RefundedMinor + m.AdAmount.Amount
	state := "partly_refunded"
	if refunded == ch.AmountMinor {
		state = "refunded"
	}
	if err := repository.SetAdChargeState(ctx, tx, ch.ID, state, nil, &refunded); err != nil {
		return err
	}
	if err := repository.SetAdChargeCredited(ctx, tx, ch.ID, ch.CreditedMinor+m.AdAmount.Amount); err != nil {
		return err
	}
	if applied, err := repository.MoveAdCredit(ctx, tx, c.AccountID, m.AdAmount.Currency, "issued", m.AdAmount.Amount, &c.ID, &ch.ID, m.OutcomeID); err != nil {
		return err
	} else if applied {
		if err := payCreditDebt(ctx, tx, c, ch, m.AdAmount.Currency, m.AdAmount.Amount, m.OutcomeID); err != nil {
			return err
		}
	}
	return notify(ctx, tx, note{To: c.AccountID, Kind: "ad_ended", PayloadRef: c.ID, RefKind: "campaign", Money: m.AdAmount,
		Text: ads.CreditReturned(adMoney(m.AdAmount.Amount, m.AdAmount.Currency), c.Name), Email: true})
}

// clawBackCredit takes back the credit a charge returned when Apple then took
// the purchase back as well: the money was returned once already. It takes what
// the balance still holds. What was already spent is followed to the campaigns
// it paid for, which are paused and lose that much budget; whatever they cannot
// give back (spent impressions) becomes a debt on the account.
func (s *Services) clawBackCredit(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, ch *repository.AdChargeRow, notification uuid.UUID) error {
	if ch.CreditedMinor == 0 {
		return nil
	}
	bal, err := repository.AdCreditBalance(ctx, tx, c.AccountID, ch.Currency)
	if err != nil {
		return err
	}
	take := min(ch.CreditedMinor, bal)
	if take > 0 {
		id := creditOutcomeID("clawback", notification.String(), ch.ID)
		reason := "apple_refund"
		payload, _ := json.Marshal(map[string]string{"notification": notification.String(), "reference": ch.Reference})
		if _, err := repository.RecordAdOutcome(ctx, tx, id, "ad_credit_clawed_back", c.ID, &reason, payload); err != nil {
			return err
		}
		if err := repository.AppendAdLedger(ctx, tx, id, c.ID, ch.Currency,
			[]repository.LedgerLine{{Account: "ad_credit", Amount: -take}, {Account: "ad_refund", Amount: take}}); err != nil {
			return err
		}
		if _, err := repository.MoveAdCredit(ctx, tx, c.AccountID, ch.Currency, "clawed_back", -take, &c.ID, &ch.ID, id); err != nil {
			return err
		}
	}
	if short := ch.CreditedMinor - take; short > 0 {
		left, err := s.cutSpentCredit(ctx, tx, c, ch, notification, short)
		if err != nil {
			return err
		}
		if left > 0 {
			slog.Error("money needs attention", "step", "ads.iap", "reason", "credit_spent_before_apple_refund", "campaign_id", c.ID, "debt_minor", left)
			id := creditOutcomeID("debt", notification.String(), ch.ID)
			if _, err := repository.MoveAdDebt(ctx, tx, c.AccountID, ch.Currency, "opened", left, &c.ID, id); err != nil {
				return err
			}
		}
	}
	return repository.SetAdChargeCredited(ctx, tx, ch.ID, 0)
}

// liveAd says a campaign still serves or can serve, so budget can be taken off it.
func liveAd(c *repository.AdCampaignRow) bool {
	return c.PaidAt != nil && (c.Status == "active" || c.Status == "scheduled" || c.Status == "paused")
}

// cutSpentCredit follows credit Apple took back after it was spent to the
// campaigns it paid for, newest first. Each live one is paused and loses budget
// it has not spent, up to what the credit paid it, until short is covered. It
// answers what remains uncovered.
func (s *Services) cutSpentCredit(ctx context.Context, tx pgx.Tx, from *repository.AdCampaignRow, ch *repository.AdChargeRow, notification uuid.UUID, short int64) (int64, error) {
	spent, err := repository.AdCreditSpentOn(ctx, tx, from.AccountID, ch.Currency)
	if err != nil {
		return 0, err
	}
	for _, sp := range spent {
		if short == 0 {
			break
		}
		if sp.CampaignID == from.ID {
			continue
		}
		c, err := repository.GetAdCampaign(ctx, tx, sp.CampaignID, true)
		if errors.Is(err, repository.ErrNotFound) {
			continue
		}
		if err != nil {
			return 0, err
		}
		if !liveAd(c) {
			continue
		}
		charges, err := repository.SettledAdCharges(ctx, tx, c.ID)
		if err != nil {
			return 0, err
		}
		var room int64
		for _, cc := range charges {
			if creditOnly(cc.Provider) {
				room += cc.AmountMinor - cc.RefundedMinor
			}
		}
		cut := min(short, sp.Minor, room, c.BudgetMinor-c.SpentMinor)
		if cut <= 0 {
			continue
		}
		if err := s.cutCampaign(ctx, tx, c, charges, ch, notification, cut); err != nil {
			return 0, err
		}
		short -= cut
	}
	return short, nil
}

// cutCampaign takes cut off a campaign's credit charges (newest first) and its
// budget, books the ledger as Apple's refund, and pauses it.
func (s *Services) cutCampaign(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, charges []repository.AdChargeRow, source *repository.AdChargeRow, notification uuid.UUID, cut int64) error {
	id := creditOutcomeID("cut", notification.String(), source.ID, c.ID)
	reason := "apple_refund"
	payload, _ := json.Marshal(map[string]string{"notification": notification.String(), "reference": source.Reference})
	if fresh, err := repository.RecordAdOutcome(ctx, tx, id, "ad_credit_cut", c.ID, &reason, payload); err != nil || !fresh {
		return err
	}
	if err := repository.AppendAdLedger(ctx, tx, id, c.ID, c.Currency,
		[]repository.LedgerLine{{Account: "ad_escrow", Amount: -cut}, {Account: "ad_refund", Amount: cut}}); err != nil {
		return err
	}
	left := cut
	for i := len(charges) - 1; i >= 0 && left > 0; i-- {
		cc := charges[i]
		if !creditOnly(cc.Provider) {
			continue
		}
		take := min(left, cc.AmountMinor-cc.RefundedMinor)
		if take <= 0 {
			continue
		}
		refunded := cc.RefundedMinor + take
		state := "partly_refunded"
		if refunded == cc.AmountMinor {
			state = "refunded"
		}
		if err := repository.SetAdChargeState(ctx, tx, cc.ID, state, nil, &refunded); err != nil {
			return err
		}
		left -= take
	}
	c.BudgetMinor = max(c.BudgetMinor-cut, c.SpentMinor, 1)
	text := fmt.Sprintf("Apple refunded a purchase that paid for credit already used on %s, so the ad is paused", c.Name)
	if c.BudgetMinor <= c.SpentMinor {
		c.Status, c.PausedReason = "budget_used", nil
		text = fmt.Sprintf("Apple refunded a purchase that paid for credit already used on %s, so its budget is used up", c.Name)
	} else {
		paused := "dispute"
		c.Status, c.PausedReason = "paused", &paused
	}
	if err := repository.SaveAdCampaign(ctx, tx, c); err != nil {
		return err
	}
	return s.adNote(ctx, tx, c, "ad_ended", text)
}

// payCreditDebt lets credit that has just come back pay the account's debt
// first: the balance gives up what the debt takes.
func payCreditDebt(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, ch *repository.AdChargeRow, currency string, returned int64, outcomeID string) error {
	owed, err := repository.AdCreditDebt(ctx, tx, c.AccountID, currency)
	if err != nil || owed == 0 {
		return err
	}
	pay := min(owed, returned)
	id := creditOutcomeID("debt_paid", outcomeID)
	if applied, err := repository.MoveAdDebt(ctx, tx, c.AccountID, currency, "paid", -pay, &c.ID, id); err != nil || !applied {
		return err
	}
	reason := "credit_debt_paid"
	payload, _ := json.Marshal(map[string]string{"returned_by": outcomeID})
	if _, err := repository.RecordAdOutcome(ctx, tx, id, "ad_credit_debt_paid", c.ID, &reason, payload); err != nil {
		return err
	}
	if err := repository.AppendAdLedger(ctx, tx, id, c.ID, currency,
		[]repository.LedgerLine{{Account: "ad_credit", Amount: -pay}, {Account: "ad_refund", Amount: pay}}); err != nil {
		return err
	}
	_, err = repository.MoveAdCredit(ctx, tx, c.AccountID, currency, "debt_paid", -pay, &c.ID, &ch.ID, id)
	return err
}
