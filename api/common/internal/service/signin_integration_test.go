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
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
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
		EmailCodeTTL: 10 * time.Minute, EmailCodePerEmailHour: 10, EmailCodePerRequesterHour: 3,
		EmailCodePerSourceHour: 20, EmailCodeGlobalHour: 1000, EmailCodeResendGap: 30 * time.Second,
		EmailCodeMaxAttempts: 10, EmailCodeFailedPerSourceHour: 5, EmailCodeFailedGlobalHour: 1000,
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
			token, err := e.s.VerifyEmailCode(ctx, "victim@example.com", e.mail.lastCode(t), "src1")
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

	token, err := e.s.VerifyEmailCode(ctx, "grace@example.com", code, "src1")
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
	if _, err := e.s.VerifyEmailCode(ctx, "grace@example.com", code, "src1"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("replayed code err = %v", err)
	}

	// The next sign-in by the same address finds the same account.
	e.clock.advance(time.Minute)
	e.requestCode(t, "grace@example.com")
	again, err := e.s.VerifyEmailCode(ctx, "grace@example.com", e.mail.lastCode(t), "src1")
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
	token, err := e.s.VerifyEmailCode(ctx, "ada@example.com", e.mail.lastCode(t), "src1")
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

// guess tries a wrong code and checks it is answered as one, not as a lockout.
func (e *signinEnv) guess(t *testing.T, email, good, source string) {
	t.Helper()
	if _, err := e.s.VerifyEmailCode(context.Background(), email, wrongCode(good), source); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("wrong guess from %s err = %v", source, err)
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
// guesses, from however many sources, and the right code is then refused as
// wrong. Nothing is locked per address, so a fresh code works at once.
func TestEmailCodeIsSpentAfterItsAttemptCap(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 10; i++ { // two sources, five each: under the per-source limit
		e.guess(t, "a@example.com", good, fmt.Sprintf("guesser-%d", i%2))
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", good, "owner"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("a code past its attempt cap still works, or is answered as a lockout: %v", err)
	}
	if e.accountCount(t) != 0 {
		t.Fatal("a spent code signed in")
	}
	// The failures are historical now: a fresh code is not blocked by them.
	e.clock.advance(time.Minute)
	if err := e.s.RequestEmailCode(ctx, "a@example.com", "owner"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", e.mail.lastCode(t), "owner"); err != nil {
		t.Fatalf("a fresh code after many wrong guesses: %v", err)
	}
}

// A wrong guess is tried on every live code and counts against each, so asking
// for more codes does not multiply the guesses: after the attempt cap, all five
// live codes are spent together.
func TestEmailCodeAGuessCountsAgainstEveryLiveCode(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	var codes []string
	for i := 0; i < 5; i++ {
		if err := e.s.RequestEmailCode(ctx, "a@example.com", fmt.Sprintf("req-%d", i)); err != nil {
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
	for i := 0; i < 9; i++ {
		if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", wrong, fmt.Sprintf("guesser-%d", i%2)); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("guess %d err = %v", i, err)
		}
	}
	if got := e.attempts(t, "a@example.com"); len(got) != 5 || got[0] != 9 || got[4] != 9 {
		t.Fatalf("attempts per live code = %v, want nine on each of five", got)
	}
	// One more takes every live code to the cap together.
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", wrong, "guesser-2"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatal(err)
	}
	for i, c := range codes {
		if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", c, "owner"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("code %d still works after the cap: %v", i, err)
		}
	}
}

func TestEmailCodeJustUnderTheCapStillSignsIn(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 9; i++ {
		e.guess(t, "a@example.com", good, fmt.Sprintf("guesser-%d", i%2))
	}
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", good, "owner"); err != nil {
		t.Fatalf("nine wrong guesses spent the code: %v", err)
	}
}

// A source past its hourly limit is refused outright (the right code too, since
// a refusal that looks at the code would let a lucky guess through), while the
// person who holds the code, from another source, signs in.
func TestEmailCodeASourceAtItsLimitIsRefusedAndAnotherSignsIn(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "victim@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 5; i++ {
		e.guess(t, "victim@example.com", good, "attacker")
	}
	var apiErr *service.Error
	for _, code := range []string{wrongCode(good), good} {
		_, err := e.s.VerifyEmailCode(ctx, "victim@example.com", code, "attacker")
		if !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter <= 0 || apiErr.RetryAfter > time.Hour {
			t.Fatalf("source at its limit err = %v", err)
		}
	}
	if got := e.attempts(t, "victim@example.com"); len(got) != 1 || got[0] != 5 {
		t.Fatalf("attempts = %v: a refused guess was counted, or one source reached the cap", got)
	}
	if _, err := e.s.VerifyEmailCode(ctx, "victim@example.com", good, "owner"); err != nil {
		t.Fatalf("the owner was locked out by one attacker: %v", err)
	}
	// An hour on, the attacker may try again.
	e.clock.advance(time.Hour + time.Second)
	if _, err := e.s.VerifyEmailCode(ctx, "other@example.com", "123456", "attacker"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the source stayed locked after an hour: %v", err)
	}
}

