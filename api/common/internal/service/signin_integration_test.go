package service_test

import (
	"context"
	"errors"
	"fmt"
	"net/http/httptest"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/auth/appletest"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// inbox records every email the service sends.
type inbox struct {
	mu   sync.Mutex
	sent []mail.Message
	err  error
}

func (i *inbox) Send(_ context.Context, m mail.Message) error {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.err != nil {
		return i.err
	}
	i.sent = append(i.sent, m)
	return nil
}

func (i *inbox) count() int {
	i.mu.Lock()
	defer i.mu.Unlock()
	return len(i.sent)
}

func (i *inbox) lastCode(t *testing.T) string {
	t.Helper()
	i.mu.Lock()
	defer i.mu.Unlock()
	if len(i.sent) == 0 {
		t.Fatal("no email was sent")
	}
	m := regexp.MustCompile(`code is (\d{6})\.`).FindStringSubmatch(i.sent[len(i.sent)-1].Text)
	if m == nil {
		t.Fatalf("no code in %q", i.sent[len(i.sent)-1].Text)
	}
	return m[1]
}

// clock is a movable time source.
type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) now() time.Time { c.mu.Lock(); defer c.mu.Unlock(); return c.t }
func (c *clock) advance(d time.Duration) {
	c.mu.Lock()
	c.t = c.t.Add(d)
	c.mu.Unlock()
}

type signinEnv struct {
	*env
	mail   *inbox
	clock  *clock
	issuer *appletest.Issuer
	apple  *auth.Apple
}

// signinSetup is the integration env with sign-in configured: a clock, an
// inbox, and an Apple client talking to the local test issuer.
func signinSetup(t *testing.T) *signinEnv {
	t.Helper()
	e := setup(t)
	issuer, err := appletest.New("io.cuesoft.apparule.web.test", "TESTTEAM01", "TESTKEY001")
	if err != nil {
		t.Fatal(err)
	}
	srv := httptest.NewServer(issuer.Handler())
	t.Cleanup(srv.Close)
	issuer.BaseURL = srv.URL
	pem, _ := issuer.ClientKeyPEM()
	apple, err := auth.NewApple(auth.AppleConfig{ClientID: issuer.ClientID, TeamID: issuer.TeamID, KeyID: issuer.KeyID,
		PrivateKey: pem, RedirectURI: "http://localhost:3000/api/v1/auth/sso/apple/callback", BaseURL: srv.URL})
	if err != nil {
		t.Fatal(err)
	}
	clk := &clock{t: time.Now()}
	in := &inbox{}
	e.s.Config.Auth = config.Auth{
		JWTSecret: "test-jwt-secret", JWTAccessTTL: time.Hour, SessionSecret: "test-session-secret",
		EmailCodeTTL: 10 * time.Minute, EmailCodeMaxAttempts: 5, EmailCodePerEmailHour: 5,
		EmailCodePerSourceHour: 20, EmailCodeGlobalHour: 1000, EmailCodeResendGap: 30 * time.Second,
	}
	e.s.Now = clk.now
	e.s.Mailer = in
	e.s.Apple = apple
	return &signinEnv{env: e, mail: in, clock: clk, issuer: issuer, apple: apple}
}

// appleIdentity runs the real exchange and verification against the test issuer.
func (e *signinEnv) appleIdentity(t *testing.T, u appletest.User, name string) *auth.AppleIdentity {
	t.Helper()
	const nonce = "n-123"
	tokens, err := e.apple.ExchangeCode(context.Background(), e.issuer.NewCode(appletest.Code{User: u, Nonce: nonce}))
	if err != nil {
		t.Fatal(err)
	}
	id, err := e.apple.VerifyIDToken(context.Background(), tokens.IDToken, nonce)
	if err != nil {
		t.Fatal(err)
	}
	id.RefreshToken, id.Name = tokens.RefreshToken, name
	return id
}

