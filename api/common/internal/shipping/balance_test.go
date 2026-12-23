package shipping

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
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

func TestReasonNamesAClassNeverTheCarriersWords(t *testing.T) {
	for body, want := range map[string]string{
		`{"status":false,"message":"Insufficient wallet balance","data":{"address":"12 Long Street"}}`: "400 wallet",
		`{"message":"Invalid phone number +2348012345678"}`:                                            "400 address",
		`{"detail":"Rate quote expired"}`:                                                              "400 rate",
		`<html>bad gateway</html>`:                                                                     "400 other",
	} {
		if got := Reason(&apiError{Status: 400, Body: body}); got != want {
			t.Errorf("%s: %q, want %q", body, got, want)
		}
	}
	if got := Reason(&apiError{Status: 401, Body: `{"message":"nope"}`}); got != "401 auth" {
		t.Errorf("auth: %q", got)
	}
	if got := Reason(errors.Join(ErrUnavailable, errors.New("dial"))); got != "no answer" {
		t.Errorf("unreachable: %q", got)
	}
}

func TestTerminalBalanceWithoutAmountIsUnreadable(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"status":true,"data":{"balance":5000,"currency":"ngn"}}`))
	}))
	defer srv.Close()
	tm := NewTerminal(Config{APIKey: "k", AccountNumber: "u1", BaseURL: srv.URL}, srv.Client())
	if _, err := tm.Balance(context.Background()); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("want unreadable, got %v", err)
	}
}
