package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

var paystackHTTP = &http.Client{Timeout: 8 * time.Second}
var paystackBaseURL = "https://api.paystack.co"

type verifiedTransaction struct {
	ID        json.Number `json:"id"`
	Status    string      `json:"status"`
	Reference string      `json:"reference"`
	Amount    json.Number `json:"amount"`
	// RequestedAmount is what we asked Paystack to charge and Fees what Paystack
	// charged on top when the customer bears the fees, so Amount = RequestedAmount
	// + Fees. Both are absent on a charge whose fees the merchant bears.
	RequestedAmount json.Number `json:"requested_amount,omitempty"`
	Fees            json.Number `json:"fees,omitempty"`
	Currency        string      `json:"currency"`
	Domain          string      `json:"domain"`
}

// paystackSettledAmount is the amount a Paystack charge settles, the one to
// compare with what the checkout was started for: requested_amount when
// Paystack states it, else amount. A charge for less than was requested, or
// for more than requested plus the fees, settles nothing: it answers -1, which
// no checkout amount equals.
func paystackSettledAmount(amount, requested, fees json.Number) int64 {
	charged, err := amount.Int64()
	if err != nil {
		return -1
	}
	if requested == "" {
		return charged
	}
	want, err := requested.Int64()
	if err != nil || want <= 0 {
		return -1
	}
	var fee int64
	if fees != "" {
		if fee, err = fees.Int64(); err != nil || fee < 0 {
			return -1
		}
	}
	if charged < want || charged > want+fee {
		return -1
	}
	return want
}

type verifyResponse struct {
	Status bool                `json:"status"`
	Data   verifiedTransaction `json:"data"`
}

// verifyReference calls Paystack only from the server and preserves the
// reference as one escaped path segment. It returns only a fully decoded API response.
func (s *Services) verifyReference(ctx context.Context, reference string) (verifiedTransaction, error) {
	if s.Config.Paystack.APIKey == "" {
		return verifiedTransaction{}, errors.New("Paystack is not configured")
	}
	client := s.PaystackHTTPClient
	if client == nil {
		client = paystackHTTP
	}
	baseURL := s.PaystackBaseURL
	if baseURL == "" {
		baseURL = paystackBaseURL
	}
	return requestPaystackVerification(ctx, client, baseURL, s.Config.Paystack.APIKey, reference)
}

func requestPaystackVerification(ctx context.Context, client *http.Client, baseURL, secret, reference string) (verifiedTransaction, error) {
	u := strings.TrimRight(baseURL, "/") + "/transaction/verify/" + url.PathEscape(reference)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return verifiedTransaction{}, err
	}
	req.Header.Set("Authorization", "Bearer "+secret)
	req.Header.Set("Accept", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return verifiedTransaction{}, fmt.Errorf("Paystack verification request failed: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return verifiedTransaction{}, &paystackHTTPError{What: "verification", Code: resp.StatusCode}
	}
	var body verifyResponse
	d := json.NewDecoder(io.LimitReader(resp.Body, 1<<20))
	d.UseNumber()
	if err := d.Decode(&body); err != nil {
		return verifiedTransaction{}, fmt.Errorf("invalid Paystack verification response: %w", err)
	}
	var trailing any
	if err := d.Decode(&trailing); err != io.EOF {
		return verifiedTransaction{}, errors.New("unexpected trailing Paystack verification data")
	}
	if !body.Status {
		return verifiedTransaction{}, errors.New("Paystack verification API reported failure")
	}
	if body.Data.ID == "" || body.Data.Reference == "" || body.Data.Status == "" || body.Data.Amount == "" || body.Data.Currency == "" || body.Data.Domain == "" {
		return verifiedTransaction{}, errors.New("incomplete Paystack transaction response")
	}
	transactionID, err := body.Data.ID.Int64()
	if err != nil || transactionID <= 0 {
		return verifiedTransaction{}, errors.New("invalid Paystack transaction ID")
	}
	amount, err := body.Data.Amount.Int64()
	if err != nil || amount <= 0 {
		return verifiedTransaction{}, errors.New("invalid Paystack transaction amount")
	}
	return body.Data, nil
}