func (e *signinEnv) accountRow(t *testing.T, id string) (email, display string, googleSub, appleSub *string, sealed []byte, state string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT email, display_name, google_sub, apple_sub, apple_refresh_ciphertext, deletion_state FROM account WHERE id = $1`, id).
			Scan(&email, &display, &googleSub, &appleSub, &sealed, &state)
	})
	return
}

func (e *signinEnv) accountCount(t *testing.T) (n int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM account`).Scan(&n)
	})
	return
}

func (e *signinEnv) requestCode(t *testing.T, email string) {
	t.Helper()
	if err := e.s.RequestEmailCode(context.Background(), email, "src1"); err != nil {
		t.Fatalf("request code: %v", err)
	}
}

func TestAppleFirstSignInCreatesTheAccountAndKeepsTheTokenSealed(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	u := appletest.User{Sub: "apple-sub-1", Email: "ada@example.com"}
	id := e.appleIdentity(t, u, "Ada Lovelace")

	accountID, err := e.s.SignInApple(ctx, id)
	if err != nil {
		t.Fatal(err)
	}
	email, display, google, apple, sealed, state := e.accountRow(t, accountID)
	if email != "ada@example.com" || display != "Ada Lovelace" || google != nil || apple == nil || *apple != "apple-sub-1" || state != "active" {
		t.Fatalf("row = %q %q google=%v apple=%v %q", email, display, google, apple, state)
	}
	if len(sealed) == 0 || strings.Contains(string(sealed), id.RefreshToken) {
		t.Fatal("the refresh token must be stored sealed, not in the clear")
	}
	open, err := auth.OpenSessionToken("test-session-secret", sealed, []byte("apple:"+accountID))
	if err != nil || open != id.RefreshToken {
		t.Fatalf("sealed token does not open to the refresh token: %v", err)
	}

	// Apple sends the name once: the second sign-in carries none and keeps the account as it is.
	again, err := e.s.SignInApple(ctx, e.appleIdentity(t, u, ""))
	if err != nil || again != accountID {
		t.Fatalf("second sign-in = %q, %v; want %q", again, err, accountID)
	}
	if _, display, _, _, _, _ := e.accountRow(t, accountID); display != "Ada Lovelace" {
		t.Fatalf("display name = %q after a nameless sign-in", display)
	}
	if n := e.accountCount(t); n != 1 {
		t.Fatalf("%d accounts", n)
	}

	// The account answers GET /me even with no Google subject.
	token, err := e.s.IssueSession(ctx, accountID)
	if err != nil {
		t.Fatal(err)
	}
	claims, err := auth.ParseToken("test-jwt-secret", token)
	if err != nil {
		t.Fatal(err)
	}
	principal, err := e.s.ResolveSession(ctx, claims)
	if err != nil {
		t.Fatal(err)
	}
	me, err := e.s.Me(ctx, principal)
	if err != nil || me.GoogleSub != "" || me.Email != "ada@example.com" {
		t.Fatalf("me = %+v, %v", me, err)
	}
}

func TestAppleWithoutAGivenNameUsesAFriendlyName(t *testing.T) {
	e := signinSetup(t)
	id := e.appleIdentity(t, appletest.User{Sub: "s", Email: "abc123@privaterelay.appleid.com", Relay: true}, "")
	accountID, err := e.s.SignInApple(context.Background(), id)
	if err != nil {
		t.Fatal(err)
	}
	email, display, _, _, _, _ := e.accountRow(t, accountID)
	if email != "abc123@privaterelay.appleid.com" || display != "Apple user" {
		t.Fatalf("email %q display %q", email, display)
	}
}

