package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The store review sign-in (flows/auth.md "Store review sign-in").
const (
	reviewEmail = "appreview@cuesoft.io"
	reviewCode  = "271828"
)

// reviewSetup is the sign-in env with the review sign-in on.
func reviewSetup(t *testing.T) *signinEnv {
	t.Helper()
	e := signinSetup(t)
	e.s.Config.Auth.ReviewSignInEmail, e.s.Config.Auth.ReviewSignInCode = reviewEmail, reviewCode
	return e
}

// seedReviewAccount makes the review account as the seed does: a new account
// at the address, marked review_account.
func (e *signinEnv) seedReviewAccount(t *testing.T) string {
	t.Helper()
	var id string
	e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		if id, err = repository.CreateAccount(ctx, tx, repository.NewAccount{Email: reviewEmail, Username: "apparule.review", DisplayName: "Apparule Review"}); err != nil {
			return err
		}
		return repository.MarkReviewAccount(ctx, tx, id)
	})
	return id
}

// signedInAs reads the account a session token is for.
func signedInAs(t *testing.T, token string) string {
	t.Helper()
	c, err := auth.ParseToken("test-jwt-secret", token)
	if err != nil {
		t.Fatal(err)
	}
	return c.Subject
}

// codeRows reads the stored hashes of an address's codes.
func (e *signinEnv) codeRows(t *testing.T, email string) (hashes []string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT code_hash FROM email_login_code WHERE email = $1 ORDER BY created_at`, email)
		if err != nil {
			return err
		}
		hashes, err = pgx.CollectRows(rows, pgx.RowTo[string])
		return err
	})
	return hashes
}

// auditLog captures the JSON log lines written while it is installed.
type auditLog struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (l *auditLog) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.buf.Write(p)
}

func captureLog(t *testing.T) *auditLog {
	t.Helper()
	l := &auditLog{}
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(l, &slog.HandlerOptions{Level: slog.LevelDebug})))
	t.Cleanup(func() { slog.SetDefault(prev) })
	return l
}

// events are the review audit lines, by event name.
func (l *auditLog) events(t *testing.T) map[string][]map[string]any {
	t.Helper()
	l.mu.Lock()
	defer l.mu.Unlock()
	out := map[string][]map[string]any{}
	for _, line := range strings.Split(strings.TrimSpace(l.buf.String()), "\n") {
		var rec map[string]any
		if line == "" || json.Unmarshal([]byte(line), &rec) != nil {
			continue
		}
		if ev, _ := rec["event"].(string); strings.HasPrefix(ev, "auth.review_signin.") {
			out[ev] = append(out[ev], rec)
		}
	}
	return out
}

func (l *auditLog) text() string { l.mu.Lock(); defer l.mu.Unlock(); return l.buf.String() }

// Without its two settings the review address is an ordinary address: its
// request mails a real code and no fixed code opens it.
func TestReviewSignInIsOffWithoutItsSettings(t *testing.T) {
	for name, set := range map[string][2]string{"neither": {"", ""}, "address only": {reviewEmail, ""}, "code only": {"", reviewCode}} {
		t.Run(name, func(t *testing.T) {
			e := signinSetup(t)
			e.s.Config.Auth.ReviewSignInEmail, e.s.Config.Auth.ReviewSignInCode = set[0], set[1]
			e.seedReviewAccount(t)
			e.requestCode(t, reviewEmail)
			if e.mail.count() != 1 {
				t.Fatalf("%d emails, want the ordinary one", e.mail.count())
			}
			if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
				t.Fatalf("the fixed code signed in with the feature off: %v", err)
			}
		})
	}
}

// A review code request sends nothing and stores a code nobody holds, never the
// fixed code in any form; the fixed code then signs the review account in, once.
func TestReviewSignInSendsNothingAndTheFixedCodeSignsInOnce(t *testing.T) {
	e := reviewSetup(t)
	ctx := context.Background()
	account := e.seedReviewAccount(t)
	e.requestCode(t, "  AppReview@Cuesoft.IO ")
	if e.mail.count() != 0 {
		t.Fatalf("%d emails sent to the review address", e.mail.count())
	}
	hashes := e.codeRows(t, reviewEmail)
	if len(hashes) != 1 {
		t.Fatalf("%d code rows, want the one any request writes", len(hashes))
	}
	if hashes[0] == auth.HashEmailCode("test-session-secret", reviewEmail, reviewCode) || strings.Contains(hashes[0], reviewCode) {
		t.Fatal("the fixed review code is stored")
	}
	token, err := e.verify(reviewEmail, reviewCode, owner)
	if err != nil {
		t.Fatalf("the fixed code: %v", err)
	}
	if signedInAs(t, token) != account {
		t.Fatal("the fixed code signed in another account")
	}
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, account))
	if err != nil || !p.ReviewAccount || p.IsStaff || p.DesignerID != nil {
		t.Fatalf("review principal = %+v, %v; want a plain review shopper", p, err)
	}
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code redeemed one request twice: %v", err)
	}
}

// The fixed code redeems only a code request made with the same binding.
func TestReviewSignInNeedsARequestWithItsBinding(t *testing.T) {
	e := reviewSetup(t)
	e.seedReviewAccount(t)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code signed in without a request: %v", err)
	}
	e.requestCode(t, reviewEmail)
	if _, err := e.verify(reviewEmail, reviewCode, bind("stranger")); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code signed in with another binding: %v", err)
	}
	if _, err := e.verify(reviewEmail, reviewCode, owner); err != nil {
		t.Fatalf("the binding that asked: %v", err)
	}
}

// The review request takes the attempt cap, the daily failure limit and the
// expiry of any code: after five wrong guesses the fixed code is refused until
// a new request, a request ten minutes old is spent, and past the day's
// failures a typo costs the request.
func TestReviewSignInTakesTheSameAttemptLimitsAndExpiry(t *testing.T) {
	e := reviewSetup(t)
	e.seedReviewAccount(t)
	ask := func(source string) {
		t.Helper()
		e.clock.advance(time.Minute)
		if err := e.request(reviewEmail, owner, source); err != nil {
			t.Fatalf("request from %s: %v", source, err)
		}
	}
	ask("src1")
	for i := 0; i < 5; i++ {
		e.guess(t, reviewEmail, reviewCode, owner)
	}
	if got := e.attempts(t, reviewEmail); len(got) != 1 || got[0] != 5 {
		t.Fatalf("attempts = %v, want the one request at the cap of 5", got)
	}
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code past the attempt cap: %v", err)
	}
	ask("src2")
	if _, err := e.verify(reviewEmail, reviewCode, owner); err != nil {
		t.Fatalf("a fresh request after the cap: %v", err)
	}

	ask("src3")
	e.clock.advance(10*time.Minute + time.Second)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code on an expired request: %v", err)
	}

	// The binding has taken 5 wrong guesses today; with a daily limit of 6, one
	// more on a fresh request reaches it, and that request is then not tried.
	e.s.Config.Auth.EmailCodeDailyFailures = 6
	ask("src4")
	e.guess(t, reviewEmail, reviewCode, owner)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code past the daily failure limit on a request that took a guess: %v", err)
	}
	ask("src5")
	if _, err := e.verify(reviewEmail, reviewCode, owner); err != nil {
		t.Fatalf("past the daily limit a request with no wrong guess still gets its first try: %v", err)
	}
}

// The fixed code opens the review address only: for any other address, with a
// live code of its own, it is an ordinary wrong guess, even for an account the
// seed marked.
func TestReviewSignInFixedCodeWorksForNoOtherAddress(t *testing.T) {
	e := reviewSetup(t)
	ctx := context.Background()
	other := e.signIn(t, "g-ada", "ada@example.com")
	e.requestCode(t, "ada@example.com")
	if _, err := e.verify("ada@example.com", reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code opened another address: %v", err)
	}
	// Even an account marked for review elsewhere is not opened at another address.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET google_sub = NULL WHERE id = $1`, other.AccountID)
		if err != nil {
			return err
		}
		return repository.MarkReviewAccount(ctx, tx, other.AccountID)
	})
	e.clock.advance(time.Minute)
	e.requestCode(t, "ada@example.com")
	if _, err := e.verify("ada@example.com", reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code opened a marked account at another address: %v", err)
	}
	if token, err := e.verify("ada@example.com", e.mail.lastCode(t), owner); err != nil || signedInAs(t, token) != other.AccountID {
		t.Fatalf("ada's own code: %v", err)
	}
	_ = ctx
}

