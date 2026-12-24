package service

import (
	"context"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

type bankListStub struct{ body string }

func (b bankListStub) RoundTrip(*http.Request) (*http.Response, error) {
	return &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": {"application/json"}},
		Body: io.NopCloser(strings.NewReader(b.body))}, nil
}

func bankCodes(t *testing.T, key string) map[string]bool {
	t.Helper()
	// The provider lists a bank coded 001 itself, to show a live key removes it too.
	s := &Services{Config: &config.Config{OnCloudRun: true}, Now: time.Now,
		PaystackHTTPClient: &http.Client{Transport: bankListStub{`{"status":true,"data":[{"name":"Zenith Bank","code":"057"},{"name":"Some Bank","code":"001"}],"meta":{}}`}},
		PaystackBaseURL:    "https://api.paystack.test"}
	s.Config.Paystack.SecretKey, s.Config.Paystack.APIKey = key, key
	banks, err := s.providerBanks(context.Background(), "NG")
	if err != nil {
		t.Fatal(err)
	}
	out := map[string]bool{}
	for _, b := range banks {
		out[b.Code] = true
	}
	return out
}

// The test bank (001) is listed only under a test key; any other key never lists it, so a payout account
// submitted with it is refused as an unknown bank.
func TestTestBankIsListedOnlyUnderATestKey(t *testing.T) {
	if got := bankCodes(t, "sk_test_abc"); !got[PaystackTestBankCode] || !got["057"] {
		t.Fatalf("a test key did not list 001 and the provider's banks: %v", got)
	}
	if got := bankCodes(t, "sk_live_abc"); got[PaystackTestBankCode] || !got["057"] {
		t.Fatalf("a live key listed 001 or lost a real bank: %v", got)
	}
}