func TestAppleLinksToAnExistingAccountByVerifiedEmail(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	google, err := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "Ada@Example.com", Name: "Ada G"})
	if err != nil {
		t.Fatal(err)
	}
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada Apple")
	got, err := e.s.SignInApple(ctx, id)
	if err != nil || got != google {
		t.Fatalf("apple sign-in = %q, %v; want the Google account %q", got, err, google)
	}
	_, display, gsub, asub, _, _ := e.accountRow(t, google)
	if display != "Ada G" || gsub == nil || *gsub != "g-1" || asub == nil || *asub != "a-1" {
		t.Fatalf("linked row: display %q google %v apple %v", display, gsub, asub)
	}
	if again, _ := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "ada@example.com"}); again != google {
		t.Fatal("Google no longer finds the linked account")
	}
	if n := e.accountCount(t); n != 1 {
		t.Fatalf("%d accounts after linking", n)
	}
}

func TestAppleRelayAndUnverifiedEmailsNeverLink(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	google, _ := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "ada@example.com"})
	for name, u := range map[string]appletest.User{
		"relay":      {Sub: "a-relay", Email: "ada@example.com", Relay: true},
		"unverified": {Sub: "a-unverified", Email: "ada@example.com", Unverified: true},
	} {
		got, err := e.s.SignInApple(ctx, e.appleIdentity(t, u, ""))
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if got == google {
			t.Fatalf("%s: linked to an account by an address Apple did not vouch for", name)
		}
	}
}

func TestAppleSubjectConflict(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	if _, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "")); err != nil {
		t.Fatal(err)
	}
	_, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-2", Email: "ada@example.com"}, ""))
	if !errors.Is(err, auth.ErrAppleAccountConflict) {
		t.Fatalf("err = %v, want ErrAppleAccountConflict", err)
	}
}

func TestAppleIdentityWithoutEmailCannotCreateAnAccount(t *testing.T) {
	e := signinSetup(t)
	_, err := e.s.SignInApple(context.Background(), &auth.AppleIdentity{Sub: "a-1"})
	if !errors.Is(err, auth.ErrAppleNoEmail) {
		t.Fatalf("err = %v", err)
	}
	if n := e.accountCount(t); n != 0 {
		t.Fatalf("%d accounts", n)
	}
}

