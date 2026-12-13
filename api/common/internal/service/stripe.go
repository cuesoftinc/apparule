package service

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

var stripeHTTP = &http.Client{Timeout: 10 * time.Second}

const stripeAPI = "https://api.stripe.com"

// stripeBase is Stripe's API, or the local emulator's.
func (s *Services) stripeBase() string {
	if s.Config.Ads.Stripe.APIBase != "" {
		return s.Config.Ads.Stripe.APIBase
	}
	return stripeAPI
}

func (s *Services) stripeClient() *http.Client {
	if s.StripeHTTPClient != nil {
		return s.StripeHTTPClient
	}
	return stripeHTTP
}

// stripeSession is the part of a Checkout Session the ads flow reads.
type stripeSession struct {
	ID              string `json:"id"`
	URL             string `json:"url"`
	Status          string `json:"status"`
	PaymentStatus   string `json:"payment_status"`
	AmountTotal     int64  `json:"amount_total"`
	Currency        string `json:"currency"`
	ClientReference string `json:"client_reference_id"`
	PaymentIntent   string `json:"payment_intent"`
	Livemode        bool   `json:"livemode"`
}

func (s *Services) stripeDo(ctx context.Context, method, path string, form url.Values, out any) error {
	return s.stripeDoKey(ctx, method, path, form, "", out)
}

// StripeStatusError is a Stripe answer outside 2xx.
type StripeStatusError struct{ Status int }

func (e *StripeStatusError) Error() string { return fmt.Sprintf("Stripe answered HTTP %d", e.Status) }

// stripeRefused reports whether err is Stripe's definite answer with a 4xx
// status (the request was understood and refused), as against an outage.
func stripeRefused(err error) (status int, ok bool) {
	var se *StripeStatusError
	if errors.As(err, &se) && se.Status >= 400 && se.Status < 500 {
		return se.Status, true
	}
	return 0, false
}

// stripeDoKey is stripeDo with an idempotency key, so a repeated create
// answers with the first one's result.
func (s *Services) stripeDoKey(ctx context.Context, method, path string, form url.Values, idempotencyKey string, out any) error {
	return s.stripeDoFor(ctx, method, path, form, idempotencyKey, "", out)
}

// stripeDoFor is stripeDoKey acting on a connected account (the Stripe-Account
// header), "" for the platform itself.
func (s *Services) stripeDoFor(ctx context.Context, method, path string, form url.Values, idempotencyKey, account string, out any) error {
	var body io.Reader
	if form != nil {
		body = strings.NewReader(form.Encode())
	}
	req, err := http.NewRequestWithContext(ctx, method, s.stripeBase()+path, body)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+s.Config.Ads.Stripe.SecretKey)
	if idempotencyKey != "" {
		req.Header.Set("Idempotency-Key", idempotencyKey)
	}
	if account != "" {
		req.Header.Set("Stripe-Account", account)
	}
	if form != nil {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	resp, err := s.stripeClient().Do(req)
	if err != nil {
		return fmt.Errorf("Stripe request failed: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return &StripeStatusError{Status: resp.StatusCode}
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(out)
}

// createStripeCheckout makes the hosted Checkout Session of an ad charge:
// the total (budget plus VAT) in the campaign's currency, tagged with the
// adc_ reference so the session finds its charge again.
func (s *Services) createStripeCheckout(ctx context.Context, reference, email, title, currency string, totalMinor int64) (*stripeSession, error) {
	return s.createStripeCheckoutTo(ctx, reference, email, title, currency, totalMinor,
		s.Config.Ads.PublicWebURL+"/ads/paid?ref="+url.QueryEscape(reference),
		s.Config.Ads.PublicWebURL+"/ads/cancelled?ref="+url.QueryEscape(reference))
}

// createStripeCheckoutTo is createStripeCheckout with the pages Stripe sends
// the payer back to.
func (s *Services) createStripeCheckoutTo(ctx context.Context, reference, email, title, currency string, totalMinor int64, successURL, cancelURL string) (*stripeSession, error) {
	form := url.Values{}
	form.Set("mode", "payment")
	form.Set("client_reference_id", reference)
	form.Set("success_url", successURL)
	form.Set("cancel_url", cancelURL)
	if email != "" {
		form.Set("customer_email", email)
	}
	form.Set("line_items[0][quantity]", "1")
	form.Set("line_items[0][price_data][currency]", strings.ToLower(currency))
	form.Set("line_items[0][price_data][unit_amount]", strconv.FormatInt(totalMinor, 10))
	form.Set("line_items[0][price_data][product_data][name]", title)
	form.Set("metadata[reference]", reference)
	form.Set("payment_intent_data[metadata][reference]", reference)
	var out stripeSession
	if err := s.stripeDo(ctx, http.MethodPost, "/v1/checkout/sessions", form, &out); err != nil {
		return nil, err
	}
	if out.ID == "" || out.URL == "" {
		return nil, errors.New("incomplete Stripe session")
	}
	return &out, nil
}

func (s *Services) stripeSessionByID(ctx context.Context, id string) (*stripeSession, error) {
	var out stripeSession
	if err := s.stripeDo(ctx, http.MethodGet, "/v1/checkout/sessions/"+url.PathEscape(id), nil, &out); err != nil {
		return nil, err
	}
	if out.ID != id {
		return nil, errors.New("Stripe session did not match")
	}
	return &out, nil
}

// stripeVerified is a paid session in the shape commerce reads for an ad
// charge: the same fields a verified Paystack transaction carries.
func stripeVerified(se *stripeSession) map[string]any {
	domain := "test"
	if se.Livemode {
		domain = "live"
	}
	return map[string]any{
		"id": se.ID, "status": "success", "reference": se.ClientReference, "amount": se.AmountTotal,
		"currency": strings.ToUpper(se.Currency), "domain": domain, "provider_ref": se.PaymentIntent,
	}
}

// verifyStripeSignature checks a Stripe-Signature header (t=...,v1=...) over
// the raw body with the endpoint secret, rejecting a timestamp older than five
// minutes.
func verifyStripeSignature(body []byte, header, secret string, now time.Time) bool {
	if secret == "" || header == "" {
		return false
	}
	var ts string
	var sigs []string
	for _, part := range strings.Split(header, ",") {
		k, v, ok := strings.Cut(strings.TrimSpace(part), "=")
		if !ok {
			continue
		}
		switch k {
		case "t":
			ts = v
		case "v1":
			sigs = append(sigs, v)
		}
	}
	sec, err := strconv.ParseInt(ts, 10, 64)
	if err != nil || len(sigs) == 0 {
		return false
	}
	if d := now.Sub(time.Unix(sec, 0)); d > 5*time.Minute || d < -5*time.Minute {
		return false
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(ts + "."))
	mac.Write(body)
	want := hex.EncodeToString(mac.Sum(nil))
	for _, sig := range sigs {
		if hmac.Equal([]byte(want), []byte(strings.ToLower(sig))) {
			return true
		}
	}
	return false
}
