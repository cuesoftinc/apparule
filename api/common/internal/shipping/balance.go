package shipping

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"
)

// Balance is what a carrier account holds to pay for labels, in the currency's major unit.
type Balance struct {
	Carrier  string
	Amount   float64
	Currency string
}

// BalanceReader is a carrier that sells labels from a prepaid wallet.
type BalanceReader interface {
	Balance(ctx context.Context) (Balance, error)
}

// ErrNoBalance says the carrier keeps no wallet, or the deployment has not named the account to read.
var ErrNoBalance = errors.New("shipping: carrier has no wallet to read")

// BalancesWith reads every wallet c's adapters keep. Adapters without one are skipped.
func BalancesWith(ctx context.Context, c Carrier) ([]Balance, error) {
	if r, ok := c.(*Router); ok {
		var out []Balance
		var errs []error
		for _, name := range r.names {
			b, err := BalancesWith(ctx, r.by[name])
			out = append(out, b...)
			if err != nil {
				errs = append(errs, err)
			}
		}
		return out, errors.Join(errs...)
	}
	r, ok := c.(BalanceReader)
	if !ok {
		return nil, nil
	}
	b, err := r.Balance(ctx)
	if errors.Is(err, ErrNoBalance) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return []Balance{b}, nil
}

// Balance reads the wallet Terminal pays labels from. Terminal names the account by its user id,
// which the deployment gives as the carrier's account number. UNVERIFIED like the rest of this
// adapter: GET /users/wallet-balance and data.amount are from docs.terminal.africa/tship; the unit
// is assumed to be the major one, like a rate's amount.
func (t *Terminal) Balance(ctx context.Context) (Balance, error) {
	if strings.TrimSpace(t.cfg.AccountNumber) == "" {
		return Balance{}, ErrNoBalance
	}
	var res terminalData[struct {
		Amount   *float64 `json:"amount"`
		Currency string   `json:"currency"`
	}]
	path := "/users/wallet-balance?" + url.Values{"user_id": {strings.TrimSpace(t.cfg.AccountNumber)}}.Encode()
	if err := t.call(ctx, http.MethodGet, path, nil, &res); err != nil {
		return Balance{}, err
	}
	if res.Data.Amount == nil {
		// An answer without the amount is unreadable, never an empty wallet.
		return Balance{}, fmt.Errorf("%w: wallet answer has no amount", ErrUnavailable)
	}
	return Balance{Carrier: t.Name(), Amount: *res.Data.Amount, Currency: strings.ToUpper(res.Data.Currency)}, nil
}

// Reason classes a failed carrier call for a log line: the HTTP status and one of wallet, rate,
// address, auth or other, read from the carrier's answer. It never logs the answer's words, which
// can repeat what was sent (a phone number, a street), nor the request.
func Reason(err error) string {
	var ae *apiError
	if !errors.As(err, &ae) {
		if errors.Is(err, ErrUnavailable) {
			return "no answer"
		}
		return "unknown"
	}
	return fmt.Sprintf("%d %s", ae.Status, reasonClass(ae))
}

func reasonClass(ae *apiError) string {
	if ae.Status == http.StatusUnauthorized || ae.Status == http.StatusForbidden {
		return "auth"
	}
	var body struct {
		Message string `json:"message"`
		Detail  string `json:"detail"`
		Title   string `json:"title"`
	}
	_ = json.Unmarshal([]byte(ae.Body), &body)
	text := strings.ToLower(body.Message + " " + body.Detail + " " + body.Title)
	for _, c := range []struct {
		class string
		words []string
	}{
		{"wallet", []string{"wallet", "balance", "insufficient", "fund"}},
		{"auth", []string{"unauthori", "api key", "token", "forbidden"}},
		{"rate", []string{"rate", "quote", "expired"}},
		{"address", []string{"address", "postal", "zip", "phone", "city", "state", "country"}},
	} {
		for _, w := range c.words {
			if strings.Contains(text, w) {
				return c.class
			}
		}
	}
	return "other"
}