// The review sign-in never creates an account: with nothing at the address the
// fixed code is a wrong guess and the account count stays.
func TestReviewSignInNeverCreatesAnAccount(t *testing.T) {
	e := reviewSetup(t)
	log := captureLog(t)
	e.requestCode(t, reviewEmail)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code with no review account: %v", err)
	}
	if n := e.accountCount(t); n != 0 {
		t.Fatalf("%d accounts made", n)
	}
	if got := e.attempts(t, reviewEmail); len(got) != 1 || got[0] != 1 {
		t.Fatalf("attempts = %v, want the refusal counted as a guess", got)
	}
	if ev := log.events(t)[service.EventReviewRefused]; len(ev) != 1 || ev[0]["reason"] != repository.ReviewRefusedNoAccount {
		t.Fatalf("refusal lines = %v", ev)
	}
}

// The account at the review address must be the one the seed marked: one made
// by an ordinary sign-in is not converted into it, and the fixed code is a wrong
// guess for it.
func TestReviewSignInRefusesAnAccountTheSeedDidNotMark(t *testing.T) {
	e := reviewSetup(t)
	log := captureLog(t)
	e.s.Config.Auth.ReviewSignInEmail = ""
	e.requestCode(t, reviewEmail)
	plain, err := e.verify(reviewEmail, e.mail.lastCode(t), owner) // an ordinary account at the address
	if err != nil {
		t.Fatal(err)
	}
	e.s.Config.Auth.ReviewSignInEmail = reviewEmail
	e.clock.advance(time.Minute)
	e.requestCode(t, reviewEmail)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
		t.Fatalf("the fixed code opened an unmarked account: %v", err)
	}
	ev := log.events(t)[service.EventReviewRefused]
	if len(ev) != 1 || ev[0]["reason"] != repository.ReviewRefusedNotMarked || ev[0]["account"] != signedInAs(t, plain) {
		t.Fatalf("refusal lines = %v", ev)
	}
}