func TestEmailCodeWrongGuessesLockTheSourceAcrossAddresses(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		if _, err := e.s.VerifyEmailCode(ctx, fmt.Sprintf("u%d@example.com", i), "123456", "spray"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("guess %d err = %v", i, err)
		}
	}
	var apiErr *service.Error
	if _, err := e.s.VerifyEmailCode(ctx, "fresh@example.com", "123456", "spray"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
		t.Fatalf("6th guess from one source err = %v", err)
	}
	if _, err := e.s.VerifyEmailCode(ctx, "fresh@example.com", "123456", "elsewhere"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("another source was locked too: %v", err)
	}
}

// Past the overall limit everyone is refused until the guesses age out: the
// breaker against a spread-out guessing run.
func TestEmailCodeOverallFailureLimitRefusesEveryone(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.s.Config.Auth.EmailCodeFailedGlobalHour = 8
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 8; i++ {
		_, _ = e.s.VerifyEmailCode(ctx, "x@example.com", "123456", fmt.Sprintf("spread-%d", i%2))
	}
	var apiErr *service.Error
	_, err := e.s.VerifyEmailCode(ctx, "a@example.com", good, "owner")
	if !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter <= 0 || apiErr.RetryAfter > time.Hour {
		t.Fatalf("overall limit err = %v", err)
	}
	e.clock.advance(time.Hour + time.Second)
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", good, "owner"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("after an hour the code is expired but the breaker must be open, got: %v", err)
	}
	e.requestCode(t, "a@example.com")
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", e.mail.lastCode(t), "owner"); err != nil {
		t.Fatalf("after an hour: %v", err)
	}
}

// Callers that cannot be told apart share one bucket, and its limit applies.
func TestEmailCodeUnattributedCallersShareOneSourceLimit(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		_, _ = e.s.VerifyEmailCode(ctx, fmt.Sprintf("u%d@example.com", i), "123456", ratelimit.UnattributedSource)
	}
	var apiErr *service.Error
	if _, err := e.s.VerifyEmailCode(ctx, "fresh@example.com", "123456", ratelimit.UnattributedSource); !errors.As(err, &apiErr) || apiErr.Status != 429 {
		t.Fatalf("unattributed callers escaped the source limit: %v", err)
	}
}

func TestEmailCodeAFewWrongGuessesDoNotSpendIt(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	e.requestCode(t, "a@example.com")
	good := e.mail.lastCode(t)
	for i := 0; i < 4; i++ {
		_, _ = e.s.VerifyEmailCode(ctx, "a@example.com", wrongCode(good), "src1")
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", good, "src1"); err != nil {
		t.Fatalf("4 wrong guesses spent the code: %v", err)
	}
}

func TestEmailCodeExpires(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(10*time.Minute + time.Second)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code, "src1"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("expired code err = %v", err)
	}
}

func TestEmailCodeStillWorksJustBeforeExpiry(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	code := e.mail.lastCode(t)
	e.clock.advance(9*time.Minute + 59*time.Second)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code, "src1"); err != nil {
		t.Fatalf("code inside its 10 minutes: %v", err)
	}
}

// A request for an address, by the owner or by someone else, does not kill a
// code already sent: the newest five stay valid, and using one spends them all.
func TestEmailCodeANewRequestKeepsEarlierCodesValid(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	if err := e.s.RequestEmailCode(ctx, "a@example.com", "owner"); err != nil {
		t.Fatal(err)
	}
	first := e.mail.lastCode(t)
	var later []string
	for i := 0; i < 3; i++ {
		e.clock.advance(31 * time.Second)
		if err := e.s.RequestEmailCode(ctx, "a@example.com", "attacker"); err != nil {
			t.Fatal(err)
		}
		later = append(later, e.mail.lastCode(t))
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", first, "owner"); err != nil {
		t.Fatalf("someone else's requests killed the owner's code: %v", err)
	}
	for _, c := range later {
		if c == first {
			continue
		}
		if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", c, "owner"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Fatalf("a code outlived the sign-in that spent them all: %v", err)
		}
	}
}

