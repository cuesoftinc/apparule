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
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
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
	m := regexp.MustCompile(`Code: (\d{6})\n`).FindStringSubmatch(i.sent[len(i.sent)-1].Text)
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
		EmailCodeTTL: 10 * time.Minute, EmailCodePerEmailHour: 10, EmailCodePerEmailDay: 30, EmailCodePerRequesterHour: 3, EmailCodePerRequesterDay: 4,
		EmailCodePerSourceHour: 20, EmailCodeGlobalHour: 1000, EmailCodeResendGap: 30 * time.Second,
		EmailCodeMaxAttempts: 5, EmailCodeDailyFailures: 20,
		EmailVerifySourceHour: 60, EmailVerifyGlobalHour: 30000,
	}
	e.s.Config.WebURL = "https://apparule.test" // an emailed link is absolute, as the config makes it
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
		return tx.QueryRow(ctx, `SELECT coalesce(email, ''), display_name, google_sub, apple_sub, apple_refresh_ciphertext, deletion_state FROM account WHERE id = $1`, id).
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
	if me.SignInMethod != "apple" {
		t.Fatalf("sign_in_method = %q, want apple", me.SignInMethod)
	}
}

func TestAppleWithoutAGivenNameUsesAFriendlyName(t *testing.T) {
	e := signinSetup(t)
	id := e.appleIdentity(t, appletest.User{Sub: "s", Email: "abc123@privaterelay.appleid.com", Relay: true}, "")
	accountID, err := e.s.SignInApple(context.Background(), id)
	if err != nil {
		t.Fatal(err)
	}
	email, display, _, apple, _, _ := e.accountRow(t, accountID)
	if email != "" || display != "Apple user" || apple == nil || *apple != "s" {
		t.Fatalf("a relay address was kept as the account email, or the account is not keyed on the subject: email %q display %q apple %v", email, display, apple)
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
		if email, _, _, _, _, _ := e.accountRow(t, got); email != "" {
			t.Fatalf("%s: stored %q as the account email", name, email)
		}
	}
	if email, _, _, _, _, _ := e.accountRow(t, google); email != "ada@example.com" {
		t.Fatalf("the real owner's address changed: %q", email)
	}
}

// An attacker who signs up with Apple under someone else's address (relayed or
// unverified) must not end up holding an account that address later signs in
// to: no email is stored, so the owner's email code or Google sign-in makes the
// owner's own account.
func TestAppleCannotPreHijackAnAddress(t *testing.T) {
	ctx := context.Background()
	for name, u := range map[string]appletest.User{
		"relay":      {Sub: "attacker-relay", Email: "victim@example.com", Relay: true},
		"unverified": {Sub: "attacker-unverified", Email: "victim@example.com", Unverified: true},
	} {
		t.Run(name, func(t *testing.T) {
			e := signinSetup(t)
			attacker, err := e.s.SignInApple(ctx, e.appleIdentity(t, u, ""))
			if err != nil {
				t.Fatal(err)
			}
			e.requestCode(t, "victim@example.com")
			token, err := e.s.VerifyEmailCode(ctx, "victim@example.com", e.mail.lastCode(t), owner)
			if err != nil {
				t.Fatal(err)
			}
			c, _ := auth.ParseToken("test-jwt-secret", token)
			if c.Subject == attacker {
				t.Fatal("the owner's email code signed in to the attacker's Apple account")
			}
			google, err := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-victim", Email: "victim@example.com"})
			if err != nil || google == attacker {
				t.Fatalf("Google sign-in = %q, %v: joined the attacker's account", google, err)
			}
			// The attacker's Apple account still signs in, but owns nothing of the owner's.
			again, err := e.s.SignInApple(ctx, e.appleIdentity(t, u, ""))
			if err != nil || again != attacker {
				t.Fatalf("attacker again = %q, %v", again, err)
			}
		})
	}
}

func TestOneAddressNamesOneAccount(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	if _, err := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-1", Email: "ada@example.com"}); err != nil {
		t.Fatal(err)
	}
	err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO account (google_sub, email, username) VALUES ('g-2', 'ADA@Example.com', 'ada_two')`)
		return err
	})
	if err == nil || !strings.Contains(err.Error(), "account_email_lower") {
		t.Fatalf("a second account with the same address (any case) was stored: %v", err)
	}
}

func TestAppleSubjectConflict(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	if _, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "")); err != nil {
		t.Fatal(err)
	}
	second := e.appleIdentity(t, appletest.User{Sub: "a-2", Email: "ada@example.com"}, "")
	_, err := e.s.SignInApple(ctx, second)
	if !errors.Is(err, auth.ErrAppleAccountConflict) {
		t.Fatalf("err = %v, want ErrAppleAccountConflict", err)
	}
	// The refused identity's authorization is not left behind untracked.
	if got := e.issuer.Revoked(); len(got) != 1 || got[0] != second.RefreshToken {
		t.Fatalf("revoked %v, want the refused identity's token", got)
	}
}

// A token the service cannot seal or store is revoked, not left live: no Apple
// authorization outlives the service's record of it.
func TestAppleTokenThatCannotBeKeptIsRevoked(t *testing.T) {
	ctx := context.Background()
	t.Run("sealing fails", func(t *testing.T) {
		e := signinSetup(t)
		id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "")
		e.s.Config.Auth.SessionSecret = ""
		if _, err := e.s.SignInApple(ctx, id); err == nil {
			t.Fatal("signed in with a token that could not be sealed")
		}
		if got := e.issuer.Revoked(); len(got) != 1 || got[0] != id.RefreshToken {
			t.Fatalf("revoked %v, want the unkept token", got)
		}
	})
	t.Run("storing fails", func(t *testing.T) {
		e := signinSetup(t)
		id := e.appleIdentity(t, appletest.User{Sub: "a-2", Email: "grace@example.com"}, "")
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `CREATE FUNCTION refuse_apple_token() RETURNS trigger LANGUAGE plpgsql
				AS $$ BEGIN RAISE EXCEPTION 'token store refused'; END $$;
				CREATE TRIGGER refuse_apple_token BEFORE UPDATE OF apple_refresh_ciphertext ON account
				FOR EACH ROW EXECUTE FUNCTION refuse_apple_token()`)
			return err
		})
		if _, err := e.s.SignInApple(ctx, id); err == nil {
			t.Fatal("signed in with a token that could not be stored")
		}
		if got := e.issuer.Revoked(); len(got) != 1 || got[0] != id.RefreshToken {
			t.Fatalf("revoked %v, want the unstored token", got)
		}
	})
}

func TestAppleIdentityWithoutEmailIsKeyedOnTheSubject(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, err := e.s.SignInApple(ctx, &auth.AppleIdentity{Sub: "a-1", Name: "Ada Lovelace"})
	if err != nil {
		t.Fatal(err)
	}
	email, display, google, apple, _, _ := e.accountRow(t, accountID)
	if email != "" || display != "Ada Lovelace" || google != nil || apple == nil || *apple != "a-1" {
		t.Fatalf("row = %q %q google=%v apple=%v", email, display, google, apple)
	}
	if again, err := e.s.SignInApple(ctx, &auth.AppleIdentity{Sub: "a-1"}); err != nil || again != accountID {
		t.Fatalf("second sign-in = %q, %v", again, err)
	}
	// It has a session and a /me with no address.
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	if err != nil {
		t.Fatal(err)
	}
	if me, err := e.s.Me(ctx, p); err != nil || me.Email != "" || me.Username != "adalovelace" {
		t.Fatalf("me = %+v, %v", me, err)
	}
}

// bind is a client binding made from a name: 43 url-safe characters.
func bind(name string) string { return (name + strings.Repeat("_", 43))[:43] }

// owner is the binding of the person who asked for the code in these tests.
var owner = bind("owner")

// request asks for a code the way a client with that binding, at that source, does.
func (e *signinEnv) request(email, binding, source string) error {
	return e.s.RequestEmailCode(context.Background(), email, binding, source)
}

func (e *signinEnv) requestCode(t *testing.T, email string) {
	t.Helper()
	if err := e.request(email, owner, "src1"); err != nil {
		t.Fatalf("request code: %v", err)
	}
}

func (e *signinEnv) verify(email, code, binding string) (string, error) {
	return e.s.VerifyEmailCode(context.Background(), email, code, binding)
}

func TestEmailCodeSignInAndReplay(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "  Grace@Example.com ")
	if e.mail.count() != 1 || e.mail.sent[0].To != "grace@example.com" {
		t.Fatalf("sent = %+v", e.mail.sent)
	}
	code := e.mail.lastCode(t)

	// At rest the code and its binding are only keyed hashes.
	var stored, storedBinding string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT code_hash, binding_hash FROM email_login_code WHERE email = 'grace@example.com'`).Scan(&stored, &storedBinding)
	})
	if stored == code || len(stored) != 64 || stored != auth.HashEmailCode("test-session-secret", "grace@example.com", code) {
		t.Fatalf("stored = %q", stored)
	}
	if storedBinding == owner || storedBinding != auth.HashEmailBinding("test-session-secret", "grace@example.com", owner) {
		t.Fatalf("stored binding = %q", storedBinding)
	}

	token, err := e.verify("grace@example.com", code, owner)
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
	if me, err := e.s.Me(ctx, p); err != nil || me.SignInMethod != "email" {
		t.Fatalf("sign_in_method = %+v, %v; want email", me, err)
	}

	// A code works once.
	if _, err := e.verify("grace@example.com", code, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("replayed code err = %v", err)
	}

	// The next sign-in by the same address finds the same account.
	e.clock.advance(time.Minute)
	e.requestCode(t, "grace@example.com")
	again, err := e.verify("grace@example.com", e.mail.lastCode(t), owner)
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
	token, err := e.verify("ada@example.com", e.mail.lastCode(t), owner)
	if err != nil {
		t.Fatal(err)
	}
	if c, _ := auth.ParseToken("test-jwt-secret", token); c.Subject != google {
		t.Fatalf("signed in as %q, want the Google account %q", c.Subject, google)
	}
}

