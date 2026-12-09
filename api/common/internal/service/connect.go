package service

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/payroute"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Stripe Connect Express payouts (R39): a designer in a country Paystack does
// not pay opens a Connect account from the studio, Stripe hosts the
// onboarding, and commerce transfers settled earnings to the account.

// ConnectAccount is the part of a Stripe account the payout flow reads.
type ConnectAccount struct {
	ID               string
	DetailsSubmitted bool
	PayoutsEnabled   bool
	TransfersActive  bool
	CurrentlyDue     []string
	PastDue          []string
}

// State reads the account as one of pending (onboarding not finished, or
// Stripe is still checking what was sent), needs_info (submitted, and Stripe
// asks for more) or active (transfers and payouts on), with what is asked.
func (a ConnectAccount) State() (string, []string) {
	var due []string
	for _, d := range slices.Concat(a.PastDue, a.CurrentlyDue) {
		if !slices.Contains(due, d) {
			due = append(due, d)
		}
	}
	switch {
	case a.DetailsSubmitted && a.PayoutsEnabled && a.TransfersActive && len(due) == 0:
		return "active", []string{}
	case a.DetailsSubmitted && len(due) > 0:
		return "needs_info", due
	}
	return "pending", []string{}
}

// ConnectAPI is the Stripe Connect calls the studio needs; tests swap a fake.
type ConnectAPI interface {
	CreateAccount(ctx context.Context, designerID, country, email string) (*ConnectAccount, error)
	Account(ctx context.Context, id string) (*ConnectAccount, error)
	AccountLink(ctx context.Context, accountID, returnURL, refreshURL string) (*model.ConnectLink, error)
}

// connect is the fake when one is set, else Stripe's own API; nil where no
// Stripe key is configured.
func (s *Services) connect() ConnectAPI {
	if s.Connect != nil {
		return s.Connect
	}
	if !s.Config.Ads.Stripe.Enabled() {
		return nil
	}
	return stripeConnect{s}
}

type stripeConnect struct{ s *Services }

type stripeAccountJSON struct {
	ID               string `json:"id"`
	DetailsSubmitted bool   `json:"details_submitted"`
	PayoutsEnabled   bool   `json:"payouts_enabled"`
	Capabilities     struct {
		Transfers string `json:"transfers"`
	} `json:"capabilities"`
	Requirements struct {
		CurrentlyDue []string `json:"currently_due"`
		PastDue      []string `json:"past_due"`
	} `json:"requirements"`
}

func (j stripeAccountJSON) account() *ConnectAccount {
	return &ConnectAccount{ID: j.ID, DetailsSubmitted: j.DetailsSubmitted, PayoutsEnabled: j.PayoutsEnabled,
		TransfersActive: j.Capabilities.Transfers == "active", CurrentlyDue: j.Requirements.CurrentlyDue, PastDue: j.Requirements.PastDue}
}

func (c stripeConnect) CreateAccount(ctx context.Context, designerID, country, email string) (*ConnectAccount, error) {
	form := url.Values{}
	form.Set("type", "express")
	form.Set("country", country)
	if email != "" {
		form.Set("email", email)
	}
	form.Set("capabilities[transfers][requested]", "true")
	form.Set("metadata[designer_id]", designerID)
	if c.s.Config.Ads.Stripe.ConnectRecipientAgreement {
		form.Set("tos_acceptance[service_agreement]", "recipient")
	}
	var out stripeAccountJSON
	if err := c.s.stripeDoKey(ctx, http.MethodPost, "/v1/accounts", form, "apparule-connect-"+designerID, &out); err != nil {
		return nil, err
	}
	if out.ID == "" {
		return nil, fmt.Errorf("incomplete Stripe account")
	}
	return out.account(), nil
}

func (c stripeConnect) Account(ctx context.Context, id string) (*ConnectAccount, error) {
	var out stripeAccountJSON
	if err := c.s.stripeDo(ctx, http.MethodGet, "/v1/accounts/"+url.PathEscape(id), nil, &out); err != nil {
		return nil, err
	}
	if out.ID != id {
		return nil, fmt.Errorf("Stripe account did not match")
	}
	return out.account(), nil
}

