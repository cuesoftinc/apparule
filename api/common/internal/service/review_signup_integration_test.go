package service_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The store review sign-up (flows/auth.md "Store review sign-up").
const (
	signUpEmail = "appreview.signup@cuesoft.io"
	signUpCode  = "314159"
)

// signUpSetup is the sign-in env with the review sign-in and the review sign-up both on.
func signUpSetup(t *testing.T) *signinEnv {
	t.Helper()
	e := reviewSetup(t)
	e.s.Config.Auth.ReviewSignUpEmail, e.s.Config.Auth.ReviewSignUpCode = signUpEmail, signUpCode
	return e
}

// The fixed sign-up code works only at the exact sign-up address: its request
// sends nothing, the code creates the account there, and no other address, nor
// the review address, takes it; the review code does not open the sign-up address.
func TestReviewSignUpFixedCodeWorksOnlyForItsExactAddress(t *testing.T) {
	e := signUpSetup(t)
	for _, addr := range []string{"x" + signUpEmail, "appreview.signup@cuesoft.com", reviewEmail} {
		e.requestCode(t, addr)
		if _, err := e.verify(addr, signUpCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("the sign-up code opened %s: %v", addr, err)
		}
		e.clock.advance(time.Minute)
	}
	sent := e.mail.count()
	e.requestCode(t, signUpEmail)
	if e.mail.count() != sent {
		t.Fatal("a code request at the sign-up address sent an email")
	}
	if _, err := e.verify(signUpEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the review code opened the sign-up address: %v", err)
	}
	before := e.accountCount(t)
	token, err := e.verify(signUpEmail, signUpCode, owner)
	if err != nil {
		t.Fatalf("the sign-up code at its address: %v", err)
	}
	if e.accountCount(t) != before+1 || signedInAs(t, token) == "" {
		t.Fatal("the sign-up code did not create the account")
	}
	// Off without its code: the address is an ordinary one again.
	e.s.Config.Auth.ReviewSignUpCode = ""
	e.clock.advance(time.Minute)
	e.requestCode(t, signUpEmail)
	if _, err := e.verify(signUpEmail, signUpCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the sign-up code with the feature off: %v", err)
	}
}

// The account at the sign-up address is a shopper and stays one: it can never
// become a designer or add payout details, even with a designer profile forced
// on it; deleting it works as for anyone.
func TestReviewSignUpAccountIsRefusedDesignerAndPayout(t *testing.T) {
	e := signUpSetup(t)
	ctx := context.Background()
	e.requestCode(t, signUpEmail)
	token, err := e.verify(signUpEmail, signUpCode, owner)
	if err != nil {
		t.Fatal(err)
	}
	account := signedInAs(t, token)
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, account))
	if err != nil {
		t.Fatal(err)
	}
	refused := func(what string, err error) {
		t.Helper()
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 403 || apiErr.Details["reason"] != "review_signup" {
			t.Fatalf("%s: %v", what, err)
		}
	}
	_, err = enableAdultDesigner(e.s, ctx, p, "Sign Up", "")
	refused("designer", err)
	// A designer profile put there by hand still takes no payout details.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := repository.EnableDesigner(ctx, tx, account, "Sign Up", "")
		return err
	})
	if p, err = e.s.ResolveSession(ctx, mustClaims(t, e, account)); err != nil || p.DesignerID == nil {
		t.Fatalf("designer profile: %v", err)
	}
	_, err = e.s.SubmitPayoutAccount(ctx, p, "058", "0123456789")
	refused("payout account", err)
	_, err = e.s.StartConnectOnboarding(ctx, p, "https://apparule.test/back", "https://apparule.test/again")
	refused("connect onboarding", err)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `DELETE FROM designer_profile WHERE account_id = $1`, account)
		return err
	})
	if p, err = e.s.ResolveSession(ctx, mustClaims(t, e, account)); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatalf("delete: %v", err)
	}
}