func TestEmailCodeSignInAndReplay(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "  Grace@Example.com ")
	if e.mail.count() != 1 || e.mail.sent[0].To != "grace@example.com" {
		t.Fatalf("sent = %+v", e.mail.sent)
	}
	code := e.mail.lastCode(t)

	// At rest the code is only a keyed hash.
	var stored string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT code_hash FROM email_login_code WHERE email = 'grace@example.com'`).Scan(&stored)
	})
	if stored == code || len(stored) != 64 || stored != auth.HashEmailCode("test-session-secret", "grace@example.com", code) {
		t.Fatalf("stored = %q", stored)
	}

	token, err := e.s.VerifyEmailCode(ctx, "grace@example.com", code)
	if err != nil {
		t.Fatal(err)
	}
	claims, err := auth.ParseToken("test-jwt-secret", token)
	if err != nil {
		t.Fatal(err)
	}
	p, err := e.s.ResolveSession(ctx, claims)
	if err != nil || p.Email != "grace@example.com" {
		t.Fatalf("principal = %+v, %v", p, err)
	}
	email, display, google, apple, _, _ := e.accountRow(t, claims.Subject)
	if email != "grace@example.com" || display != "grace" || google != nil || apple != nil {
		t.Fatalf("new account = %q %q google=%v apple=%v", email, display, google, apple)
	}

	// A code works once.
	if _, err := e.s.VerifyEmailCode(ctx, "grace@example.com", code); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("replayed code err = %v", err)
	}

	// The next sign-in by the same address finds the same account.
	e.clock.advance(time.Minute)
	e.requestCode(t, "grace@example.com")
	again, err := e.s.VerifyEmailCode(ctx, "grace@example.com", e.mail.lastCode(t))
	if err != nil {
		t.Fatal(err)
	}
	c2, _ := auth.ParseToken("test-jwt-secret", again)
	if c2.Subject != claims.Subject || e.accountCount(t) != 1 {
		t.Fatalf("second sign-in made a new account (%d accounts)", e.accountCount(t))
	}
}

func TestEmailCodeLinksToTheAccountWithThatAddress(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	google, _ := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "ada@example.com"})
	e.requestCode(t, "ADA@example.com")
	token, err := e.s.VerifyEmailCode(ctx, "ada@example.com", e.mail.lastCode(t))
	if err != nil {
		t.Fatal(err)
	}
	if c, _ := auth.ParseToken("test-jwt-secret", token); c.Subject != google {
		t.Fatalf("signed in as %q, want the Google account %q", c.Subject, google)
	}
}

func TestEmailCodeWrongAttemptsSpendTheCode(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	wrong := "000000"
	if good == wrong {
		wrong = "000001"
	}
	for i := 0; i < 5; i++ {
		if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", wrong); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("guess %d err = %v", i, err)
		}
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", good); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the right code after 5 wrong guesses err = %v: it must be spent", err)
	}
	if e.accountCount(t) != 0 {
		t.Fatal("a spent code created an account")
	}
}

func TestEmailCodeAFewWrongGuessesDoNotSpendIt(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	wrong := "000000"
	if good == wrong {
		wrong = "000001"
	}
	for i := 0; i < 4; i++ {
		_, _ = e.s.VerifyEmailCode(ctx, "a@example.com", wrong)
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", good); err != nil {
		t.Fatalf("4 wrong guesses spent the code: %v", err)
	}
}

func TestEmailCodeExpires(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(10*time.Minute + time.Second)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("expired code err = %v", err)
	}
}

func TestEmailCodeStillWorksJustBeforeExpiry(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(9*time.Minute + 59*time.Second)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code); err != nil {
		t.Fatalf("code inside its 10 minutes: %v", err)
	}
}

func TestEmailCodeNewRequestEndsTheOldOne(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "a@example.com")
	first := e.mail.lastCode(t)
	e.clock.advance(time.Minute)
	e.requestCode(t, "a@example.com")
	second := e.mail.lastCode(t)
	if first != second {
		if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", first); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("the replaced code err = %v", err)
		}
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", second); err != nil {
		t.Fatalf("the latest code: %v", err)
	}
}

func TestEmailCodeCodeForAnotherAddressDoesNotWork(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	e.requestCode(t, "b@example.com")
	codeB := e.mail.lastCode(t)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", codeB); err != nil && !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatal(err)
	} else if err == nil && codeB != "" {
		// Only possible when both addresses drew the same six digits.
		if e.mail.sent[0].Text == e.mail.sent[1].Text {
			t.Skip("both addresses drew the same code")
		}
		t.Fatal("a code for another address signed this one in")
	}
}

func TestEmailCodeRateLimits(t *testing.T) {
	ctx := context.Background()
	t.Run("resend gap", func(t *testing.T) {
		e := signinSetup(t)
		e.requestCode(t, "a@example.com")
		err := e.s.RequestEmailCode(ctx, "a@example.com", "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter != 30*time.Second {
			t.Fatalf("immediate second request err = %v", err)
		}
		if e.mail.count() != 1 {
			t.Fatal("a refused request sent an email")
		}
		e.clock.advance(31 * time.Second)
		e.requestCode(t, "a@example.com")
	})
	t.Run("per address per hour", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 5; i++ {
			e.requestCode(t, "a@example.com")
			e.clock.advance(31 * time.Second)
		}
		err := e.s.RequestEmailCode(ctx, "a@example.com", "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("6th request in the hour err = %v", err)
		}
		if err := e.s.RequestEmailCode(ctx, "other@example.com", "src2"); err != nil {
			t.Fatalf("another address was limited too: %v", err)
		}
		e.clock.advance(time.Hour)
		e.requestCode(t, "a@example.com")
	})
	t.Run("per source per hour", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodePerSourceHour = 3
		for i := 0; i < 3; i++ {
			if err := e.s.RequestEmailCode(ctx, fmt.Sprintf("u%d@example.com", i), "src1"); err != nil {
				t.Fatal(err)
			}
		}
		err := e.s.RequestEmailCode(ctx, "u9@example.com", "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("4th request from one source err = %v", err)
		}
		if err := e.s.RequestEmailCode(ctx, "u9@example.com", "src2"); err != nil {
			t.Fatalf("a different source was limited: %v", err)
		}
	})
	t.Run("overall per hour", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodeGlobalHour = 2
		for i := 0; i < 2; i++ {
			if err := e.s.RequestEmailCode(ctx, fmt.Sprintf("u%d@example.com", i), fmt.Sprintf("s%d", i)); err != nil {
				t.Fatal(err)
			}
		}
		var apiErr *service.Error
		if err := e.s.RequestEmailCode(ctx, "u9@example.com", "s9"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("overall limit err = %v", err)
		}
	})
}

func TestEmailCodeRejectsBadAddresses(t *testing.T) {
	e := signinSetup(t)
	for _, bad := range []string{"", "nope", "a@b", "Ada <a@example.com>", "a@example.com\r\nBcc: x@y.z"} {
		err := e.s.RequestEmailCode(context.Background(), bad, "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 422 {
			t.Errorf("%q: err = %v", bad, err)
		}
	}
	if e.mail.count() != 0 {
		t.Fatal("a bad address was mailed")
	}
	for _, bad := range []string{"12345", "1234567", "abcdef", ""} {
		if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", bad); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Errorf("code %q err = %v", bad, err)
		}
	}
}

func TestEmailCodeSendFailureLeavesNoUsableCode(t *testing.T) {
	e := signinSetup(t)
	e.mail.err = errors.New("brevo down")
	err := e.s.RequestEmailCode(context.Background(), "a@example.com", "src1")
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != 503 || apiErr.Code != "email_unavailable" {
		t.Fatalf("err = %v", err)
	}
	var n int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM email_login_code`).Scan(&n)
	})
	if n != 0 {
		t.Fatalf("%d codes left after a failed send", n)
	}
	// The failed send does not count against the resend gap.
	e.mail.err = nil
	e.requestCode(t, "a@example.com")
}