// VerifyPayment verifies a customer return reference and hands a successful
// charge to the same provider-event decision path as a webhook.
func (s *Services) VerifyPayment(ctx context.Context, p *Principal, requestID, reference string, cancelled bool) (string, error) {
	if len(reference) < 5 || len(reference) > 100 || !strings.HasPrefix(reference, "apr_") {
		return "", invalid("Invalid payment reference")
	}
	var provider, session string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		// The order, the checkout of its attempt and the claim on verifying it are one round trip.
		o, prov, sess, claimed, err := repository.ClaimVerification(ctx, tx, reference)
		if err != nil {
			return err
		}
		if o.CustomerAccountID != p.AccountID {
			return repository.ErrNotFound
		}
		if o.ID != requestID || o.Status != "quoted" || o.Payment == nil || o.Payment.State != "pending" || o.Reference == nil || *o.Reference != reference {
			return conflict("payment_not_pending", "This payment is not pending")
		}
		provider, session = prov, sess
		if !claimed {
			return rateLimited(time.Minute, "Payment verification is already in progress")
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	if provider == "stripe" {
		return s.verifyStripeOrder(ctx, reference, session, cancelled)
	}
	data, err := s.verifyReference(ctx, reference)
	if err != nil {
		slog.WarnContext(ctx, "Paystack transaction verification failed", "reference", reference, "error", err)
		return "", newErr(http.StatusBadGateway, "provider_unavailable", "Payment status could not be confirmed")
	}
	if data.Reference != reference {
		slog.ErrorContext(ctx, "Paystack verification reference mismatch", "reference", reference)
		return "", conflict("payment_reference_mismatch", "Payment reference did not match")
	}
	if checkoutFailed(data.Status) {
		s.releaseCheckout(ctx, reference)
		return "pending", nil
	}
	if data.Status != "success" {
		return "pending", nil
	}
	if err := s.enqueueVerified(ctx, data); err != nil {
		return "", err
	}
	return "verification_started", nil
}

// checkoutFailed is Paystack saying the customer's payment on this reference
// failed. "abandoned" is what Paystack reports for a transaction not paid yet,
// so only the hold's own timeout ends that one.
func checkoutFailed(status string) bool {
	return status == "failed" || status == "reversed"
}

// VerifyPendingPayment is used by the bounded scheduler sweep. Invalid and
// transient responses leave the order untouched for a later retry.
func (s *Services) VerifyPendingPayment(ctx context.Context, reference string) (bool, error) {
	if s.Config.Paystack.APIKey == "" {
		return false, nil
	}
	claimed := false
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		claimed, err = repository.ClaimPendingPaymentAttempt(ctx, tx, reference)
		return err
	}); err != nil {
		return false, err
	}
	if !claimed {
		return false, nil
	}
	data, err := s.verifyReference(ctx, reference)
	if err != nil {
		return false, err
	}
	if data.Reference == reference && checkoutFailed(data.Status) {
		s.releaseCheckout(ctx, reference)
	}
	if data.Reference != reference || data.Status != "success" {
		return true, nil
	}
	return true, s.enqueueVerifiedOrResend(ctx, data, true)
}

// providerEventResendAfter is how long a stored, still-undecided provider event waits before the pending-payment
// sweep sends it to commerce again: well past a normal round trip (seconds), so a decision still on its way is not raced.
const providerEventResendAfter = 10 * time.Minute

func (s *Services) enqueueVerified(ctx context.Context, data verifiedTransaction) error {
	return s.enqueueVerifiedOrResend(ctx, data, false)
}

// enqueueVerifiedOrResend stores Paystack's verified success and hands it to commerce once. With resend (the
// pending-payment sweep only, whose claim already holds the order quoted and unpaid), an event stored earlier whose
// decision never came back is handed to commerce again: commerce's outcome id is derived from the event, and common
// applies an outcome once, so a repeat settles the order once whatever happened to the first answer.
func (s *Services) enqueueVerifiedOrResend(ctx context.Context, data verifiedTransaction, resend bool) error {
	if err := s.sameMode(data); err != nil {
		return err
	}
	raw, err := json.Marshal(data)
	if err != nil {
		return err
	}
	key, err := verifiedProviderEventKey(data.ID)
	if err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, "paystack", key, "charge.success", raw)
		if err != nil {
			return err
		}
		if !stored {
			if !resend || strings.HasPrefix(data.Reference, "adc_") {
				return nil
			}
			unsettled, err := repository.ProviderEventUnsettled(ctx, tx, id, providerEventResendAfter)
			if err != nil || !unsettled {
				return err
			}
			slog.WarnContext(ctx, "stored payment event sent to commerce again", "step", "sweep", "provider_event_id", id,
				"reference", data.Reference)
		}
		if strings.HasPrefix(data.Reference, "adc_") {
			adCharge, err := adChargeLookup(ctx, tx, data.Reference)
			if err != nil {
				return err
			}
			if adCharge == nil {
				// Roll the verified record back, so a later redelivery or sweep can still settle it.
				return repository.ErrNotFound
			}
			return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, map[string]any{
				"provider_event_id": id, "provider": "paystack", "event": "charge.success",
				"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(raw), "ad_charge": adCharge})
		}
		// The same order shape the webhook always sent, shipping and insurance included, so commerce takes its
		// fee on the goods alone.
		order, err := orderLookup(ctx, tx, data.Reference)
		if err != nil {
			return err
		}
		if order == nil {
			return repository.ErrNotFound
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, map[string]any{
			"provider_event_id": id, "provider": "paystack", "event": "charge.success",
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": json.RawMessage(raw), "order": order,
		})
	})
}

