package service_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
)

// The test designer sign-in (flows/auth.md "Test designer sign-in").
const (
	testDesignerEmail = "test.designer@cuesoft.io"
	testDesignerCode  = "161803"
)

// The fixed test designer code works only at its exact address, sends nothing, creates the account there, and
// that account may become a designer and hold payout details (unlike the review sign-up account).
func TestTestDesignerFixedCodeSignsInAndMayBecomeADesigner(t *testing.T) {
	e := reviewSetup(t)
	e.s.Config.Auth.TestDesignerEmail, e.s.Config.Auth.TestDesignerCode = testDesignerEmail, testDesignerCode
	for _, addr := range []string{"x" + testDesignerEmail, reviewEmail} {
		e.requestCode(t, addr)
		if _, err := e.verify(addr, testDesignerCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("the test designer code opened %s: %v", addr, err)
		}
		e.clock.advance(time.Minute)
	}
	sent := e.mail.count()
	e.requestCode(t, testDesignerEmail)
	if e.mail.count() != sent {
		t.Fatal("a code request at the test designer address sent an email")
	}
	token, err := e.verify(testDesignerEmail, testDesignerCode, owner)
	if err != nil {
		t.Fatalf("the test designer code at its address: %v", err)
	}
	account := signedInAs(t, token)
	p, err := e.s.ResolveSession(context.Background(), mustClaims(t, e, account))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := enableAdultDesigner(e.s, context.Background(), p, "Test", ""); err != nil {
		t.Fatalf("the test designer could not become a designer: %v", err)
	}
}

// Production never takes the fixed code, and a half-set pair is off.
func TestTestDesignerIsOffInProductionAndUnlessBothAreSet(t *testing.T) {
	for name, set := range map[string]struct {
		email, code string
		production  bool
	}{
		"production":   {testDesignerEmail, testDesignerCode, true},
		"address only": {testDesignerEmail, "", false},
		"code only":    {"", testDesignerCode, false},
	} {
		e := reviewSetup(t)
		a := &e.s.Config.Auth
		a.TestDesignerEmail, a.TestDesignerCode, a.Production = set.email, set.code, set.production
		e.requestCode(t, testDesignerEmail)
		if _, err := e.verify(testDesignerEmail, testDesignerCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("%s: the fixed code signed in: %v", name, err)
		}
	}
}