// wrongCode is a six-digit code that is not good.
func wrongCode(good string) string {
	if good == "000000" {
		return "000001"
	}
	return "000000"
}

// guess tries a wrong code with a binding and checks it is answered as one.
func (e *signinEnv) guess(t *testing.T, email, good, binding string) {
	t.Helper()
	if _, err := e.verify(email, wrongCode(good), binding); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("wrong guess err = %v", err)
	}
}

func (e *signinEnv) attempts(t *testing.T, email string) (counts []int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT attempts FROM email_login_code WHERE email = $1 AND consumed_at IS NULL ORDER BY created_at DESC`, email)
		if err != nil {
			return err
		}
		counts, err = pgx.CollectRows(rows, pgx.RowTo[int])
		return err
	})
	return counts
}

// Guessing is bounded per code: a code is spent after its attempt cap of wrong
// guesses and the right code is then refused as wrong. Nothing is locked per
// address or source, so a fresh code works at once.
func TestEmailCodeIsSpentAfterItsAttemptCap(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 5; i++ {
		e.guess(t, "a@example.com", good, owner)
	}
	if _, err := e.verify("a@example.com", good, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("a code past its attempt cap still works, or is answered as a lockout: %v", err)
	}
	if e.accountCount(t) != 0 {
		t.Fatal("a spent code signed in")
	}
	e.clock.advance(time.Minute)
	if err := e.request("a@example.com", owner, "src1"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.verify("a@example.com", e.mail.lastCode(t), owner); err != nil {
		t.Fatalf("a fresh code after many wrong guesses: %v", err)
	}
}

// A wrong guess is tried on every live code of its binding and counts against
// each, so asking for more codes (a resend) does not multiply the guesses:
// after the attempt cap, all of them are spent together.
func TestEmailCodeAGuessCountsAgainstEveryLiveCodeOfItsBinding(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 1000 // only the per-code cap is under test
	var codes []string
	for i := 0; i < 5; i++ {
		if err := e.request("a@example.com", owner, fmt.Sprintf("req-%d", i)); err != nil {
			t.Fatal(err)
		}
		codes = append(codes, e.mail.lastCode(t))
		e.clock.advance(time.Second)
	}
	wrong := "000000"
	for _, c := range codes {
		if c == wrong {
			wrong = "000001"
		}
	}
	for i := 0; i < 4; i++ {
		if _, err := e.verify("a@example.com", wrong, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("guess %d err = %v", i, err)
		}
	}
	if got := e.attempts(t, "a@example.com"); len(got) != 5 || got[0] != 4 || got[4] != 4 {
		t.Fatalf("attempts per live code = %v, want four on each of five", got)
	}
	if _, err := e.verify("a@example.com", wrong, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatal(err)
	}
	for i, c := range codes {
		if _, err := e.verify("a@example.com", c, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("code %d still works after the cap: %v", i, err)
		}
	}
}

func TestEmailCodeJustUnderTheCapStillSignsIn(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 4; i++ {
		e.guess(t, "a@example.com", good, owner)
	}
	if _, err := e.verify("a@example.com", good, owner); err != nil {
		t.Fatalf("four wrong guesses spent the code: %v", err)
	}
}

// A code can be tried only with the binding it was asked with: the right code
// with another binding is wrong, and guesses with another binding write
// nothing, so nobody else can spend the attempts of the person who asked.
func TestEmailCodeNeedsTheBindingItWasAskedWith(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "victim@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 40; i++ {
		e.guess(t, "victim@example.com", good, bind(fmt.Sprintf("attacker-%d", i)))
	}
	if _, err := e.verify("victim@example.com", good, bind("attacker")); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the right code with someone else's binding err = %v", err)
	}
	if _, err := e.verify("victim@example.com", good, "short"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("a malformed binding err = %v", err)
	}
	if got := e.attempts(t, "victim@example.com"); len(got) != 1 || got[0] != 0 {
		t.Fatalf("attempts = %v: guesses without the binding spent the code's attempts", got)
	}
	if e.accountCount(t) != 0 {
		t.Fatal("a guess without the binding signed in")
	}
	if _, err := e.verify("victim@example.com", good, owner); err != nil {
		t.Fatalf("the person who asked was refused: %v", err)
	}
}

// The right code from the person who asked always works: guessers hammering the
// address, a whole service full of wrong guesses, a shared or unreadable source
// and the person's own typos leave no lockout in the way.
func TestEmailCodeTheRightCodeWorksWhateverElseIsGuessed(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 300; i++ { // far past any per-source or overall hourly figure
		e.guess(t, fmt.Sprintf("u%d@example.com", i%20), "999999", bind(fmt.Sprintf("spray-%d", i%7)))
		e.guess(t, "a@example.com", good, bind(fmt.Sprintf("spray-%d", i%7)))
	}
	for i := 0; i < 4; i++ { // the person's own typos
		e.guess(t, "a@example.com", good, owner)
	}
	if _, err := e.verify("a@example.com", good, owner); err != nil {
		t.Fatalf("the right code was refused: %v", err)
	}
}

// A binding takes only so many wrong guesses a day, however many codes are
// asked for: once at the limit, a code that has taken a wrong guess is not tried
// again, so a guesser who keeps asking gains nothing more, and the person who
// has just asked, with a binding of their own, still gets the first try.
func TestEmailCodeAddressDailyFailureLimit(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 8
	guesser := bind("guesser")
	var atLimit []int
	for i := 0; i < 6; i++ { // six codes asked by the guesser, three guesses each
		if err := e.request("v@example.com", guesser, fmt.Sprintf("g-%d", i)); err != nil {
			t.Fatal(err)
		}
		code := e.mail.lastCode(t)
		e.clock.advance(time.Minute)
		for j := 0; j < 3; j++ {
			e.guess(t, "v@example.com", code, guesser)
		}
		got := e.attempts(t, "v@example.com")
		total := 0
		for _, n := range got {
			total += n
		}
		if atLimit == nil && total >= 8 {
			atLimit = got
		}
	}
	if atLimit == nil {
		t.Fatal("the guesser never reached the daily limit")
	}
	// Past the limit only a code with no wrong guess yet is tried, and only
	// once: nothing that had taken a guess by then took another.
	final := e.attempts(t, "v@example.com")
	for i := range atLimit {
		idx := len(final) - len(atLimit) + i
		if atLimit[i] > 0 && final[idx] != atLimit[i] {
			t.Fatalf("a code at the limit kept taking guesses: %v then %v", atLimit, final)
		}
	}
	// The owner asks now: the first try of the right code works.
	e.clock.advance(time.Minute)
	e.requestCode(t, "v@example.com")
	if _, err := e.verify("v@example.com", e.mail.lastCode(t), owner); err != nil {
		t.Fatalf("the right code was refused its first try: %v", err)
	}
}

// Past the daily limit a typo spends the binding's only try on a code, so the
// next code is asked for; a day later every code is tried again.
func TestEmailCodeAfterTheDailyLimitATypoCostsTheCode(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 2
	e.requestCode(t, "v@example.com")
	spent := e.mail.lastCode(t)
	e.guess(t, "v@example.com", spent, owner)
	e.guess(t, "v@example.com", spent, owner) // the binding is at its limit
	e.clock.advance(time.Minute)
	e.requestCode(t, "v@example.com")
	fresh := e.mail.lastCode(t)
	e.guess(t, "v@example.com", fresh, owner)
	if _, err := e.verify("v@example.com", fresh, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("a second try past the daily limit err = %v", err)
	}
	e.clock.advance(25 * time.Hour)
	e.requestCode(t, "v@example.com")
	if _, err := e.verify("v@example.com", e.mail.lastCode(t), owner); err != nil {
		t.Fatalf("a day later the binding still refuses: %v", err)
	}
}

func TestEmailCodeAFewWrongGuessesDoNotSpendIt(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 4; i++ {
		e.guess(t, "a@example.com", good, owner)
	}
	if _, err := e.verify("a@example.com", good, owner); err != nil {
		t.Fatalf("4 wrong guesses spent the code: %v", err)
	}
}

func TestEmailCodeExpires(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(10*time.Minute + time.Second)
	if _, err := e.verify("a@example.com", code, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("expired code err = %v", err)
	}
}

func TestEmailCodeStillWorksJustBeforeExpiry(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(9*time.Minute + 59*time.Second)
	if _, err := e.verify("a@example.com", code, owner); err != nil {
		t.Fatalf("code inside its 10 minutes: %v", err)
	}
}

// Requests for an address by someone else, up to its hourly limit, do not end a
// code already sent, and a code of theirs cannot be used with the owner's
// binding. Using a code spends every live code of the address.
func TestEmailCodeOtherRequestsNeverEndTheOwnersCode(t *testing.T) {
	e := signinSetup(t)
	if err := e.request("a@example.com", owner, "owner-src"); err != nil {
		t.Fatal(err)
	}
	first := e.mail.lastCode(t)
	var theirs []string
	for i := 0; i < 9; i++ { // up to the per-address limit of 10
		e.clock.advance(31 * time.Second)
		if err := e.request("a@example.com", bind(fmt.Sprintf("attacker-%d", i)), fmt.Sprintf("attacker-src-%d", i)); err != nil {
			t.Fatal(err)
		}
		theirs = append(theirs, e.mail.lastCode(t))
	}
	for i, c := range theirs[:4] { // each wrong try is the owner's own, under the attempt cap
		if c != first {
			if _, err := e.verify("a@example.com", c, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
				t.Fatalf("code %d of another requester worked with the owner's binding: %v", i, err)
			}
		}
	}
	if _, err := e.verify("a@example.com", first, owner); err != nil {
		t.Fatalf("someone else's requests killed the owner's code: %v", err)
	}
	for i, c := range theirs {
		if _, err := e.verify("a@example.com", c, bind(fmt.Sprintf("attacker-%d", i))); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("a code outlived the sign-in that spent them all: %v", err)
		}
	}
}

// A resend by the same client keeps the earlier code valid: whichever of the
// emails is opened first signs in.
func TestEmailCodeAResendKeepsTheEarlierCodeValid(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	first := e.mail.lastCode(t)
	e.clock.advance(31 * time.Second)
	e.requestCode(t, "a@example.com")
	if _, err := e.verify("a@example.com", first, owner); err != nil {
		t.Fatalf("the first code died on a resend: %v", err)
	}
}

func TestEmailCodeCodeForAnotherAddressDoesNotWork(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	codeA := e.mail.lastCode(t)
	e.requestCode(t, "b@example.com")
	codeB := e.mail.lastCode(t)
	if codeA == codeB {
		t.Skip("both addresses drew the same code")
	}
	if _, err := e.verify("a@example.com", codeB, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("a code for another address err = %v", err)
	}
}

func TestEmailCodeRateLimits(t *testing.T) {
	t.Run("resend gap", func(t *testing.T) {
		e := signinSetup(t)
		e.requestCode(t, "a@example.com")
		err := e.request("a@example.com", owner, "src1")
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
	t.Run("per requester per hour", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 3; i++ {
			e.requestCode(t, "a@example.com")
			e.clock.advance(31 * time.Second)
		}
		err := e.request("a@example.com", owner, "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("4th request by one requester err = %v", err)
		}
		// Someone else asking for the same address is not stopped by it, and the
		// requester can still ask for other addresses.
		if err := e.request("a@example.com", owner, "src2"); err != nil {
			t.Fatalf("the owner was limited by another requester: %v", err)
		}
		if err := e.request("other@example.com", owner, "src1"); err != nil {
			t.Fatalf("another address was limited too: %v", err)
		}
		e.clock.advance(time.Hour)
		e.requestCode(t, "a@example.com")
	})
	t.Run("per address per hour", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 10; i++ {
			if err := e.request("a@example.com", owner, fmt.Sprintf("s%d", i)); err != nil {
				t.Fatal(err)
			}
		}
		var apiErr *service.Error
		if err := e.request("a@example.com", owner, "s99"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("11th request for one address err = %v", err)
		}
	})
	t.Run("per source per hour", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodePerSourceHour = 3
		for i := 0; i < 3; i++ {
			if err := e.request(fmt.Sprintf("u%d@example.com", i), owner, "src1"); err != nil {
				t.Fatal(err)
			}
		}
		err := e.request("u9@example.com", owner, "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("4th request from one source err = %v", err)
		}
		if err := e.request("u9@example.com", owner, "src2"); err != nil {
			t.Fatalf("a different source was limited: %v", err)
		}
	})
	t.Run("unattributed callers share one source", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodePerSourceHour = 3
		for i := 0; i < 3; i++ {
			if err := e.request(fmt.Sprintf("u%d@example.com", i), owner, ratelimit.UnattributedSource); err != nil {
				t.Fatalf("request %d: %v", i, err)
			}
		}
		var apiErr *service.Error
		if err := e.request("u9@example.com", owner, ratelimit.UnattributedSource); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("the unattributed source has no limit of its own: %v", err)
		}
		if err := e.request("u9@example.com", owner, "src2"); err != nil {
			t.Fatalf("a readable source was limited by the unattributed one: %v", err)
		}
	})
	t.Run("unattributed callers share one limit per address", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 3; i++ { // the requester limit, shared by every unreadable caller
			if err := e.request("a@example.com", bind(fmt.Sprintf("b%d", i)), ratelimit.UnattributedSource); err != nil {
				t.Fatalf("request %d: %v", i, err)
			}
			e.clock.advance(31 * time.Second)
		}
		var apiErr *service.Error
		if err := e.request("a@example.com", bind("b9"), ratelimit.UnattributedSource); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("unreadable callers did not share the per-address requester limit: %v", err)
		}
	})
	t.Run("per address per day", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodePerEmailDay = 5
		for i := 0; i < 5; i++ { // five different sources over twenty minutes, under the hourly limit
			if err := e.request("a@example.com", owner, fmt.Sprintf("s%d", i)); err != nil {
				t.Fatalf("request %d: %v", i, err)
			}
			e.clock.advance(5 * time.Minute)
		}
		var apiErr *service.Error
		if err := e.request("a@example.com", owner, "s99"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("6th request for one address in a day err = %v", err)
		}
		if e.mail.count() != 5 {
			t.Fatalf("%d emails for 5 allowed requests: a refused request sent mail", e.mail.count())
		}
		e.clock.advance(22 * time.Hour) // 22h35m after the first, still inside the day
		if err := e.request("a@example.com", owner, "s100"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("a request inside the day err = %v", err)
		}
		if err := e.request("other@example.com", owner, "s101"); err != nil {
			t.Fatalf("another address was limited too: %v", err)
		}
		e.clock.advance(2 * time.Hour) // all five are over a day old
		if err := e.request("a@example.com", owner, "s102"); err != nil {
			t.Fatalf("a day later the binding still refuses: %v", err)
		}
	})
	t.Run("overall per hour", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodeGlobalHour = 2
		for i := 0; i < 2; i++ {
			if err := e.request(fmt.Sprintf("u%d@example.com", i), owner, fmt.Sprintf("s%d", i)); err != nil {
				t.Fatal(err)
			}
		}
		var apiErr *service.Error
		if err := e.request("u9@example.com", owner, "s9"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("overall limit err = %v", err)
		}
	})
}

func TestEmailCodeRejectsBadAddressesAndBindings(t *testing.T) {
	e := signinSetup(t)
	for _, bad := range []string{"", "nope", "a@b", "Ada <a@example.com>", "a@example.com\r\nBcc: x@y.z"} {
		err := e.request(bad, owner, "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 422 {
			t.Errorf("%q: err = %v", bad, err)
		}
	}
	for _, bad := range []string{"", "short", owner + "x", strings.Repeat("=", 43), strings.Repeat("é", 22)} {
		err := e.request("a@example.com", bad, "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 400 || apiErr.Code != "invalid_binding" {
			t.Errorf("binding %q: err = %v", bad, err)
		}
	}
	if e.mail.count() != 0 {
		t.Fatal("a bad request was mailed")
	}
	for _, bad := range []string{"12345", "1234567", "abcdef", ""} {
		if _, err := e.verify("a@example.com", bad, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Errorf("code %q err = %v", bad, err)
		}
	}
}

func TestEmailCodeSendFailureLeavesNoUsableCode(t *testing.T) {
	e := signinSetup(t)
	e.mail.err = errors.New("brevo down")
	err := e.request("a@example.com", owner, "src1")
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

// cancelling is a mailer that fails because the request was cancelled under it.
type cancellingMailer struct{ cancel context.CancelFunc }

func (m cancellingMailer) Send(ctx context.Context, _ mail.Message) error {
	m.cancel()
	return ctx.Err()
}

// A send that fails because the request was cancelled still removes the code
// it stored, so no unsent row counts against the address's request limits.
func TestEmailCodeCancelledSendLeavesNoCodeRow(t *testing.T) {
	e := signinSetup(t)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	e.s.Mailer = cancellingMailer{cancel: cancel}
	if err := e.s.RequestEmailCode(ctx, "a@example.com", owner, "src1"); err == nil {
		t.Fatal("a cancelled send was reported as sent")
	}
	var n int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM email_login_code`).Scan(&n)
	})
	if n != 0 {
		t.Fatalf("%d unsent codes left after a cancelled send", n)
	}
}

