package service_test

import (
	"context"
	"regexp"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
)

// textbox is the fake SMS provider: it records every text.
type textbox struct {
	mu   sync.Mutex
	sent []struct{ to, text string }
	err  error
}

func (b *textbox) Send(_ context.Context, to, text string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.err != nil {
		return b.err
	}
	b.sent = append(b.sent, struct{ to, text string }{to, text})
	return nil
}

func (b *textbox) lastCode(t *testing.T) string {
	t.Helper()
	b.mu.Lock()
	defer b.mu.Unlock()
	if len(b.sent) == 0 {
		t.Fatal("no text was sent")
	}
	m := regexp.MustCompile(`code is (\d{6})\.`).FindStringSubmatch(b.sent[len(b.sent)-1].text)
	if m == nil {
		t.Fatalf("no code in %q", b.sent[len(b.sent)-1].text)
	}
	return m[1]
}

const phoneBinding = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-AbCde"

func TestPhoneSignInCreatesThenReusesTheAccount(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	box := &textbox{}
	e.s.SMS = box
	if !e.s.PhoneEnabled() {
		t.Fatal("phone sign-in should be on with a provider")
	}
	if err := e.s.RequestPhoneCode(ctx, "+234 801 234 5678", phoneBinding, "src"); err != nil {
		t.Fatal(err)
	}
	if box.sent[0].to != "+2348012345678" {
		t.Fatalf("texted %q", box.sent[0].to)
	}
	if _, err := e.s.VerifyPhoneCode(ctx, "+2348012345678", "000000", phoneBinding); err != auth.ErrEmailCodeInvalid {
		t.Fatalf("a wrong code: %v", err)
	}
	if _, err := e.s.VerifyPhoneCode(ctx, "+2348012345678", box.lastCode(t), "AnotherBindingAnotherBindingAnotherBinding1"); err != auth.ErrEmailCodeInvalid {
		t.Fatalf("the right code with another binding: %v", err)
	}
	token, err := e.s.VerifyPhoneCode(ctx, "+2348012345678", box.lastCode(t), phoneBinding)
	if err != nil || token == "" {
		t.Fatalf("verify: %q %v", token, err)
	}
	if _, err := e.s.VerifyPhoneCode(ctx, "+2348012345678", box.lastCode(t), phoneBinding); err != auth.ErrEmailCodeInvalid {
		t.Fatalf("a spent code signed in twice: %v", err)
	}
	var accounts int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM account WHERE phone = '+2348012345678'`).Scan(&accounts)
	})
	if accounts != 1 {
		t.Fatalf("%d accounts for the number", accounts)
	}
	e.clock.advance(time.Minute)
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.VerifyPhoneCode(ctx, "+2348012345678", box.lastCode(t), phoneBinding); err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM account WHERE phone = '+2348012345678'`).Scan(&accounts)
	})
	if accounts != 1 {
		t.Fatalf("a second sign-in made %d accounts", accounts)
	}
}

func TestPhoneSignInRefusesBadInputAndFastResends(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); code(err) != "phone_unavailable" {
		t.Fatalf("no provider wired: %v", err)
	}
	box := &textbox{}
	e.s.SMS = box
	if err := e.s.RequestPhoneCode(ctx, "08012345678", phoneBinding, "src"); code(err) != "invalid_request" && err == nil {
		t.Fatalf("a number without a country code: %v", err)
	}
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", "short", "src"); code(err) != "invalid_binding" {
		t.Fatalf("a bad binding: %v", err)
	}
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); err != nil {
		t.Fatal(err)
	}
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); code(err) != "rate_limited" {
		t.Fatalf("a resend inside the gap: %v", err)
	}
	box.err = context.DeadlineExceeded
	e.clock.advance(time.Minute)
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); code(err) != "phone_unavailable" {
		t.Fatalf("a provider failure: %v", err)
	}
	box.err = &sms.Error{Code: sms.CodeBadRequest, Status: 400}
	e.clock.advance(time.Minute)
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); code(err) != "phone_rejected" {
		t.Fatalf("a number the provider refuses: %v", err)
	}
	box.err = &sms.Error{Code: sms.CodeNoCredits, Status: 402}
	e.clock.advance(time.Minute)
	if err := e.s.RequestPhoneCode(ctx, "+2348012345678", phoneBinding, "src"); code(err) != "phone_unavailable" {
		t.Fatalf("no credits left: %v", err)
	}
}