func TestEmailCodeOnlyTheNewestFiveStayValid(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	var codes []string
	for i := 0; i < 6; i++ {
		if err := e.s.RequestEmailCode(ctx, "a@example.com", fmt.Sprintf("src-%d", i)); err != nil {
			t.Fatal(err)
		}
		codes = append(codes, e.mail.lastCode(t))
		e.clock.advance(time.Second)
	}
	var live int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM email_login_code WHERE email = 'a@example.com' AND consumed_at IS NULL`).Scan(&live)
	})
	if live != 5 {
		t.Fatalf("%d live codes, want 5", live)
	}
	for _, c := range codes[1:] {
		if c == codes[0] {
			t.Skip("two requests drew the same code")
		}
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", codes[0], "src-0"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the sixth-newest code still works: %v", err)
	}
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", codes[1], "src-1"); err != nil {
		t.Fatalf("the fifth-newest code: %v", err)
	}
}

func TestEmailCodeCodeForAnotherAddressDoesNotWork(t *testing.T) {
	e := signinSetup(t)
	e.requestCode(t, "a@example.com")
	e.requestCode(t, "b@example.com")
	codeB := e.mail.lastCode(t)
	if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", codeB, "src1"); err != nil && !errors.Is(err, auth.ErrEmailCodeInvalid) {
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
	t.Run("per requester per hour", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 3; i++ {
			e.requestCode(t, "a@example.com")
			e.clock.advance(31 * time.Second)
		}
		err := e.s.RequestEmailCode(ctx, "a@example.com", "src1")
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("4th request by one requester err = %v", err)
		}
		// Someone else asking for the same address is not stopped by it, and the
		// requester can still ask for other addresses.
		if err := e.s.RequestEmailCode(ctx, "a@example.com", "src2"); err != nil {
			t.Fatalf("the owner was limited by another requester: %v", err)
		}
		if err := e.s.RequestEmailCode(ctx, "other@example.com", "src1"); err != nil {
			t.Fatalf("another address was limited too: %v", err)
		}
		e.clock.advance(time.Hour)
		e.requestCode(t, "a@example.com")
	})
	t.Run("per address per hour", func(t *testing.T) {
		e := signinSetup(t)
		for i := 0; i < 10; i++ {
			if err := e.s.RequestEmailCode(ctx, "a@example.com", fmt.Sprintf("s%d", i)); err != nil {
				t.Fatal(err)
			}
		}
		var apiErr *service.Error
		if err := e.s.RequestEmailCode(ctx, "a@example.com", "s99"); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("11th request for one address err = %v", err)
		}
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
	t.Run("unattributed callers share one source limit", func(t *testing.T) {
		e := signinSetup(t)
		e.s.Config.Auth.EmailCodePerSourceHour = 3
		for i := 0; i < 3; i++ {
			if err := e.s.RequestEmailCode(ctx, fmt.Sprintf("u%d@example.com", i), ratelimit.UnattributedSource); err != nil {
				t.Fatalf("request %d: %v", i, err)
			}
		}
		var apiErr *service.Error
		if err := e.s.RequestEmailCode(ctx, "u9@example.com", ratelimit.UnattributedSource); !errors.As(err, &apiErr) || apiErr.Status != 429 {
			t.Fatalf("unattributed callers escaped the source limit: %v", err)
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
		if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", bad, "src1"); !errors.Is(err, auth.ErrEmailCodeInvalid) {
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
			if _, err := e.s.VerifyEmailCode(context.Background(), "a@example.com", code, "src1"); err == nil {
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
	if _, err := e.s.VerifyEmailCode(ctx, "a@example.com", code, "src1"); !errors.Is(err, auth.ErrAccountDisabled) {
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
		if err := e.s.RequestEmailCode(ctx, addr, "src-"+addr); err != nil {
			t.Fatalf("%s: first request err = %v", addr, err)
		}
		if e.mail.count() != before+1 {
			t.Fatalf("%s: no code was mailed", addr)
		}
		var apiErr *service.Error
		if err := e.s.RequestEmailCode(ctx, addr, "src-"+addr); !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter != 30*time.Second {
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
			if err := e.s.RequestEmailCode(ctx, "gone@example.com", "src-owner"); err != nil {
				return "", err
			}
			token, err := e.s.VerifyEmailCode(ctx, "gone@example.com", e.mail.lastCode(t), "src-owner")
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