func checkViolation(err error, constraint string) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "23514" && pg.ConstraintName == constraint
}

// The database keeps the review account plain and alone: it can never be made
// staff, a staff account can never be marked, it can never be linked to Google
// or Apple, and there is at most one.
func TestReviewAccountCanNeverBeStaffLinkedOrTwo(t *testing.T) {
	e := reviewSetup(t)
	ctx := context.Background()
	account := e.seedReviewAccount(t)
	try := func(sql string, args ...any) error {
		return e.db.AsSystem(ctx, func(tx pgx.Tx) error { _, err := tx.Exec(ctx, sql, args...); return err })
	}
	if err := try(`UPDATE account SET is_staff = true WHERE id = $1`, account); !checkViolation(err, "account_review_is_plain") {
		t.Fatalf("made the review account staff: %v", err)
	}
	if err := try(`UPDATE account SET google_sub = 'g-x' WHERE id = $1`, account); !checkViolation(err, "account_review_is_plain") {
		t.Fatalf("linked the review account to Google: %v", err)
	}
	if err := try(`UPDATE account SET apple_sub = 'a-x' WHERE id = $1`, account); !checkViolation(err, "account_review_is_plain") {
		t.Fatalf("linked the review account to Apple: %v", err)
	}
	staff := e.signIn(t, "g-staff", "staff@example.com")
	if err := try(`UPDATE account SET google_sub = NULL, is_staff = true WHERE id = $1`, staff.AccountID); err != nil {
		t.Fatal(err)
	}
	if err := try(`UPDATE account SET review_account = true WHERE id = $1`, staff.AccountID); err == nil {
		t.Fatal("a staff account was marked as the review account")
	}
	second := e.signIn(t, "g-two", "two@example.com")
	if err := try(`UPDATE account SET google_sub = NULL WHERE id = $1`, second.AccountID); err != nil {
		t.Fatal(err)
	}
	err := e.db.AsSystem(ctx, func(tx pgx.Tx) error { return repository.MarkReviewAccount(ctx, tx, second.AccountID) })
	if !errors.Is(err, repository.ErrConflict) {
		t.Fatalf("a second review account: %v", err)
	}
	// Google sign-in at the review address cannot link the account either.
	if _, err := e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-review", Email: reviewEmail}); err == nil {
		t.Fatal("Google sign-in linked the review account")
	}
	_, _, google, apple, _, _ := e.accountRow(t, account)
	if google != nil || apple != nil {
		t.Fatalf("review account linked: google=%v apple=%v", google, apple)
	}
}

