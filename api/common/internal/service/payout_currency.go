package service

import (
	"context"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/payroute"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// payoutSetup is how a designer is paid and in what currency. Every listing,
// quote and order of the designer is in Currency and is charged through
// Provider, so a payout always matches its charge: Paystack pays naira, and a
// Stripe Connect transfer is made in the charge's currency.
type payoutSetup struct {
	Route    payroute.Route
	Currency string
	// Provider is the provider that takes the buyer's money: Paystack for a
	// designer paid through Paystack (naira), Stripe for every other.
	Provider string
}

// payoutSetupOf reads the setup from the designer's profile country, the same
// key payroute and payoutRecipient pay by. A designer paid through Paystack
// (Nigeria) is in NGN. Any other country is in its own currency through
// Stripe, with or without a Connect account yet. A profile with no known
// country has no setup, and nothing is priced for it.
func payoutSetupOf(place string) (payoutSetup, error) {
	c, ok := country(place)
	if !ok {
		return payoutSetup{}, errOrderCurrency
	}
	route := payroute.For(c.Code)
	if route == payroute.Paystack {
		return payoutSetup{Route: route, Currency: "NGN", Provider: "paystack"}, nil
	}
	if !currency.Known(c.Currency) {
		return payoutSetup{}, errOrderCurrency
	}
	return payoutSetup{Route: route, Currency: strings.ToUpper(c.Currency), Provider: "stripe"}, nil
}

// errPriceCurrencyMismatch names the currency a designer's prices are in.
func errPriceCurrencyMismatch(sent, want string) error {
	return newErr(http.StatusUnprocessableEntity, "price_currency_mismatch",
		"Your payouts are in "+want+", so prices are in "+want+" ("+sent+" was sent); send "+want+" or leave the currency out")
}

// pricedIn is the currency a price is stored in: the designer's own. A client
// that names another currency is refused, one that names none is filled in.
func pricedIn(sent string, setup payoutSetup) (string, error) {
	sent = strings.ToUpper(strings.TrimSpace(sent))
	if sent != "" && sent != setup.Currency {
		return "", errPriceCurrencyMismatch(sent, setup.Currency)
	}
	return setup.Currency, nil
}

// designerPayoutSetup is the setup of the caller's own profile.
func (s *Services) designerPayoutSetup(ctx context.Context, p *Principal) (payoutSetup, error) {
	var out payoutSetup
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		out, err = payoutSetupOf(facts.Country)
		if err != nil {
			return errPriceCurrency
		}
		return nil
	})
	return out, err
}
