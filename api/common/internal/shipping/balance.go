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
		Amount   float64 `json:"amount"`
		Currency string  `json:"currency"`
	}]
	path := "/users/wallet-balance?" + url.Values{"user_id": {strings.TrimSpace(t.cfg.AccountNumber)}}.Encode()
	if err := t.call(ctx, http.MethodGet, path, nil, &res); err != nil {
		return Balance{}, err
	}
	return Balance{Carrier: t.Name(), Amount: res.Data.Amount, Currency: strings.ToUpper(res.Data.Currency)}, nil
}

// Reason is the carrier's own words for a failed call, for a log line: the message of its JSON
// answer, at most 120 characters, after the HTTP status. It never carries the request we sent.
func Reason(err error) string {
	var ae *apiError
	if !errors.As(err, &ae) {
		if errors.Is(err, ErrUnavailable) {
			return "no answer"
		}
		return "unknown"
	}
	var body struct {
		Message string `json:"message"`
		Detail  string `json:"detail"`
		Title   string `json:"title"`
	}
	_ = json.Unmarshal([]byte(ae.Body), &body)
	msg := body.Message
	for _, alt := range []string{body.Detail, body.Title} {
		if msg == "" {
			msg = alt
		}
	}
	msg = strings.Join(strings.Fields(msg), " ")
	if r := []rune(msg); len(r) > 120 {
		msg = string(r[:120])
	}
	if msg == "" {
		msg = http.StatusText(ae.Status)
	}
	return fmt.Sprintf("%d %s", ae.Status, msg)
}
