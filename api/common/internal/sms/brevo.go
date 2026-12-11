package sms

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"
)

const brevoURL = "https://api.brevo.com/v3/transactionalSMS/send"

// DefaultSender is the sender name when none is set.
const DefaultSender = "Apparule"

// Why a text was not sent; Error.Code carries one of these.
const (
	CodeNoCredits    = "no_credits"
	CodeUnauthorized = "unauthorized"
	CodeBadRequest   = "bad_request"
	CodeRateLimited  = "rate_limited"
	CodeUnavailable  = "unavailable"
)

// Error is a refusal or outage from the provider, with a code that does not
// change when the provider rewords its message.
type Error struct {
	Code    string
	Status  int
	Message string
}

func (e *Error) Error() string {
	return fmt.Sprintf("brevo sms: %s (status %d): %s", e.Code, e.Status, e.Message)
}

// ValidSender reports whether name is a sender the provider takes: up to 11
// letters and digits.
func ValidSender(name string) bool {
	if name == "" || len(name) > 11 {
		return false
	}
	for _, r := range name {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9') {
			return false
		}
	}
	return true
}

// Brevo is the Brevo transactional SMS sender.
type Brevo struct {
	apiKey string
	sender string
	url    string
	client *http.Client
}

// NewBrevo builds the sender. url overrides Brevo's endpoint for tests.
func NewBrevo(apiKey, sender, url string) *Brevo {
	if url == "" {
		url = brevoURL
	}
	if sender == "" {
		sender = DefaultSender
	}
	return &Brevo{apiKey: apiKey, sender: sender, url: url, client: &http.Client{Timeout: 10 * time.Second}}
}

// Send texts one message to an E.164 number. Brevo takes the number without
// its plus.
func (b *Brevo) Send(ctx context.Context, to, text string) error {
	body, err := json.Marshal(map[string]any{
		"sender":    b.sender,
		"recipient": strings.TrimPrefix(to, "+"),
		"content":   text,
		"type":      "transactional",
	})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, b.url, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("api-key", b.apiKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	resp, err := b.client.Do(req)
	if err != nil {
		return &Error{Code: CodeUnavailable, Message: "request failed"}
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<16))
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return nil
	}
	var refusal struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	}
	_ = json.Unmarshal(raw, &refusal)
	e := &Error{Code: classify(resp.StatusCode, refusal.Code), Status: resp.StatusCode, Message: refusal.Message}
	slog.WarnContext(ctx, "brevo sms refused", "step", "sms", "status", resp.StatusCode, "brevo_code", refusal.Code, "code", e.Code)
	return e
}

func classify(status int, brevoCode string) string {
	switch {
	case brevoCode == "not_enough_credits":
		return CodeNoCredits
	case status == http.StatusUnauthorized, status == http.StatusForbidden,
		brevoCode == "unauthorized", brevoCode == "permission_denied", brevoCode == "account_under_validation":
		return CodeUnauthorized
	case status == http.StatusTooManyRequests:
		return CodeRateLimited
	case status >= 500:
		return CodeUnavailable
	case status == http.StatusPaymentRequired:
		return CodeNoCredits
	default:
		return CodeBadRequest
	}
}

// IsCode reports whether err is a provider Error with code.
func IsCode(err error, code string) bool {
	var e *Error
	return errors.As(err, &e) && e.Code == code
}