func (c stripeConnect) AccountLink(ctx context.Context, accountID, returnURL, refreshURL string) (*model.ConnectLink, error) {
	form := url.Values{}
	form.Set("account", accountID)
	form.Set("type", "account_onboarding")
	form.Set("return_url", returnURL)
	form.Set("refresh_url", refreshURL)
	var out struct {
		URL       string `json:"url"`
		ExpiresAt int64  `json:"expires_at"`
	}
	if err := c.s.stripeDo(ctx, http.MethodPost, "/v1/account_links", form, &out); err != nil {
		return nil, err
	}
	if out.URL == "" {
		return nil, fmt.Errorf("incomplete Stripe account link")
	}
	return &model.ConnectLink{URL: out.URL, ExpiresAt: time.Unix(out.ExpiresAt, 0).UTC()}, nil
}

var errConnectOff = newErr(http.StatusServiceUnavailable, "payouts_unavailable", "Payouts are not available on this server")

func connectDown(ctx context.Context, step string, err error) error {
	slog.WarnContext(ctx, "Stripe Connect call failed", "step", step, "error", err)
	return newErr(http.StatusBadGateway, "provider_unavailable", "Stripe could not be reached. Please try again")
}

// connectURL is a page the designer comes back to from Stripe's hosted
// onboarding: the studio's own, or one on the public web origin.
func (s *Services) connectURL(given, fallbackQuery string) (string, error) {
	base := s.Config.Ads.PublicWebURL
	if given == "" {
		return base + "/dashboard/settings/payout?connect=" + fallbackQuery, nil
	}
	if given != base && !strings.HasPrefix(given, base+"/") {
		return "", invalid("The return address must be a page of the web app")
	}
	return given, nil
}

// payoutCountryCode is the caller's profile country as an ISO 3166 code, ""
// when the profile names none.
func (s *Services) payoutCountryCode(ctx context.Context, p *Principal) (string, error) {
	var code string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if c, ok := country(facts.Country); ok {
			code = c.Code
		}
		return nil
	})
	return code, err
}

// StartConnectOnboarding is POST /designer/payout-account/connect: opens the
// designer's Connect Express account if there is none and returns a one-time
// Stripe onboarding link that sends them back to returnURL when done and to
// refreshURL when the link has expired or was opened twice.
func (s *Services) StartConnectOnboarding(ctx context.Context, p *Principal, returnURL, refreshURL string) (*model.ConnectLink, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	if p.ReviewAccount {
		return nil, forbidden("payouts_unavailable", "Payout details can't be added to this account.")
	}
	api := s.connect()
	if api == nil {
		return nil, errConnectOff
	}
	back, err := s.connectURL(returnURL, "return")
	if err != nil {
		return nil, err
	}
	again, err := s.connectURL(refreshURL, "refresh")
	if err != nil {
		return nil, err
	}
	code, err := s.payoutCountryCode(ctx, p)
	switch {
	case err != nil:
		return nil, err
	case code == "":
		return nil, &Error{Status: http.StatusUnprocessableEntity, Code: "payout_country_missing", Message: "Add your country to your profile to set up payouts"}
	case payroute.For(code) != payroute.Stripe:
		return nil, &Error{Status: http.StatusUnprocessableEntity, Code: "payout_route_not_stripe",
			Message: "Payouts for your country don't go through Stripe", Details: map[string]any{"country": code, "route": string(payroute.For(code))}}
	}
	var existing *string
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByID(ctx, tx, designerID)
		if err == nil {
			existing = d.StripeAccountID
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	accountID := ""
	if existing != nil {
		accountID = *existing
	} else {
		acct, err := api.CreateAccount(ctx, designerID, code, p.Email)
		if err != nil {
			return nil, connectDown(ctx, "connect.account", err)
		}
		accountID = acct.ID
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			_, err := repository.SetStripeAccount(ctx, tx, designerID, accountID)
			return err
		}); err != nil {
			return nil, err
		}
	}
	link, err := api.AccountLink(ctx, accountID, back, again)
	if err != nil {
		return nil, connectDown(ctx, "connect.link", err)
	}
	return link, nil
}