func TestEmailCodeWithNoMailerIsUnavailable(t *testing.T) {
	e := signinSetup(t)
	e.s.Mailer = nil
	err := e.request("a@example.com", owner, "src1")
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
			if _, err := e.verify("a@example.com", code, owner); err == nil {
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
	if _, err := e.verify("a@example.com", code, owner); !errors.Is(err, auth.ErrAccountDisabled) {
		t.Fatalf("suspended account err = %v", err)
	}
}

// Asking for a code answers, limits and mails alike for every account state,
// so neither the answer nor its timing tells an account apart.
func TestEmailCodeRequestIsTheSameForEveryAccountState(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	active := e.signIn(t, "g-active", "active@example.com")
	_ = active
	suspended, _ := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-susp", Email: "suspended@example.com"})
	deleting := e.signIn(t, "g-del", "deleting@example.com")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = now() WHERE id = $1`, suspended)
		return err
	})
	if _, err := e.s.DeleteAccount(ctx, deleting); err != nil {
		t.Fatal(err)
	}
	for _, addr := range []string{"nobody@example.com", "active@example.com", "suspended@example.com", "deleting@example.com"} {
		before := e.mail.count()
		if err := e.request(addr, owner, "src-"+addr); err != nil {
			t.Fatalf("%s: first request err = %v", addr, err)
		}
		if e.mail.count() != before+1 {
			t.Fatalf("%s: no code was mailed", addr)
		}
		var apiErr *service.Error
		if err := e.request(addr, owner, "src-"+addr); !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter != 30*time.Second {
			t.Fatalf("%s: immediate re-request err = %v, want the same 429 as every address", addr, err)
		}
	}
}

// backdate moves an account's deletion request past the grace.
func (e *signinEnv) backdate(t *testing.T, accountID string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET deletion_requested_at = now() - interval '31 days' WHERE id = $1`, accountID)
		return err
	})
}

