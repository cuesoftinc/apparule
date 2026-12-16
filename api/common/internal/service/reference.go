package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"golang.org/x/text/currency"
	"golang.org/x/text/language"
	"golang.org/x/text/language/display"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/payroute"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ── Reference data (docs/api.md §2.12) ──────────────────────────────────

var (
	countriesOnce sync.Once
	countryList   []model.Country
	countryByCode map[string]model.Country
	countryByName map[string]model.Country
)

// notACountry holds the codes CLDR names that no address can be in: the UN, the
// EU and the Eurozone, and ISO's reserved codes for islands within a country.
var notACountry = map[string]bool{
	"UN": true, "EU": true, "EZ": true,
	"AC": true, "CP": true, "DG": true, "EA": true, "IC": true, "TA": true,
}

// Countries lists every ISO 3166 country CLDR knows, by name, with the
// currency each uses: the ads audience picker and the app's own currency.
func Countries() []model.Country {
	countriesOnce.Do(func() {
		names := display.English.Regions()
		countryByCode, countryByName = map[string]model.Country{}, map[string]model.Country{}
		for a := 'A'; a <= 'Z'; a++ {
			for b := 'A'; b <= 'Z'; b++ {
				code := string([]rune{a, b})
				if notACountry[code] {
					continue
				}
				r, err := language.ParseRegion(code)
				// A retired code (UK, DD, BU) is its successor's alias, never a second entry.
				if err != nil || !r.IsCountry() || r.String() != code || r.Canonicalize().String() != code {
					continue
				}
				name := names.Name(r)
				if name == "" || name == code {
					continue
				}
				c := model.Country{Code: code, Name: name}
				if unit, ok := currency.FromRegion(r); ok {
					c.Currency = unit.String()
				}
				countryByCode[code], countryByName[strings.ToLower(name)] = c, c
				countryList = append(countryList, c)
			}
		}
		sort.Slice(countryList, func(i, j int) bool { return countryList[i].Name < countryList[j].Name })
	})
	return countryList
}

// country reports the country with ISO code code, or with that English
// name (a profile location may carry either).
func country(code string) (model.Country, bool) {
	Countries()
	code = strings.TrimSpace(code)
	if c, ok := countryByCode[strings.ToUpper(code)]; ok {
		return c, true
	}
	if r, err := language.ParseRegion(code); err == nil {
		if c, ok := countryByCode[r.Canonicalize().String()]; ok {
			return c, true
		}
	}
	c, ok := countryByName[strings.ToLower(code)]
	return c, ok
}

// FxBase is the currency the stored exchange rates are priced in.
const FxBase = "NGN"

// FxRates are the stored exchange rates, the base currency included at 1.
func (s *Services) FxRates(ctx context.Context, p *Principal) (*model.FxRates, error) {
	out := &model.FxRates{Base: FxBase}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		rates, err := repository.FxRates(ctx, tx)
		if err != nil {
			return err
		}
		out.Rates = append([]model.FxRate{{Currency: FxBase, PerUnit: 1, AsOf: s.Now().UTC()}}, rates...)
		return nil
	})
	return out, err
}

// localBanks is what a server without a Paystack key offers off Cloud Run
// (the local stack), so a payout account can still be tried there.
var localBanks = map[string][]model.Bank{"NG": {
	{Code: "044", Name: "Access Bank", Country: "NG"},
	{Code: "011", Name: "First Bank", Country: "NG"},
	{Code: "058", Name: "GTBank", Country: "NG"},
	{Code: "033", Name: "UBA", Country: "NG"},
	{Code: "057", Name: "Zenith Bank", Country: "NG"},
}}

// PaystackTestBankCode is Paystack's test bank. Under a test key (sk_test_) it resolves any ten-digit number to a
// "TEST ACCOUNT <number>" and takes a transfer recipient, without spending the test mode's 3 live bank resolves a
// day (0000000000 is the account staging proofs use). It is a staging aid: the server decides from its own key, never
// from the client, and under any other key the code is never listed and is refused like an unknown bank.
const PaystackTestBankCode = "001"

// paystackTestBankFor returns the Nigerian bank list the key allows: with a test key it ends with the test bank, with
// any other key the test bank's code is removed even if the provider listed it.
func paystackTestBankFor(secretKey, country string, banks []model.Bank) []model.Bank {
	if country != "NG" {
		return banks
	}
	out := make([]model.Bank, 0, len(banks)+1)
	for _, b := range banks {
		if b.Code != PaystackTestBankCode {
			out = append(out, b)
		}
	}
	if strings.HasPrefix(strings.TrimSpace(secretKey), "sk_test_") {
		out = append(out, model.Bank{Code: PaystackTestBankCode, Name: "Paystack Test Bank", Country: country})
	}
	return out
}

var errPayoutsOff = newErr(http.StatusServiceUnavailable, "payouts_unavailable", "Payouts are not available on this server")

type bankCache struct {
	mu    sync.Mutex
	banks map[string][]model.Bank
	at    map[string]time.Time
}

const bankListTTL = 6 * time.Hour

// payoutCountry is the caller's own country (the profile location's, as an
// ISO 3166 code) and whether a payout account can be added there; "" when
// the profile names no country.
func (s *Services) payoutCountry(ctx context.Context, p *Principal) (string, bool, error) {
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
	_, ok := payroute.PaystackBankSlug(code)
	return code, ok, err
}