// refreshConnect reads the designer's account from Stripe when it is not yet
// active, so a designer who just came back from onboarding sees the result
// without waiting for the webhook. A failed read keeps what is stored.
func (s *Services) refreshConnect(ctx context.Context, d *repository.DesignerRow) {
	api := s.connect()
	if api == nil || d.StripeAccountID == nil || d.StripeState == "active" {
		return
	}
	acct, err := api.Account(ctx, *d.StripeAccountID)
	if err != nil {
		slog.WarnContext(ctx, "Stripe account not read; the stored state stays", "step", "connect.refresh", "error", err)
		return
	}
	state, due := acct.State()
	if state == d.StripeState && slices.Equal(due, d.StripeDue) {
		return
	}
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := repository.ApplyStripeState(ctx, tx, *d.StripeAccountID, state, due)
		return err
	}); err != nil {
		slog.WarnContext(ctx, "Stripe account state not stored", "step", "connect.refresh", "error", err)
		return
	}
	d.StripeState, d.StripeDue = state, due
	d.PayoutAccount.KYCState = kycFor(state, d.PayoutAccount.KYCState)
}

// kycFor mirrors repository.ApplyStripeState for the row already in hand.
func kycFor(state, was string) string {
	switch {
	case state == "active":
		return "verified"
	case was == "verified":
		return "lapsed"
	}
	return "pending"
}

// withRoute adds how the designer is paid to their own payout account.
func withRoute(d *repository.DesignerRow, code string) model.PayoutAccount {
	out := d.PayoutAccount
	out.Route = string(payroute.For(code))
	if code != "" {
		out.Country = &code
	}
	if payroute.For(code) == payroute.Stripe {
		due := d.StripeDue
		if due == nil {
			due = []string{}
		}
		out.Connect = &model.ConnectStatus{State: d.StripeState, Due: due}
	}
	return out
}

// payoutRecipient is who commerce pays when an order is delivered, chosen by
// the designer's payout country; nil when that route has nobody to pay yet.
func payoutRecipient(o *repository.OrderRow) map[string]string {
	code := ""
	if c, ok := country(o.DesignerCountry); ok {
		code = c.Code
	}
	switch payroute.For(code) {
	case payroute.Stripe:
		if o.StripeAccountID != nil && o.StripeState == "active" {
			return map[string]string{"provider": "stripe", "account_id": *o.StripeAccountID}
		}
		return nil
	}
	if o.RecipientCode != nil {
		return map[string]string{"recipient_code": *o.RecipientCode}
	}
	return nil
}

// onConnectAccountUpdated stores what an account.updated event says.
func (s *Services) onConnectAccountUpdated(ctx context.Context, object json.RawMessage) error {
	var j stripeAccountJSON
	if err := json.Unmarshal(object, &j); err != nil || j.ID == "" {
		return nil
	}
	state, due := j.account().State()
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := repository.ApplyStripeState(ctx, tx, j.ID, state, due)
		return err
	})
}

// onStripeTransfer hands a transfer event for one of our payouts (its
// metadata names the po_ reference) to commerce, once per Stripe event.
func (s *Services) onStripeTransfer(ctx context.Context, eventID, eventType string, object json.RawMessage) error {
	var t struct {
		ID       string `json:"id"`
		Amount   int64  `json:"amount"`
		Currency string `json:"currency"`
		Reversed bool   `json:"reversed"`
		Metadata struct {
			Reference string `json:"reference"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal(object, &t); err != nil || t.ID == "" || !strings.HasPrefix(t.Metadata.Reference, "po_") || eventID == "" {
		return nil
	}
	status := "pending"
	if t.Reversed || eventType == "transfer.reversed" {
		status = "reversed"
	}
	payload, _ := json.Marshal(map[string]any{"id": t.ID, "reference": t.Metadata.Reference, "transfer_code": t.ID,
		"amount": t.Amount, "currency": strings.ToUpper(t.Currency), "status": status})
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, "stripe", eventID, eventType, payload)
		if err != nil || !stored {
			return err
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, map[string]any{
			"provider_event_id": id, "provider": "stripe", "event": eventType,
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(payload), "order": nil,
		})
	})
}