func (e *signinEnv) sweeper() *sweep.Sweeper {
	return &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: e.clock.now, Limits: e.s.Config.Limits}
}

func (e *signinEnv) notices(t *testing.T, accountID string) (n int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'deletion_cancelled'`, accountID).Scan(&n)
	})
	return n
}

// Signing in during the 30 days, by any method, cancels the deletion, leaves an
// in-app notice and emails the account's address.
func TestSigningInDuringTheGraceCancelsDeletion(t *testing.T) {
	ctx := context.Background()
	methods := map[string]func(e *signinEnv) (string, error){
		"google": func(e *signinEnv) (string, error) {
			return e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-9", Email: "gone@example.com"})
		},
		"apple": func(e *signinEnv) (string, error) {
			return e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-9", Email: "gone@example.com"}, ""))
		},
		"email code": func(e *signinEnv) (string, error) {
			if err := e.request("gone@example.com", owner, "src-owner"); err != nil {
				return "", err
			}
			token, err := e.verify("gone@example.com", e.mail.lastCode(t), owner)
			if err != nil {
				return "", err
			}
			c, err := auth.ParseToken("test-jwt-secret", token)
			if err != nil {
				return "", err
			}
			return c.Subject, nil
		},
	}
	for name, signIn := range methods {
		t.Run(name, func(t *testing.T) {
			e := signinSetup(t)
			p := e.signIn(t, "g-9", "gone@example.com")
			if id, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-9", Email: "gone@example.com"}, "")); err != nil || id != p.AccountID {
				t.Fatalf("link: %q %v", id, err)
			}
			if _, err := e.s.DeleteAccount(ctx, p); err != nil {
				t.Fatal(err)
			}
			if _, _, _, _, _, state := e.accountRow(t, p.AccountID); state != "deletion_pending" {
				t.Fatalf("state = %q", state)
			}
			mailed := e.mail.count()

			got, err := signIn(e)
			if err != nil || got != p.AccountID {
				t.Fatalf("sign-in = %q, %v; want the same account back", got, err)
			}
			if _, _, _, _, _, state := e.accountRow(t, p.AccountID); state != "active" {
				t.Fatalf("state after sign-in = %q, want active", state)
			}
			if n := e.notices(t, p.AccountID); n != 1 {
				t.Fatalf("%d cancellation notices", n)
			}
			var notice *mail.Message
			for i := range e.mail.sent[mailed:] {
				if m := e.mail.sent[mailed+i]; strings.Contains(m.Subject, "deletion was cancelled") {
					notice = &m
				}
			}
			if notice == nil || notice.To != "gone@example.com" {
				t.Fatalf("no cancellation email: %+v", e.mail.sent[mailed:])
			}
			// The cancelled account is not purged however long the sweep waits.
			e.backdate(t, p.AccountID)
			if err := e.sweeper().Retention(ctx); err != nil {
				t.Fatal(err)
			}
			if n := e.accountCount(t); n != 1 {
				t.Fatalf("%d accounts after the sweep", n)
			}
			if len(e.issuer.Revoked()) != 0 {
				t.Fatalf("Apple was revoked for a cancelled deletion: %v", e.issuer.Revoked())
			}
		})
	}
}

// A deletion request only flags the account: Apple is told nothing and the
// token stays until the sweep purges it after 30 days.
func TestDeletionWaitsThirtyDaysThenRevokesAppleOnceAndPurges(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada")
	accountID, err := e.s.SignInApple(ctx, id)
	if err != nil {
		t.Fatal(err)
	}
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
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
	if len(e.issuer.Revoked()) != 0 {
		t.Fatal("Apple was revoked when deletion was only requested")
	}
	if _, _, _, _, sealed, _ := e.accountRow(t, accountID); len(sealed) == 0 {
		t.Fatal("the sealed Apple token was dropped before the purge")
	}

	// Inside the grace the sweep leaves it alone.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET deletion_requested_at = now() - interval '29 days' WHERE id = $1`, accountID)
		return err
	})
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if e.accountCount(t) != 1 || len(e.issuer.Revoked()) != 0 {
		t.Fatalf("purged or revoked inside the 30 days: %d accounts, revoked %v", e.accountCount(t), e.issuer.Revoked())
	}

	e.backdate(t, accountID)
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.issuer.Revoked(); len(got) != 1 || got[0] != id.RefreshToken {
		t.Fatalf("apple revoked %v, want [%s]", got, id.RefreshToken)
	}
	if e.accountCount(t) != 0 {
		t.Fatal("the account was not purged after the grace")
	}
	if err := e.sweeper().Retention(ctx); err != nil || len(e.issuer.Revoked()) != 1 {
		t.Fatalf("second sweep: %v, revoked %v", err, e.issuer.Revoked())
	}
}

