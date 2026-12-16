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
	// LoginLink is a one-time sign-in to the account's Express dashboard.
	LoginLink(ctx context.Context, accountID string) (*model.DashboardLink, error)
	// HasBalance reports whether the account holds any funds, available or pending.
	HasBalance(ctx context.Context, accountID string) (bool, error)
	// Delete removes the account; Stripe refuses while it holds funds.
	Delete(ctx context.Context, accountID string) error
	// Reject closes the account for the platform (reason "other").
	Reject(ctx context.Context, accountID string) error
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
	if c.s.Config.Ads.Stripe.ConnectRecipientAgreement && payroute.RecipientAgreement(country) {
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

func (c stripeConnect) LoginLink(ctx context.Context, accountID string) (*model.DashboardLink, error) {
	var out struct {
		URL string `json:"url"`
	}
	if err := c.s.stripeDoKey(ctx, http.MethodPost, "/v1/accounts/"+url.PathEscape(accountID)+"/login_links", url.Values{}, "", &out); err != nil {
		return nil, err
	}
	if out.URL == "" {
		return nil, fmt.Errorf("incomplete Stripe login link")
	}
	return &model.DashboardLink{URL: out.URL}, nil
}

func (c stripeConnect) HasBalance(ctx context.Context, accountID string) (bool, error) {
	var out struct {
		Available []struct {
			Amount int64 `json:"amount"`
		} `json:"available"`
		Pending []struct {
			Amount int64 `json:"amount"`
		} `json:"pending"`
	}
	if err := c.s.stripeDoFor(ctx, http.MethodGet, "/v1/balance", nil, "", accountID, &out); err != nil {
		return false, err
	}
	for _, b := range out.Available {
		if b.Amount != 0 {
			return true, nil
		}
	}
	for _, b := range out.Pending {
		if b.Amount != 0 {
			return true, nil
		}
	}
	return false, nil
}

func (c stripeConnect) Delete(ctx context.Context, accountID string) error {
	var out struct {
		Deleted bool `json:"deleted"`
	}
	if err := c.s.stripeDo(ctx, http.MethodDelete, "/v1/accounts/"+url.PathEscape(accountID), nil, &out); err != nil {
		return err
	}
	if !out.Deleted {
		return fmt.Errorf("Stripe account not deleted")
	}
	return nil
}

func (c stripeConnect) Reject(ctx context.Context, accountID string) error {
	form := url.Values{}
	form.Set("reason", "other")
	var out stripeAccountJSON
	return c.s.stripeDo(ctx, http.MethodPost, "/v1/accounts/"+url.PathEscape(accountID)+"/reject", form, &out)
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
	if err := s.refuseReviewSignUp(p, reviewSignUpPayout); err != nil {
		return nil, err
	}
	if err := s.requireAdultPayouts(ctx, p); err != nil {
		return nil, err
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
	if err := s.applyConnectState(ctx, *d.StripeAccountID, state, due); err != nil {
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
	if setup, err := payoutSetupOf(code); err == nil {
		out.Currency = setup.Currency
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
	return s.applyConnectState(ctx, j.ID, state, due)
}

// applyConnectState stores what Stripe says of an account and, the one time it
// turns payouts on, tells the designer in the app, by push and by email.
func (s *Services) applyConnectState(ctx context.Context, stripeAccountID, state string, due []string) error {
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		was, designerAccount, found, err := repository.TransitionStripeState(ctx, tx, stripeAccountID, state, due)
		if err != nil || !found || state != "active" || was == "active" {
			return err
		}
		if err := notify(ctx, tx, note{To: designerAccount, Kind: kindPayoutsActive, PayloadRef: designerAccount, RefKind: "account",
			Msg: say("n.payouts_on"), Email: true}); err != nil {
			return err
		}
		d, err := repository.DesignerByAccount(ctx, tx, designerAccount)
		if err != nil {
			return err
		}
		return s.releaseQueuedPayouts(ctx, tx, d.ID)
	})
}

// kindPayoutsActive is the notification that a designer's Stripe account can
// now be paid.
const kindPayoutsActive = "payout_ready"

// ConnectDashboardLink is POST /designer/payout-account/connect/dashboard: a
// one-time sign-in to the designer's Stripe Express dashboard, where they see
// their balance and payouts and change their bank details.
func (s *Services) ConnectDashboardLink(ctx context.Context, p *Principal) (*model.DashboardLink, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	if p.ReviewAccount {
		return nil, forbidden("payouts_unavailable", "Payout details can't be added to this account.")
	}
	if err := s.refuseReviewSignUp(p, reviewSignUpPayout); err != nil {
		return nil, err
	}
	if err := s.requireAdultPayouts(ctx, p); err != nil {
		return nil, err
	}
	api := s.connect()
	if api == nil {
		return nil, errConnectOff
	}
	var accountID *string
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByID(ctx, tx, designerID)
		if err == nil {
			accountID = d.StripeAccountID
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	if accountID == nil {
		return nil, conflict("connect_not_started", "Set up payouts first")
	}
	link, err := api.LoginLink(ctx, *accountID)
	if _, refused := stripeRefused(err); refused {
		return nil, conflict("dashboard_unavailable", "Finish setting up payouts to open your Stripe dashboard")
	}
	if err != nil {
		return nil, connectDown(ctx, "connect.login", err)
	}
	return link, nil
}

// CloseConnectAccount ends a designer's Stripe account when their Apparule
// account is deleted, and clears it from their profile. An account with funds
// is let go, not closed: Stripe pays an Express account's balance out to its
// bank on its own schedule, and the platform stops holding a reference. An
// empty one is deleted; when Stripe will not delete it, it is rejected. The
// result is "deleted", "rejected", "detached" or "absent" (Stripe no longer
// knows it). An error leaves the profile as it was, so the caller retries.
func (s *Services) CloseConnectAccount(ctx context.Context, stripeAccountID string) (string, error) {
	api := s.connect()
	if api == nil {
		return "", errConnectOff
	}
	outcome := ""
	hasFunds, err := api.HasBalance(ctx, stripeAccountID)
	switch status, refused := stripeRefused(err); {
	case refused && status == http.StatusNotFound:
		outcome = "absent" // Stripe says this platform has no such account
	case err != nil:
		return "", err
	case hasFunds:
		outcome = "detached"
	default:
		switch err := api.Delete(ctx, stripeAccountID); {
		case err == nil:
			outcome = "deleted"
		case isMissingAccount(err):
			outcome = "absent"
		default:
			if _, refused := stripeRefused(err); !refused {
				return "", err
			}
			if err := api.Reject(ctx, stripeAccountID); err != nil && !isMissingAccount(err) {
				return "", err
			}
			outcome = "rejected"
		}
	}
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.ClearStripeAccount(ctx, tx, stripeAccountID) }); err != nil {
		return "", err
	}
	return outcome, nil
}

func isMissingAccount(err error) bool {
	status, refused := stripeRefused(err)
	return refused && status == http.StatusNotFound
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

// stripeTransferStatus is what Stripe holds for the transfer made under a payout reference (its transfer_group): the
// status "success", or "reversed" once fully reversed, and false when there is none.
func (s *Services) stripeTransferStatus(ctx context.Context, reference string) (status string, found bool, err error) {
	var out struct {
		Data []struct {
			Amount         int64 `json:"amount"`
			AmountReversed int64 `json:"amount_reversed"`
			Reversed       bool  `json:"reversed"`
		} `json:"data"`
	}
	if err := s.stripeDo(ctx, http.MethodGet, "/v1/transfers?limit=10&transfer_group="+url.QueryEscape(reference), nil, &out); err != nil {
		return "", false, err
	}
	status = "reversed"
	for _, t := range out.Data {
		found = true
		if !t.Reversed && t.AmountReversed < t.Amount {
			status = "success" // any live transfer under the reference counts
		}
	}
	if !found {
		return "", false, nil
	}
	return status, true, nil
}