// The review account cannot be converted into a designer.
func TestReviewAccountCannotBecomeADesigner(t *testing.T) {
	e := reviewSetup(t)
	ctx := context.Background()
	account := e.seedReviewAccount(t)
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, account))
	if err != nil {
		t.Fatal(err)
	}
	_, err = e.s.EnableDesigner(ctx, p, "Apparule Review", "")
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != 403 || apiErr.Details["reason"] != "review_account" {
		t.Fatalf("enable designer = %v", err)
	}
	var designers int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM designer_profile WHERE account_id = $1`, account).Scan(&designers)
	})
	if designers != 0 {
		t.Fatal("the review account has a designer profile")
	}
}

// Every use writes one audit line with its own event name, and no line carries
// the fixed code or the address.
func TestReviewSignInWritesADistinctAuditLineForEveryUse(t *testing.T) {
	e := reviewSetup(t)
	log := captureLog(t)
	account := e.seedReviewAccount(t)
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrEmailCodeInvalid) { // no request yet
		t.Fatal(err)
	}
	e.requestCode(t, reviewEmail)
	e.guess(t, reviewEmail, reviewCode, owner)
	if _, err := e.verify(reviewEmail, reviewCode, owner); err != nil {
		t.Fatal(err)
	}
	ev := log.events(t)
	for name, want := range map[string]int{service.EventReviewRequested: 1, service.EventReviewFailed: 2, service.EventReviewSignedIn: 1, service.EventReviewRefused: 0} {
		if len(ev[name]) != want {
			t.Errorf("%s: %d lines, want %d", name, len(ev[name]), want)
		}
	}
	if f := ev[service.EventReviewFailed]; len(f) == 2 && (f[0]["reason"] != "no_live_request" || f[1]["reason"] != "wrong_code") {
		t.Errorf("failed lines = %v", f)
	}
	if s := ev[service.EventReviewSignedIn]; len(s) == 1 && s[0]["account"] != account {
		t.Errorf("signed-in line names %v, want %s", s[0]["account"], account)
	}
	// A suspended review account is refused, and the refusal is its own line.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = now() WHERE id = $1`, account)
		return err
	})
	e.clock.advance(time.Minute)
	if err := e.request(reviewEmail, owner, "src2"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.verify(reviewEmail, reviewCode, owner); !errors.Is(err, auth.ErrAccountDisabled) {
		t.Fatalf("suspended review account = %v", err)
	}
	if r := log.events(t)[service.EventReviewRefused]; len(r) != 1 || r[0]["reason"] != "suspended" {
		t.Fatalf("refused lines = %v", r)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = NULL WHERE id = $1`, account)
		return err
	})
	if text := log.text(); strings.Contains(text, reviewCode) || strings.Contains(strings.ToLower(text), reviewEmail) {
		t.Fatal("a log line carries the review code or address")
	}
	// An ordinary address writes none of them.
	before := len(log.events(t))
	e.clock.advance(time.Minute)
	e.requestCode(t, "ada@example.com")
	if _, err := e.verify("ada@example.com", e.mail.lastCode(t), owner); err != nil {
		t.Fatal(err)
	}
	if after := log.events(t); len(after) != before || len(after[service.EventReviewSignedIn]) != 1 || len(after[service.EventReviewRefused]) != 1 {
		t.Fatalf("an ordinary sign-in wrote a review line: %v", after)
	}
}

// slowInbox takes as long as a real send.
type slowInbox struct {
	inbox
	took time.Duration
}

func (s *slowInbox) Send(ctx context.Context, m mail.Message) error {
	time.Sleep(s.took)
	return s.inbox.Send(ctx, m)
}

// A request for the review address answers as one for any address: the same
// result, the same row, the same limits, and no sooner than a request that
// sends an email.
func TestReviewSignInRequestAnswersLikeAnyAddress(t *testing.T) {
	e := reviewSetup(t)
	const took = 150 * time.Millisecond
	e.s.Mailer = &slowInbox{took: took}
	e.seedReviewAccount(t)
	for _, addr := range []string{"ada@example.com", "bea@example.com"} {
		if err := e.request(addr, owner, "src-"+addr); err != nil {
			t.Fatal(err)
		}
	}
	for _, addr := range []string{"cid@example.com", reviewEmail} {
		start := time.Now()
		if err := e.request(addr, owner, "src-"+addr); err != nil {
			t.Fatalf("%s: %v", addr, err)
		}
		if d := time.Since(start); d < took*2/3 {
			t.Errorf("%s answered in %v, a send takes %v", addr, d, took)
		}
		if n := len(e.codeRows(t, addr)); n != 1 {
			t.Errorf("%s: %d rows", addr, n)
		}
		var apiErr *service.Error
		if err := e.request(addr, owner, "src-"+addr); !errors.As(err, &apiErr) || apiErr.Status != 429 || apiErr.RetryAfter != 30*time.Second {
			t.Errorf("%s: immediate re-request = %v, want the same 429 as every address", addr, err)
		}
		if _, err := e.verify(addr, wrongCode(reviewCode), owner); !errors.Is(err, auth.ErrEmailCodeInvalid) {
			t.Errorf("%s: wrong code = %v", addr, err)
		}
	}
	// The requester limits hold for it as for any address.
	e.clock.advance(time.Minute)
	for i := 0; i < 2; i++ {
		if err := e.request(reviewEmail, owner, "src-"+reviewEmail); err != nil {
			t.Fatalf("request %d: %v", i+2, err)
		}
		e.clock.advance(time.Minute)
	}
	var apiErr *service.Error
	if err := e.request(reviewEmail, owner, "src-"+reviewEmail); !errors.As(err, &apiErr) || apiErr.Status != 429 {
		t.Fatalf("fourth request in the hour from one requester = %v, want 429", err)
	}
}

// A deleted review account that the sweep anonymises loses its mark, so the
// retention sweep runs and the address is free for a new review account.
func TestSweepAnonymisesADeletedReviewAccount(t *testing.T) {
	e := reviewSetup(t)
	ctx := context.Background()
	account := e.seedReviewAccount(t)
	p, err := e.s.ResolveSession(ctx, mustClaims(t, e, account))
	if err != nil {
		t.Fatal(err)
	}
	e.withOrder(t, account, "delivered")
	if _, err := e.s.DeleteAccount(ctx, p); err != nil {
		t.Fatalf("the review account with finished orders cannot be deleted: %v", err)
	}
	e.backdate(t, account)
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention sweep: %v", err)
	}
	var marked bool
	var email string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT review_account, email FROM account WHERE id = $1`, account).Scan(&marked, &email)
	})
	if marked || !strings.HasPrefix(email, "deleted+") {
		t.Fatalf("anonymised review account: marked=%v email=%q", marked, email)
	}
	e.seedReviewAccount(t)
}