func TestEmailCodeWithNoMailerIsUnavailable(t *testing.T) {
	e := signinSetup(t)
	e.s.Mailer = nil
	err := e.s.RequestEmailCode(context.Background(), "a@example.com", "src1")
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != 503 {
		t.Fatalf("err = %v", err)
	}
}

func TestEmailCodeConcurrentVerificationSignsInOnce(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	var wg sync.WaitGroup
	var mu sync.Mutex
	wins := 0
	for i := 0; i < 6; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code); err == nil {
				mu.Lock()
				wins++
				mu.Unlock()
			}
		}()
	}
	wg.Wait()
	if wins != 1 || e.accountCount(t) != 1 {
		t.Fatalf("%d concurrent verifications succeeded, %d accounts: want exactly 1 and 1", wins, e.accountCount(t))
	}
}

func TestEmailCodeSuspendedAccountCannotSignIn(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id, _ := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "a@example.com"})
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = now() WHERE id = $1`, id)
		return err
	})
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", code); !errors.Is(err, auth.ErrAccountDisabled) {
		t.Fatalf("suspended account err = %v", err)
	}
	// Asking for a code for it is answered like any other and sends nothing.
	before := e.mail.count()
	e.clock.advance(time.Minute)
	if err := e.s.RequestEmailCode(ctx, "a@example.com", "src1"); err != nil {
		t.Fatalf("request for a suspended account: %v", err)
	}
	if e.mail.count() != before {
		t.Fatal("a code was mailed to a suspended account")
	}
}

func TestDeletedAccountsCannotSignIn(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	p := e.signIn(t, "g-9", "gone@example.com")
	// An Apple identity on the same account.
	apple := e.appleIdentity(t, appletest.User{Sub: "a-9", Email: "gone@example.com"}, "")
	if id, err := e.s.SignInApple(ctx, apple); err != nil || id != p.AccountID {
		t.Fatalf("link: %q %v", id, err)
	}
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}

	if _, err := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-9", Email: "gone@example.com"}); !errors.Is(err, auth.ErrAccountDeleting) {
		t.Errorf("google err = %v", err)
	}
	if _, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-9", Email: "gone@example.com"}, "")); !errors.Is(err, auth.ErrAccountDeleting) {
		t.Errorf("apple err = %v", err)
	}
	if _, err := e.s.IssueSession(ctx, p.AccountID); !errors.Is(err, auth.ErrAccountDeleting) {
		t.Errorf("issue session err = %v", err)
	}
	before := e.mail.count()
	if err := e.s.RequestEmailCode(ctx, "gone@example.com", "src1"); err != nil {
		t.Errorf("request err = %v", err)
	}
	if e.mail.count() != before {
		t.Error("a code was mailed to an account being deleted")
	}
	if _, err := e.s.VerifyEmailCode(ctx, "gone@example.com", "123456"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Errorf("verify err = %v", err)
	}
	if n := e.accountCount(t); n != 1 {
		t.Errorf("%d accounts: a refused sign-in made a new one", n)
	}
}

func TestDeletingAnAppleAccountRevokesAppleAndClearsTheToken(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada")
	accountID, err := e.s.SignInApple(ctx, id)
	if err != nil {
		t.Fatal(err)
	}
	token, _ := e.s.IssueSession(ctx, accountID)
	claims, _ := auth.ParseToken("test-jwt-secret", token)
	p, err := e.s.ResolveSession(ctx, claims)
	if err != nil {
		t.Fatal(err)
	}

	acct, err := e.s.DeleteAccount(ctx, p)
	if err != nil {
		t.Fatal(err)
	}
	if acct.DeletionState != "deletion_pending" {
		t.Fatalf("deletion_state = %q", acct.DeletionState)
	}
	if got := e.issuer.Revoked(); len(got) != 1 || got[0] != id.RefreshToken {
		t.Fatalf("apple revoked %v, want [%s]", got, id.RefreshToken)
	}
	if _, _, _, _, sealed, _ := e.accountRow(t, accountID); len(sealed) != 0 {
		t.Fatal("the sealed Apple token is still stored")
	}
	// Asking again does not revoke twice.
	if _, err := e.s.DeleteAccount(ctx, p); err != nil || len(e.issuer.Revoked()) != 1 {
		t.Fatalf("second deletion: %v, revoked %v", err, e.issuer.Revoked())
	}
}

func TestDeletionStopsWhenAppleCannotBeReached(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada")
	accountID, _ := e.s.SignInApple(ctx, id)
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))

	e.issuer.FailRevoke(true)
	_, err := e.s.DeleteAccount(ctx, p)
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != 503 || apiErr.Code != "apple_revoke_failed" {
		t.Fatalf("err = %v", err)
	}
	_, _, _, _, sealed, state := e.accountRow(t, accountID)
	if state != "active" || len(sealed) == 0 {
		t.Fatalf("a failed revoke changed the account: state %q, token kept %v", state, len(sealed) > 0)
	}

	e.issuer.FailRevoke(false)
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatalf("retry: %v", err)
	}
	if len(e.issuer.Revoked()) != 1 {
		t.Fatalf("revoked = %v", e.issuer.Revoked())
	}
}

func TestDeletionWithAppleNotConfiguredFailsClosed(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, _ := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, ""))
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	e.s.Apple = nil
	_, err := e.s.DeleteAccount(ctx, p)
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "apple_unavailable" {
		t.Fatalf("err = %v", err)
	}
	if _, _, _, _, _, state := e.accountRow(t, accountID); state != "active" {
		t.Fatalf("state = %q", state)
	}
}

func TestDeletingANonAppleAccountNeverCallsApple(t *testing.T) {
	e := signinSetup(t)
	p := e.signIn(t, "g-1", "g@example.com")
	e.issuer.FailRevoke(true) // would fail the deletion if it were called
	if _, err := e.s.DeleteAccount(context.Background(), p); err != nil {
		t.Fatal(err)
	}
	if len(e.issuer.Revoked()) != 0 {
		t.Fatalf("revoked = %v", e.issuer.Revoked())
	}
}

func TestSweepPurgesAppleAccountAndAFreshSignInStartsClean(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada")
	accountID, _ := e.s.SignInApple(ctx, id)
	token, _ := e.s.IssueSession(ctx, accountID)
	claims, _ := auth.ParseToken("test-jwt-secret", token)
	p, _ := e.s.ResolveSession(ctx, claims)
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}

	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: e.clock.now, Limits: e.s.Config.Limits}
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}

	// The old session no longer resolves.
	if _, err := e.s.ResolveSession(ctx, claims); !errors.Is(err, auth.ErrSessionInvalid) {
		t.Fatalf("old session err = %v", err)
	}
	// Signing in again with the same Apple ID is a new account, not the old one.
	again, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada Again"))
	if err != nil || again == accountID {
		t.Fatalf("fresh sign-in = %q, %v (old %q)", again, err, accountID)
	}
	if _, display, _, _, _, _ := e.accountRow(t, again); display != "Ada Again" {
		t.Fatalf("display = %q", display)
	}
}

// withOrder gives a customer an order with a designer, in the given status.
func (e *signinEnv) withOrder(t *testing.T, customerID, status string) {
	t.Helper()
	ctx := context.Background()
	designer := e.signIn(t, "g-designer", "designer@example.com")
	if _, err := e.s.EnableDesigner(ctx, designer, "Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO request (post_caption, customer_account_id, designer_id, designer_account_id, status, delivery, snapshot)
			VALUES ('A gown', $1, $2, $3, $4, '{}', '{}')`, customerID, *designer.DesignerID, designer.AccountID, status)
		return err
	})
}

