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
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ── Reference data (docs/api.md §2.12) ──────────────────────────────────

var (
	countriesOnce sync.Once
	countryList   []model.Country
	countryByCode map[string]model.Country
	countryByName map[string]model.Country
)

// Countries lists every ISO 3166 country CLDR knows, by name, with the
// currency each uses: the ads audience picker and the app's own currency.
func Countries() []model.Country {
	countriesOnce.Do(func() {
		names := display.English.Regions()
		countryByCode, countryByName = map[string]model.Country{}, map[string]model.Country{}
		for a := 'A'; a <= 'Z'; a++ {
			for b := 'A'; b <= 'Z'; b++ {
				code := string([]rune{a, b})
				r, err := language.ParseRegion(code)
				if err != nil || !r.IsCountry() || r.String() != code {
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

// paystackCountries are the countries Paystack pays out to, by the name its
// bank list takes.
var paystackCountries = map[string]string{"NG": "nigeria", "GH": "ghana", "KE": "kenya", "ZA": "south africa"}

var errPayoutsOff = newErr(http.StatusServiceUnavailable, "payouts_unavailable", "Payouts are not available on this server")

type bankCache struct {
	mu    sync.Mutex
	banks map[string][]model.Bank
	at    map[string]time.Time
}

const bankListTTL = 6 * time.Hour

// PayoutBanks lists the banks the payment provider pays out to in country
// (ISO 3166 alpha-2); a country it does not pay out to has none.
func (s *Services) PayoutBanks(ctx context.Context, p *Principal, countryCode string) ([]model.Bank, error) {
	if _, err := requireDesigner(p, "Enable a designer profile first"); err != nil {
		return nil, err
	}
	c, ok := country(countryCode)
	if !ok {
		return nil, tryOnInvalid("country", "Pick a country")
	}
	return s.providerBanks(ctx, c.Code)
}

func (s *Services) providerBanks(ctx context.Context, code string) ([]model.Bank, error) {
	slug, ok := paystackCountries[code]
	if !ok {
		return []model.Bank{}, nil
	}
	if s.Config.Paystack.SecretKey == "" {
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
	cache.mu.Lock()
	if cache.banks == nil {
		cache.banks, cache.at = map[string][]model.Bank{}, map[string]time.Time{}
	}
	cache.banks[code], cache.at[code] = out, s.Now()
	cache.mu.Unlock()
	return out, nil
}

// payoutBank finds bankCode among the provider's banks in countryCode, or in
// every country it pays out to when countryCode is empty.
func (s *Services) payoutBank(ctx context.Context, countryCode, bankCode string) (model.Bank, error) {
	codes := []string{}
	if countryCode != "" {
		c, ok := country(countryCode)
		if !ok {
			return model.Bank{}, tryOnInvalid("country", "Pick a country")
		}
		codes = append(codes, c.Code)
	} else {
		for code := range paystackCountries {
			codes = append(codes, code)
		}
		sort.Strings(codes)
	}
	for _, code := range codes {
		banks, err := s.providerBanks(ctx, code)
		if err != nil {
			return model.Bank{}, err
		}
		for _, b := range banks {
			if b.Code == bankCode {
				return b, nil
			}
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