// PayoutBanks is GET /designer/banks: the caller's own country, whether a
// payout account can be added there, and the provider's banks when it can.
func (s *Services) PayoutBanks(ctx context.Context, p *Principal) (*model.PayoutBanks, error) {
	if _, err := requireDesigner(p, "Enable a designer profile first"); err != nil {
		return nil, err
	}
	code, ok, err := s.payoutCountry(ctx, p)
	if err != nil {
		return nil, err
	}
	out := &model.PayoutBanks{Country: code, Available: ok, Route: string(payroute.For(code)), Items: []model.Bank{}}
	if !ok {
		return out, nil
	}
	if out.Items, err = s.providerBanks(ctx, code); err != nil {
		return nil, err
	}
	return out, nil
}

func (s *Services) providerBanks(ctx context.Context, code string) ([]model.Bank, error) {
	slug, ok := payroute.PaystackBankSlug(code)
	if !ok {
		return []model.Bank{}, nil
	}
	if s.Config.Paystack.SecretKey == "" {
		if !s.Config.OnCloudRun {
			return append([]model.Bank{}, localBanks[code]...), nil
		}
		return nil, errPayoutsOff
	}
	cache := &s.banks
	cache.mu.Lock()
	if at, ok := cache.at[code]; ok && s.Now().Sub(at) < bankListTTL {
		out := cache.banks[code]
		cache.mu.Unlock()
		return out, nil
	}
	cache.mu.Unlock()
	out, err := s.fetchPaystackBanks(ctx, code, slug)
	if err != nil {
		return nil, err
	}
	out = paystackTestBankFor(s.Config.Paystack.SecretKey, code, out)
	cache.mu.Lock()
	if cache.banks == nil {
		cache.banks, cache.at = map[string][]model.Bank{}, map[string]time.Time{}
	}
	cache.banks[code], cache.at[code] = out, s.Now()
	cache.mu.Unlock()
	return out, nil
}

// payoutBank finds bankCode among the provider's banks in the caller's own
// country; a country without payouts, or no country, is refused.
func (s *Services) payoutBank(ctx context.Context, p *Principal, bankCode string) (model.Bank, error) {
	code, ok, err := s.payoutCountry(ctx, p)
	switch {
	case err != nil:
		return model.Bank{}, err
	case code == "":
		return model.Bank{}, &Error{Status: http.StatusUnprocessableEntity, Code: "payout_country_missing",
			Message: "Add your country to your profile to set up payouts"}
	case payroute.For(code) == payroute.Stripe:
		return model.Bank{}, &Error{Status: http.StatusUnprocessableEntity, Code: "payout_route_stripe",
			Message: "Payouts in your country go through Stripe. Set them up with Stripe", Details: map[string]any{"country": code, "route": "stripe"}}
	case !ok:
		return model.Bank{}, &Error{Status: http.StatusUnprocessableEntity, Code: "payout_country_unavailable",
			Message: "Payouts aren't available in your country yet", Details: map[string]any{"country": code}}
	}
	banks, err := s.providerBanks(ctx, code)
	if err != nil {
		return model.Bank{}, err
	}
	for _, b := range banks {
		if b.Code == bankCode {
			return b, nil
		}
	}
	return model.Bank{}, invalid("Pick your bank")
}

func (s *Services) fetchPaystackBanks(ctx context.Context, code, slug string) ([]model.Bank, error) {
	client := s.PaystackHTTPClient
	if client == nil {
		client = paystackHTTP
	}
	baseURL := s.PaystackBaseURL
	if baseURL == "" {
		baseURL = paystackBaseURL
	}
	out := []model.Bank{}
	seen := map[string]bool{}
	next := ""
	for page := 0; page < 20; page++ {
		q := url.Values{"country": {slug}, "perPage": {"100"}, "use_cursor": {"true"}}
		if next != "" {
			q.Set("next", next)
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(baseURL, "/")+"/bank?"+q.Encode(), nil)
		if err != nil {
			return nil, err
		}
		req.Header.Set("Authorization", "Bearer "+s.Config.Paystack.SecretKey)
		req.Header.Set("Accept", "application/json")
		resp, err := client.Do(req)
		if err != nil {
			return nil, fmt.Errorf("Paystack bank list request failed: %w", err)
		}
		var body struct {
			Status bool `json:"status"`
			Data   []struct {
				Name      string `json:"name"`
				Code      string `json:"code"`
				Active    *bool  `json:"active"`
				IsDeleted bool   `json:"is_deleted"`
			} `json:"data"`
			Meta struct {
				Next *string `json:"next"`
			} `json:"meta"`
		}
		err = json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(&body)
		resp.Body.Close()
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return nil, fmt.Errorf("Paystack bank list returned HTTP %d", resp.StatusCode)
		}
		if err != nil {
			return nil, fmt.Errorf("invalid Paystack bank list: %w", err)
		}
		if !body.Status {
			return nil, errors.New("Paystack bank list reported failure")
		}
		for _, b := range body.Data {
			name, bankCode := strings.TrimSpace(b.Name), strings.TrimSpace(b.Code)
			if name == "" || bankCode == "" || b.IsDeleted || (b.Active != nil && !*b.Active) || seen[bankCode] {
				continue
			}
			seen[bankCode] = true
			out = append(out, model.Bank{Code: bankCode, Name: name, Country: code})
		}
		if body.Meta.Next == nil || *body.Meta.Next == "" {
			break
		}
		next = *body.Meta.Next
	}
	sort.SliceStable(out, func(i, j int) bool { return strings.ToLower(out[i].Name) < strings.ToLower(out[j].Name) })
	return out, nil
}