// sameMode refuses a transaction from the other Paystack mode than the configured key's: a live charge never
// settles under a test key, nor a test charge under a live one.
func (s *Services) sameMode(data verifiedTransaction) error {
	if data.Domain != "test" && data.Domain != "live" {
		return errors.New("unexpected Paystack transaction domain")
	}
	if testKey(s.Config.Paystack.APIKey) && data.Domain == "live" || liveKey(s.Config.Paystack.APIKey) && data.Domain == "test" {
		return errPaystackModeMismatch
	}
	return nil
}

func verifiedProviderEventKey(id json.Number) (string, error) {
	transactionID, err := id.Int64()
	if err != nil || transactionID <= 0 {
		return "", errors.New("invalid Paystack transaction ID")
	}
	return fmt.Sprintf("verified:%d", transactionID), nil
}

func derefInt64(v *int64) int64 {
	if v == nil {
		return 0
	}
	return *v
}

// paystackInitialize makes a hosted Paystack checkout and answers its address.
// paystackRefusedError is Paystack answering a request with a 4xx: it read the
// request and refused it, unlike an outage, which retrying may cure. Code is
// Paystack's own error code ("unsupported_currency"), "" when it sent none.
type paystackRefusedError struct {
	Status int
	Code   string
}

func (e *paystackRefusedError) Error() string {
	return fmt.Sprintf("Paystack refused the request with HTTP %d (%s)", e.Status, e.Code)
}

// paystackUnsupportedCurrency is the code Paystack answers when the merchant
// account is not enabled for the currency of a charge.
const paystackUnsupportedCurrency = "unsupported_currency"

// refusedCurrency reports whether err is Paystack saying its account does not
// take the charge's currency. It reads the error code, never the message text.
func refusedCurrency(err error) bool {
	var refused *paystackRefusedError
	return errors.As(err, &refused) && refused.Code == paystackUnsupportedCurrency
}

func (s *Services) paystackInitialize(ctx context.Context, email string, amount int64, currency, reference, callback string) (string, error) {
	if s.Config.Paystack.APIKey == "" {
		return "", errors.New("Paystack is not configured")
	}
	client := s.PaystackHTTPClient
	if client == nil {
		client = paystackHTTP
	}
	base := s.PaystackBaseURL
	if base == "" {
		base = paystackBaseURL
	}
	payload, _ := json.Marshal(map[string]any{"email": email, "amount": amount, "currency": currency, "reference": reference, "callback_url": callback})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, strings.TrimRight(base, "/")+"/transaction/initialize", strings.NewReader(string(payload)))
	if err != nil {
		return "", err
	}
	req.Header.Set("Authorization", "Bearer "+s.Config.Paystack.APIKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return "", fmt.Errorf("Paystack initialize failed: %w", err)
	}
	defer resp.Body.Close()
	var out struct {
		Status bool `json:"status"`
		Data   struct {
			URL string `json:"authorization_url"`
		} `json:"data"`
	}
	if resp.StatusCode >= 400 && resp.StatusCode < 500 {
		var refusal struct {
			Code string `json:"code"`
		}
		_ = json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&refusal)
		return "", &paystackRefusedError{Status: resp.StatusCode, Code: refusal.Code}
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 || json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&out) != nil || !out.Status || out.Data.URL == "" {
		return "", fmt.Errorf("Paystack initialize returned HTTP %d", resp.StatusCode)
	}
	return out.Data.URL, nil
}

// paystackTransferStatus is what Paystack says of the transfer made under a reference (GET /transfer/verify/{reference}):
// its status, and false when there is no such transfer (404). Any other answer, or none, is an error: the caller
// must not assume the transfer is absent.
func (s *Services) paystackTransferStatus(ctx context.Context, reference string) (status string, found bool, err error) {
	if s.Config.Paystack.APIKey == "" {
		return "", false, errors.New("Paystack is not configured")
	}
	client := s.PaystackHTTPClient
	if client == nil {
		client = paystackHTTP
	}
	base := s.PaystackBaseURL
	if base == "" {
		base = paystackBaseURL
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(base, "/")+"/transfer/verify/"+url.PathEscape(reference), nil)
	if err != nil {
		return "", false, err
	}
	req.Header.Set("Authorization", "Bearer "+s.Config.Paystack.APIKey)
	req.Header.Set("Accept", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return "", false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return "", false, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", false, &paystackHTTPError{What: "transfer lookup", Code: resp.StatusCode}
	}
	var body struct {
		Status bool `json:"status"`
		Data   struct {
			Status string `json:"status"`
		} `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&body); err != nil || !body.Status || body.Data.Status == "" {
		return "", false, errors.New("incomplete Paystack transfer response")
	}
	return body.Data.Status, true, nil
}
