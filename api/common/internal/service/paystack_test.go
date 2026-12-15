package service

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

type paystackRoundTripper func(*http.Request) (*http.Response, error)

func (f paystackRoundTripper) RoundTrip(r *http.Request) (*http.Response, error) {
	return f(r)
}

func TestVerifiedProviderEventKeyIsStablePerTransactionID(t *testing.T) {
	first, err := verifiedProviderEventKey(json.Number("42"))
	if err != nil {
		t.Fatal(err)
	}
	retry, err := verifiedProviderEventKey(json.Number("42"))
	if err != nil {
		t.Fatal(err)
	}
	if first != "verified:42" || retry != first {
		t.Fatalf("provider keys = %q, %q; want deterministic verified:42", first, retry)
	}
}

func TestPendingVerificationReportsSkippedWhenPaystackIsNotConfigured(t *testing.T) {
	s := &Services{Config: &config.Config{}}
	checked, err := s.VerifyPendingPayment(context.Background(), "apr_order_1")
	if err != nil || checked {
		t.Fatalf("unconfigured verification = checked %v, err %v; want skipped", checked, err)
	}
}

func TestPaystackVerificationRequiresSuccessfulAPIResponseAndValidTransaction(t *testing.T) {
	tests := []struct {
		name, body string
		code       int
		wantErr    bool
	}{
		{"success transaction", `{"status":true,"data":{"id":42,"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, false},
		{"failed transaction remains a transaction response", `{"status":true,"data":{"id":42,"status":"failed","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, false},
		{"API failure", `{"status":false,"message":"not found"}`, 200, true},
		{"HTTP failure", `{"status":false}`, 503, true},
		{"malformed JSON", `{`, 200, true},
		{"missing transaction id", `{"status":true,"data":{"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"missing status", `{"status":true,"data":{"id":42,"reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"zero transaction id", `{"status":true,"data":{"id":0,"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"negative transaction id", `{"status":true,"data":{"id":-42,"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"overflow transaction id", `{"status":true,"data":{"id":9223372036854775808,"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"invalid transaction id", `{"status":true,"data":{"id":"not-an-id","status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN","domain":"test"}}`, 200, true},
		{"missing transaction domain", `{"status":true,"data":{"id":42,"status":"success","reference":"apr_order_1","amount":1000,"currency":"NGN"}}`, 200, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			client := &http.Client{Transport: paystackRoundTripper(func(r *http.Request) (*http.Response, error) {
				if r.Method != http.MethodGet || r.URL.EscapedPath() != "/transaction/verify/apr_order_1" {
					t.Errorf("unexpected request %s %s", r.Method, r.URL.EscapedPath())
				}
				if r.Header.Get("Authorization") != "Bearer sk_test_secret" {
					t.Error("authorization header missing")
				}
				return &http.Response{StatusCode: tt.code, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(tt.body)), Request: r}, nil
			})}
			got, err := requestPaystackVerification(context.Background(), client, "https://api.paystack.test", "sk_test_secret", "apr_order_1")
			if (err != nil) != tt.wantErr {
				t.Fatalf("error = %v, wantErr %v", err, tt.wantErr)
			}
			if !tt.wantErr && (got.Reference != "apr_order_1" || got.ID.String() != "42") {
				t.Fatalf("transaction = %+v", got)
			}
		})
	}
}

// A customer-borne fee: Paystack charged 1,647,209 for the 1,612,500 we asked, 34,709 fee.
func TestPaystackSettledAmountComparesWhatWasRequested(t *testing.T) {
	n := func(v string) json.Number { return json.Number(v) }
	tests := []struct {
		name                    string
		amount, requested, fees json.Number
		want                    int64
	}{
		{"fee-inclusive charge settles the requested amount", n("1647209"), n("1612500"), n("34709"), 1612500},
		{"no fee borne by the customer", n("1612500"), n("1612500"), n("0"), 1612500},
		{"requested absent falls back to amount", n("1612500"), "", "", 1612500},
		{"requested absent, fee-inclusive amount stays unequal", n("1647209"), "", "", 1647209},
		{"charged less than requested", n("1612499"), n("1612500"), n("34709"), -1},
		{"charged beyond requested plus fees", n("1647210"), n("1612500"), n("34709"), -1},
		{"overcharge with no fee stated", n("1647209"), n("1612500"), "", -1},
		{"negative fee", n("1612500"), n("1612500"), n("-1"), -1},
		{"fractional amount", n("1612500.5"), "", "", -1},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := paystackSettledAmount(tt.amount, tt.requested, tt.fees); got != tt.want {
				t.Fatalf("got %d, want %d", got, tt.want)
			}
		})
	}
}

// A charge that does not fit its requested amount still verifies; settlement rejects it, so a human sees it.
func TestPaystackVerificationParsesRequestedAmountAndFees(t *testing.T) {
	body := `{"status":true,"message":"Verification successful","data":{"id":5750000001,"domain":"test","status":"success","reference":"adc_1","amount":1647209,` +
		`"requested_amount":1612500,"fees":34709,"currency":"NGN","channel":"card","gateway_response":"Successful","fees_split":null,"customer":{"id":1,"email":"a@example.com"}}}`
	client := &http.Client{Transport: paystackRoundTripper(func(r *http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	})}
	got, err := requestPaystackVerification(context.Background(), client, "https://api.paystack.test", "sk_test_secret", "adc_1")
	if err != nil || got.RequestedAmount != "1612500" || got.Fees != "34709" {
		t.Fatalf("transaction = %+v, error = %v", got, err)
	}
	if raw, _ := json.Marshal(got); !strings.Contains(string(raw), `"requested_amount":1612500`) || !strings.Contains(string(raw), `"fees":34709`) {
		t.Fatalf("forwarded %s", raw)
	}
}