func TestSweepHoldsAnAccountAppleCannotBeToldAbout(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	id := e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, "Ada")
	accountID, _ := e.s.SignInApple(ctx, id)
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}
	e.backdate(t, accountID)

	e.issuer.FailRevoke(true)
	if err := e.sweeper().Retention(ctx); err == nil || !strings.Contains(err.Error(), "Apple revocation") {
		t.Fatalf("sweep err = %v, want a partial sweep", err)
	}
	if _, _, _, _, sealed, state := e.accountRow(t, accountID); state != "deletion_pending" || len(sealed) == 0 {
		t.Fatalf("an account Apple was not told about was purged: state %q, token kept %v", state, len(sealed) > 0)
	}

	e.issuer.FailRevoke(false)
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retry: %v", err)
	}
	if len(e.issuer.Revoked()) != 1 || e.accountCount(t) != 0 {
		t.Fatalf("revoked = %v, %d accounts", e.issuer.Revoked(), e.accountCount(t))
	}
}

func TestSweepWithAppleNotConfiguredHoldsAppleAccounts(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, _ := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, ""))
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}
	e.backdate(t, accountID)
	e.s.Apple = nil
	if err := e.sweeper().Retention(ctx); err == nil {
		t.Fatal("the sweep reported success while an Apple account waits")
	}
	if _, _, _, _, _, state := e.accountRow(t, accountID); state != "deletion_pending" {
		t.Fatalf("state = %q", state)
	}
}