func TestDeletionIsRefusedWhileMoneyIsInFlightAndAppleIsNotTouched(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, _ := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada"))
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	e.withOrder(t, accountID, "paid")

	_, err := e.s.DeleteAccount(ctx, p)
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != 409 || apiErr.Code != "account_has_active_orders" {
		t.Fatalf("err = %v", err)
	}
	if len(e.issuer.Revoked()) != 0 {
		t.Fatal("Apple was disconnected for a deletion that was refused")
	}
	if _, _, _, _, sealed, state := e.accountRow(t, accountID); state != "active" || len(sealed) == 0 {
		t.Fatalf("a refused deletion changed the account: %q", state)
	}
}

func TestSweepAnonymisesAnAccountWithOrderHistoryAndDropsItsAppleLink(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, _ := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada"))
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	e.withOrder(t, accountID, "delivered")
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}

	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: e.clock.now, Limits: e.s.Config.Limits}
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}
	email, display, _, apple, sealed, state := e.accountRow(t, accountID)
	if !strings.HasPrefix(email, "deleted+") || display != "Deleted user" || apple != nil || len(sealed) != 0 || state != "active" {
		t.Fatalf("anonymised row = %q %q apple=%v sealed=%d state=%q", email, display, apple, len(sealed), state)
	}
	// The anonymised row is disabled: its old session is refused and a new sign-in is a new account.
	if _, err := e.s.IssueSession(ctx, accountID); !errors.Is(err, auth.ErrAccountDisabled) {
		t.Fatalf("issue session on the anonymised row err = %v", err)
	}
	again, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada Again"))
	if err != nil || again == accountID {
		t.Fatalf("fresh sign-in = %q, %v", again, err)
	}
}

func mustClaims(t *testing.T, e *signinEnv, accountID string) *auth.Claims {
	t.Helper()
	token, err := e.s.IssueSession(context.Background(), accountID)
	if err != nil {
		t.Fatal(err)
	}
	c, err := auth.ParseToken("test-jwt-secret", token)
	if err != nil {
		t.Fatal(err)
	}
	return c
}
