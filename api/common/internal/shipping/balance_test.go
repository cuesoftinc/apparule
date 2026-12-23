package shipping

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestTerminalBalanceReadsTheWalletOfTheNamedUser(t *testing.T) {
	var asked string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = r.URL.Path + "?" + r.URL.RawQuery
		_, _ = w.Write([]byte(`{"status":true,"message":"ok","data":{"amount":6500.5,"currency":"ngn"}}`))
	}))
	defer srv.Close()
	term := NewTerminal(Config{APIKey: "k", AccountNumber: "user-1", BaseURL: srv.URL}, srv.Client())
	got, err := BalancesWith(context.Background(), term)
	if err != nil || len(got) != 1 || got[0].Amount != 6500.5 || got[0].Currency != "NGN" || got[0].Carrier != "terminal" {
		t.Fatalf("balance: %+v %v", got, err)
	}
	if asked != "/users/wallet-balance?user_id=user-1" {
		t.Fatalf("asked %s", asked)
	}
}

func TestBalanceIsSkippedWithoutAnAccountOrAWallet(t *testing.T) {
	term := NewTerminal(Config{APIKey: "k"}, nil)
	if got, err := BalancesWith(context.Background(), term); err != nil || len(got) != 0 {
		t.Fatalf("terminal without a user: %+v %v", got, err)
	}
	if got, err := BalancesWith(context.Background(), &Fake{}); err != nil || len(got) != 0 {
		t.Fatalf("fake: %+v %v", got, err)
	}
}

func TestReasonKeepsTheCarriersWordsOnly(t *testing.T) {
	err := &apiError{Status: 400, Body: `{"status":false,"message":"Insufficient wallet balance","data":{"address":"12 Long Street"}}`}
	if got := Reason(err); got != "400 Insufficient wallet balance" {
		t.Fatalf("reason: %q", got)
	}
	if got := Reason(&apiError{Status: 502, Body: "<html>bad gateway</html>"}); got != "502 Bad Gateway" {
		t.Fatalf("no message: %q", got)
	}
	if got := Reason(&apiError{Status: 400, Body: `{"message":"` + strings.Repeat("x", 300) + `"}`}); len(got) > 130 {
		t.Fatalf("not trimmed: %d", len(got))
	}
	if got := Reason(errors.Join(ErrUnavailable, errors.New("dial"))); got != "no answer" {
		t.Fatalf("unreachable: %q", got)
	}
}