func TestSweepPurgesAnAppleTokenSealedUnderARetiredSecret(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, _ := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "a-1", Email: "ada@example.com"}, ""))
	p, _ := e.s.ResolveSession(ctx, mustClaims(t, e, accountID))
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatal(err)
	}
	e.backdate(t, accountID)
	e.s.Config.Auth.SessionSecret = "rotated-secret"
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if e.accountCount(t) != 0 || len(e.issuer.Revoked()) != 0 {
		t.Fatalf("%d accounts, revoked %v: an unreadable token must not hold the deletion forever", e.accountCount(t), e.issuer.Revoked())
	}
}

func TestDeletingANonAppleAccountNeverCallsApple(t *testing.T) {
	e := signinSetup(t)
	p := e.signIn(t, "g-1", "g@example.com")
	e.issuer.FailRevoke(true) // would hold the purge if it were called
	if _, err := e.s.DeleteAccount(context.Background(), p); err != nil {
		t.Fatal(err)
	}
	e.backdate(t, p.AccountID)
	if err := e.sweeper().Retention(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(e.issuer.Revoked()) != 0 || e.accountCount(t) != 0 {
		t.Fatalf("revoked = %v, %d accounts", e.issuer.Revoked(), e.accountCount(t))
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
	e.backdate(t, accountID)

	sw := e.sweeper()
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
		_, err := tx.Exec(ctx, `INSERT INTO request (post_caption, customer_account_id, designer_id, designer_account_id, status, delivery, snapshot, currency)
			VALUES ('A gown', $1, $2, $3, $4, '{}', '{}', 'NGN')`, customerID, *designer.DesignerID, designer.AccountID, status)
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
	e.backdate(t, accountID)

	sw := e.sweeper()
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

// Whoever asks, from however many sources and with however many bindings, an
// address takes at most EmailCodePerEmailDay codes a day, each tried only with
// its own binding, and a binding takes at most EmailCodeDailyFailures wrong
// guesses a day over its codes. Asking for more codes is itself capped.
func TestEmailCodeGuessesAreBoundedPerBindingAndByTheRequestCap(t *testing.T) {
	e := signinSetup(t)
	const failures, requests = 4, 6
	e.s.Config.Auth.EmailCodeDailyFailures = failures
	e.s.Config.Auth.EmailCodePerEmailDay = requests
	const addr = "v@example.com"
	for i := 0; i < requests; i++ { // six guessers, each with a source and a binding of their own
		b := bind(fmt.Sprintf("guesser-%d", i))
		if err := e.request(addr, b, fmt.Sprintf("src-%d", i)); err != nil {
			t.Fatalf("request %d: %v", i, err)
		}
		code := e.mail.lastCode(t)
		e.clock.advance(time.Minute)
		for j := 0; j < 5; j++ { // each hammers its own code up to the per-code cap
			e.guess(t, addr, code, b)
		}
	}
	// Each binding stops at the daily figure on its one code: 6 x 4 guesses.
	total := 0
	for _, n := range e.attempts(t, addr) {
		if n != failures {
			t.Fatalf("a code took %d wrong guesses, want %d", n, failures)
		}
		total += n
	}
	if want := failures * requests; total != want {
		t.Fatalf("%d wrong guesses taken over %d bindings, want %d", total, requests, want)
	}
	var apiErr *service.Error
	if err := e.request(addr, bind("guesser-more"), "src-more"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
		t.Fatalf("a request past the daily request limit err = %v", err)
	}
}

// Other clients' wrong guesses never cost a client its tries: however many
// guesses the address has taken with other bindings, the owner's binding is
// counted on its own codes, so a typo still leaves the code to try again.
func TestEmailCodeOtherBindingsGuessesNeverCostTheOwnersTries(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 2
	const addr = "v@example.com"
	for i := 0; i < 4; i++ { // four other clients take the address far past the daily figure
		b := bind(fmt.Sprintf("other-%d", i))
		if err := e.request(addr, b, fmt.Sprintf("other-src-%d", i)); err != nil {
			t.Fatal(err)
		}
		code := e.mail.lastCode(t)
		e.clock.advance(time.Minute)
		for j := 0; j < 5; j++ {
			e.guess(t, addr, code, b)
		}
	}
	e.requestCode(t, addr)
	code := e.mail.lastCode(t)
	e.guess(t, addr, code, owner) // a typo
	if _, err := e.verify(addr, code, owner); err != nil {
		t.Fatalf("the owner's second try was refused after other clients' guesses: %v", err)
	}
}

// A guess equal to a code that is live for the address but was asked with
// another binding is an ordinary wrong guess: it takes the same write on the
// guesser's own codes as any other wrong code, and the other binding's code is
// untouched, so a guesser learns nothing from it.
func TestEmailCodeAGuessEqualToAnotherBindingsCodeIsWrittenLikeAnyWrongGuess(t *testing.T) {
	e := signinSetup(t)
	run := func(addr string, guess func(foreign, own string) string) (own []int, foreignAttempts int) {
		t.Helper()
		if err := e.request(addr, owner, "src-owner-"+addr); err != nil {
			t.Fatal(err)
		}
		foreign := e.mail.lastCode(t)
		e.clock.advance(time.Minute)
		if err := e.request(addr, bind("guesser"), "src-guesser-"+addr); err != nil {
			t.Fatal(err)
		}
		mine := e.mail.lastCode(t)
		if mine == foreign {
			t.Skip("the two codes drew the same digits")
		}
		for i := 0; i < 3; i++ {
			if _, err := e.verify(addr, guess(foreign, mine), bind("guesser")); !errors.Is(err, auth.ErrEmailCodeInvalid) || err != auth.ErrEmailCodeInvalid {
				t.Fatalf("guess %d err = %v, want exactly an invalid code", i, err)
			}
		}
		got := e.attempts(t, addr) // newest first: the guesser's code, then the owner's
		if len(got) != 2 {
			t.Fatalf("attempts = %v", got)
		}
		return got[:1], got[1]
	}
	foreignOwn, foreignTheirs := run("foreign@example.com", func(foreign, _ string) string { return foreign })
	wrongOwn, wrongTheirs := run("ordinary@example.com", func(_, mine string) string { return wrongCode(mine) })
	if foreignOwn[0] != 3 || wrongOwn[0] != 3 {
		t.Fatalf("the guesser's code took %v after foreign guesses and %v after ordinary ones, want 3 and 3", foreignOwn, wrongOwn)
	}
	if foreignTheirs != 0 || wrongTheirs != 0 {
		t.Fatalf("the other binding's code took %d and %d attempts, want 0", foreignTheirs, wrongTheirs)
	}
}

// Through the real handler and service, 50 guesses of a code live for the
// address under another binding trip the source limit at the same call, with
// the same answers, as 50 ordinary wrong guesses: nothing tells them apart.
func TestEmailCodeFiftyForeignGuessesTripTheSourceLimitLikeOrdinaryWrongGuesses(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailVerifySourceHour = 20
	e.s.Config.Auth.EmailCodeDailyFailures = 1000
	h := handler.NewAuthHandler(e.s.Config, e.s, ratelimit.NewMemorySSOStore(), nil)
	post := func(addr, code, binding, remote string) int {
		body := fmt.Sprintf(`{"email":%q,"code":%q,"binding":%q}`, addr, code, binding)
		req := httptest.NewRequest("POST", "/api/v1/auth/email/verify", strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.RemoteAddr = remote
		rec := httptest.NewRecorder()
		h.EmailCodeVerify(rec, req)
		return rec.Code
	}
	const addr = "limit@example.com"
	if err := e.request(addr, owner, "src-owner"); err != nil {
		t.Fatal(err)
	}
	foreign := e.mail.lastCode(t)
	e.clock.advance(time.Minute)
	if err := e.request(addr, bind("guesser"), "src-guesser"); err != nil {
		t.Fatal(err)
	}
	if mine := e.mail.lastCode(t); mine == foreign {
		t.Skip("the two codes drew the same digits")
	}
	statuses := func(code, remote string) (out []int) {
		for i := 0; i < 50; i++ {
			out = append(out, post(addr, code, bind("guesser"), remote))
		}
		return out
	}
	foreignRun := statuses(foreign, "203.0.113.10:5000")
	wrongRun := statuses(wrongCode(foreign), "203.0.113.11:5000")
	for i := range foreignRun {
		want := 401
		if i >= 20 {
			want = 429
		}
		if foreignRun[i] != want || wrongRun[i] != want {
			t.Fatalf("guess %d: foreign = %d, ordinary = %d, want %d for both", i, foreignRun[i], wrongRun[i], want)
		}
	}
}

// The daily failure count is the sum of every code's wrong guesses over one
// binding's codes, so many codes each taking a few guesses reach the limit
// together although none of them is near its own per-code cap.
func TestEmailCodeDailyFailuresAddUpAcrossABindingsCodes(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 4
	const addr = "sum@example.com"
	b := bind("summer")
	for i := 0; i < 4; i++ {
		if err := e.request(addr, b, fmt.Sprintf("src-%d", i)); err != nil {
			t.Fatalf("request %d: %v", i, err)
		}
		e.clock.advance(time.Minute)
		code := e.mail.lastCode(t)
		for j := 0; j < 2; j++ { // two guesses, each counted on every live code of the binding
			e.guess(t, addr, code, b)
		}
	}
	got := e.attempts(t, addr) // newest first
	// Round 1: code 1 takes both guesses (2). Round 2: the first guess lands on
	// codes 2 and 1 (1 and 3), which brings the binding to 4 failures, so the
	// second is not tried. Rounds 3 and 4: only the new code, which has taken
	// none, gets its first guess; codes 1 and 2 stay put.
	want := []int{1, 1, 1, 3}
	if len(got) != len(want) {
		t.Fatalf("attempts = %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("attempts = %v, want %v", got, want)
		}
	}
}

// A call that holds the address's advisory lock keeps every other request and
// verify for that address waiting, so the failure count a verify reads and the
// guess it records cannot be interleaved with another's.
func TestEmailCodeCallsWaitForTheAddressLock(t *testing.T) {
	const addr = "locked@example.com"
	for name, call := range map[string]func(e *signinEnv) error{
		"verify": func(e *signinEnv) error {
			if _, err := e.verify(addr, "123456", owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
				return fmt.Errorf("verify answered %v", err)
			}
			return nil
		},
		"request": func(e *signinEnv) error { return e.request(addr, owner, "src1") },
	} {
		t.Run(name, func(t *testing.T) {
			e := signinSetup(t)
			ctx := context.Background()
			// The holder and the lock watcher are sessions of their own: the test pool has the staging pool's one
			// connection, which the call under test holds while it waits.
			holderConn, err := pgx.ConnectConfig(ctx, e.db.Pool.Config().ConnConfig)
			if err != nil {
				t.Fatal(err)
			}
			defer holderConn.Close(ctx)
			watcher, err := pgx.ConnectConfig(ctx, e.db.Pool.Config().ConnConfig)
			if err != nil {
				t.Fatal(err)
			}
			defer watcher.Close(ctx)
			holder, err := holderConn.Begin(ctx)
			if err != nil {
				t.Fatal(err)
			}
			defer holder.Rollback(ctx) //nolint:errcheck // a no-op once committed
			if err := repository.LockEmailCodes(ctx, holder, addr); err != nil {
				t.Fatal(err)
			}
			done := make(chan error, 1)
			go func() { done <- call(e) }()
			waitingOnTheLock := func() bool {
				var n int
				if err := watcher.QueryRow(ctx, `SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted`).Scan(&n); err != nil {
					t.Error(err)
				}
				return n > 0
			}
			deadline := time.Now().Add(15 * time.Second)
			for !waitingOnTheLock() {
				select {
				case err := <-done:
					t.Fatalf("%s finished (%v) while another call held the address lock: it does not take the lock", name, err)
				default:
				}
				if time.Now().After(deadline) {
					t.Fatalf("%s neither finished nor waited on the address lock", name)
				}
				time.Sleep(20 * time.Millisecond)
			}
			if err := holder.Commit(ctx); err != nil {
				t.Fatal(err)
			}
			select {
			case err := <-done:
				if err != nil {
					t.Fatalf("%s after the lock was released: %v", name, err)
				}
			case <-time.After(15 * time.Second):
				t.Fatalf("%s still waiting after the lock was released", name)
			}
		})
	}
}

// Wrong guesses made at the same moment are counted one at a time: with one
// guess left before the daily limit, only one of many parallel guesses gets to
// be tried on a code that has already taken a wrong guess.
func TestEmailCodeParallelWrongGuessesStayWithinTheDailyLimit(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodeDailyFailures = 1
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	var wg sync.WaitGroup
	for i := 0; i < 16; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := e.verify("a@example.com", wrongCode(code), owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
				t.Errorf("wrong guess err = %v", err)
			}
		}()
	}
	wg.Wait()
	if got := e.attempts(t, "a@example.com"); len(got) != 1 || got[0] != 1 {
		t.Fatalf("attempts after 16 parallel wrong guesses = %v, want one counted against the limit of 1", got)
	}
}

// lockoutRun is a greedy attacker with the given number of sources, each asking
// for the address's codes as often as the limits let it every hour for 72
// hours, with a real person trying once an hour from a source of their own
// after the attacker, from hour 24 on. It returns how many of the person's
// tries were let through.
func lockoutRun(t *testing.T, sources, requesterDay int) (through, tries int) {
	t.Helper()
	e := signinSetup(t)
	e.s.Config.Auth.EmailCodePerRequesterDay = requesterDay
	const addr = "victim@example.com"
	start := e.clock.now()
	for h := 0; h < 72; h++ {
		e.clock.advance(start.Add(time.Duration(h) * time.Hour).Sub(e.clock.now()))
		for s := 0; s < sources; s++ {
			for i := 0; i < 3; i++ { // the hourly requester limit
				_ = e.request(addr, bind(fmt.Sprintf("attacker-%d-%d-%d", s, h, i)), fmt.Sprintf("attacker-src-%d", s))
				e.clock.advance(31 * time.Second)
			}
		}
		if h < 24 { // the person arrives once the attack is under way
			continue
		}
		tries++
		if err := e.request(addr, bind(fmt.Sprintf("person-%d", h)), fmt.Sprintf("person-src-%d", h)); err == nil {
			through++
		}
	}
	return through, tries
}

// One source cannot keep an address's request cap full: with the per-requester
// daily cap it takes ceil(EmailCodePerEmailDay / EmailCodePerRequesterDay) = 8
// independent sources asking all the time before the person is shut out for the
// whole day (the hourly lockout is cheaper, see the tests that follow). The
// control run, with the per-requester cap as high as the address's, shows the
// simulation can lock out a person from one source.
func TestLockingAnAddressOutTakesManySources(t *testing.T) {
	if testing.Short() {
		t.Skip("integration test")
	}
	for _, tt := range []struct {
		name         string
		sources      int
		requesterDay int
		locked       bool
		some         bool
	}{
		{"control: no per-requester daily cap, one source", 1, 30, true, false},
		{"one source", 1, 4, false, true},
		{"seven sources leave the person gaps", 7, 4, false, false},
		{"eight sources lock the address out", 8, 4, true, false},
	} {
		through, tries := lockoutRun(t, tt.sources, tt.requesterDay)
		t.Logf("%s: the person got through %d of %d tries", tt.name, through, tries)
		if tt.locked && through != 0 {
			t.Errorf("%s: the person got through %d times, want the address locked out", tt.name, through)
		}
		if !tt.locked && through == 0 {
			t.Errorf("%s: the person was locked out", tt.name)
		}
		if tt.some && through != tries {
			t.Errorf("%s: one source held the person back %d of %d tries", tt.name, tries-through, tries)
		}
	}
}

// holdAddress asks for codes for one address from numbered sources (source
// number -> requests), each request past the resend gap of the last.
type holdAddress struct {
	e    *signinEnv
	addr string
	n    int
}

func (h *holdAddress) fill(t *testing.T, counts map[int]int) {
	t.Helper()
	for src := 0; src < 7; src++ {
		for i := 0; i < counts[src]; i++ {
			h.n++
			if err := h.e.request(h.addr, bind(fmt.Sprintf("atk-%d", h.n)), fmt.Sprintf("atk-src-%d", src)); err != nil {
				t.Fatalf("attacker request %d from source %d: %v", h.n, src, err)
			}
			h.e.clock.advance(31 * time.Second)
		}
	}
}

// refused is whether the person's own request for a code is answered 429.
func (h *holdAddress) refused(t *testing.T, name string) bool {
	t.Helper()
	err := h.e.request(h.addr, bind(name), "person-src-"+name)
	var apiErr *service.Error
	if err != nil && !errors.As(err, &apiErr) {
		t.Fatalf("the person's request: %v", err)
	}
	return apiErr != nil && apiErr.Status == 429
}

// The hourly lockout is cheaper than the daily one: an address takes 10 codes
// an hour and a source 3, so 4 sources (3 + 3 + 3 + 1) fill an hour and the
// person's request is answered 429 until it passes, while 3 sources cannot.
func TestFourSourcesHoldAnAddressForAnHourThreeCannot(t *testing.T) {
	if testing.Short() {
		t.Skip("integration test")
	}
	three := &holdAddress{e: signinSetup(t), addr: "three@example.com"}
	three.fill(t, map[int]int{0: 3, 1: 3, 2: 3})
	if three.refused(t, "p3") {
		t.Fatal("3 sources held the person back")
	}
	four := &holdAddress{e: signinSetup(t), addr: "four@example.com"}
	four.fill(t, map[int]int{0: 3, 1: 3, 2: 3, 3: 1})
	if !four.refused(t, "p4") {
		t.Fatal("4 sources did not hold the person back for the hour")
	}
	four.e.clock.advance(61 * time.Minute)
	if four.refused(t, "p4-later") {
		t.Fatal("the person was still held back an hour later")
	}
}

// Each source has 4 requests a day, so 7 sources (28 codes) hold two such
// hours a day at times of their choosing, and not a third.
func TestSevenSourcesHoldAnAddressForTwoHoursADay(t *testing.T) {
	if testing.Short() {
		t.Skip("integration test")
	}
	h := &holdAddress{e: signinSetup(t), addr: "seven@example.com"}
	h.fill(t, map[int]int{0: 3, 1: 3, 2: 3, 3: 1})
	if !h.refused(t, "hour-one") {
		t.Fatal("first hour: the person was not held back")
	}
	h.e.clock.advance(70 * time.Minute)
	h.fill(t, map[int]int{4: 3, 5: 3, 6: 3, 3: 1}) // the other three sources, and source 3's last request
	if !h.refused(t, "hour-two") {
		t.Fatal("second hour: the person was not held back")
	}
	h.e.clock.advance(70 * time.Minute)
	if h.refused(t, "hour-three") { // 8 of the 28 codes are left, under the hourly 10
		t.Fatal("third hour: the person was still held back")
	}
}

func TestEmailCodeRequesterDailyLimit(t *testing.T) {
	e := signinSetup(t)
	const addr = "a@example.com"
	for i := 0; i < 4; i++ { // one source, spread over three hours, under the hourly limit
		if err := e.request(addr, bind(fmt.Sprintf("b%d", i)), "src1"); err != nil {
			t.Fatalf("request %d: %v", i, err)
		}
		e.clock.advance(31 * time.Minute)
	}
	var apiErr *service.Error
	if err := e.request(addr, bind("b9"), "src1"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
		t.Fatalf("5th request from one source in a day err = %v", err)
	}
	if e.mail.count() != 4 {
		t.Fatalf("%d emails for 4 allowed requests: a refused request sent mail", e.mail.count())
	}
	if err := e.request(addr, owner, "src2"); err != nil {
		t.Fatalf("another source was held back by the first: %v", err)
	}
	if err := e.request("other@example.com", owner, "src1"); err != nil {
		t.Fatalf("the same source was held back for another address: %v", err)
	}
	e.clock.advance(23 * time.Hour) // the first request is now over a day old
	if err := e.request(addr, bind("b10"), "src1"); err != nil {
		t.Fatalf("a day later the source is still held back: %v", err)
	}
}

func TestRevokeSessionIgnoresATokenOfAnEarlierEpoch(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	accountID, err := e.s.SignInApple(ctx, e.appleIdentity(t, appletest.User{Sub: "rev-1", Email: "rev@example.com"}, "Rev"))
	if err != nil {
		t.Fatal(err)
	}
	first, _ := e.s.IssueSession(ctx, accountID)
	oldClaims, _ := auth.ParseToken("test-jwt-secret", first)
	if ended, err := e.s.RevokeSession(ctx, accountID, oldClaims.SessionEpoch); err != nil || !ended {
		t.Fatalf("logout with the current token = %v, %v", ended, err)
	}

	second, _ := e.s.IssueSession(ctx, accountID)
	newClaims, _ := auth.ParseToken("test-jwt-secret", second)
	if ended, err := e.s.RevokeSession(ctx, accountID, oldClaims.SessionEpoch); err != nil || ended {
		t.Fatalf("logout with the revoked token = %v, %v, want nothing ended", ended, err)
	}
	if _, err := e.s.ResolveSession(ctx, newClaims); err != nil {
		t.Fatalf("the newer session was ended: %v", err)
	}
	if _, err := e.s.ResolveSession(ctx, oldClaims); !errors.Is(err, auth.ErrSessionInvalid) {
		t.Fatalf("the revoked session resolves: %v", err)
	}
}
