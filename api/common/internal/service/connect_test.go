package service

import (
	"reflect"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func TestConnectAccountStateReadsStripesFlags(t *testing.T) {
	for _, tc := range []struct {
		name string
		a    ConnectAccount
		want string
		due  []string
	}{
		{"just opened", ConnectAccount{CurrentlyDue: []string{"external_account"}}, "pending", []string{}},
		{"submitted, Stripe checking", ConnectAccount{DetailsSubmitted: true}, "pending", []string{}},
		{"submitted, Stripe wants more", ConnectAccount{DetailsSubmitted: true, CurrentlyDue: []string{"individual.id_number"}, PastDue: []string{"individual.id_number", "external_account"}}, "needs_info", []string{"individual.id_number", "external_account"}},
		{"payouts on but transfers not yet", ConnectAccount{DetailsSubmitted: true, PayoutsEnabled: true}, "pending", []string{}},
		{"all on", ConnectAccount{DetailsSubmitted: true, PayoutsEnabled: true, TransfersActive: true}, "active", []string{}},
		{"all on but something due", ConnectAccount{DetailsSubmitted: true, PayoutsEnabled: true, TransfersActive: true, CurrentlyDue: []string{"x"}}, "needs_info", []string{"x"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, due := tc.a.State()
			if got != tc.want || !reflect.DeepEqual(due, tc.due) {
				t.Fatalf("state %s %v, want %s %v", got, due, tc.want, tc.due)
			}
		})
	}
}

func str(s string) *string { return &s }

// The route is chosen by the designer's country: a Paystack country gets its
// recipient, a Stripe country its active account, and nothing else is paid by
// the other route's details.
func TestPayoutRecipientFollowsTheCountryRoute(t *testing.T) {
	order := func(country string, recipient, acct *string, state string) *repository.OrderRow {
		return &repository.OrderRow{RecipientCode: recipient, StripeAccountID: acct, StripeState: state, DesignerCountry: country}
	}
	for _, tc := range []struct {
		name string
		o    *repository.OrderRow
		want map[string]string
	}{
		{"Nigeria pays the Paystack recipient", order("NG", str("RCP_1"), nil, "none"), map[string]string{"recipient_code": "RCP_1"}},
		{"a country by name routes the same", order("Nigeria", str("RCP_1"), nil, "none"), map[string]string{"recipient_code": "RCP_1"}},
		{"Nigeria ignores a Stripe account", order("NG", nil, str("acct_1"), "active"), nil},
		{"the US pays its active Connect account", order("US", nil, str("acct_1"), "active"), map[string]string{"provider": "stripe", "account_id": "acct_1"}},
		{"the US waits while the account is not active", order("US", nil, str("acct_1"), "needs_info"), nil},
		{"the US is never paid to a Paystack recipient", order("US", str("RCP_1"), nil, "none"), nil},
		{"no country keeps the recipient it has", order("", str("RCP_1"), nil, "none"), map[string]string{"recipient_code": "RCP_1"}},
		{"no country and nobody", order("", nil, nil, "none"), nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := payoutRecipient(tc.o); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("got %v, want %v", got, tc.want)
			}
		})
	}
}
