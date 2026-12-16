package service

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	mrand "math/rand/v2"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The store review sign-in (flows/auth.md "Store review sign-in"): one address,
// REVIEW_SIGNIN_EMAIL, signs in on the emailed-code screen with the fixed code
// REVIEW_SIGNIN_CODE. Its code request stores a code nobody holds and sends
// nothing; its verify accepts the fixed code against that stored request, under
// the same binding, expiry, attempt and daily limits as any code. Every use is
// one audit line, each event its own name; a code request the limits, the
// human-proof check or a malformed binding refuses is one too.
const (
	EventReviewRequested      = "auth.review_signin.requested"
	EventReviewRequestRefused = "auth.review_signin.request_refused"
	EventReviewSignedIn       = "auth.review_signin.signed_in"
	EventReviewFailed         = "auth.review_signin.failed"
	EventReviewRefused        = "auth.review_signin.refused"
	EventReviewLockedOut      = "auth.review_signin.locked_out"
)

// The review sign-up (flows/auth.md "Store review sign-up"): one more address,
// REVIEW_SIGNUP_EMAIL, takes the fixed code REVIEW_SIGNUP_CODE the same way,
// but signs up through the ordinary path, so the App Review recording can
// register and delete an account without an emailed code. The account it opens
// is a plain shopper's and stays one (reviewSignUp). Its uses are audit lines
// of their own.
const (
	EventReviewSignUpRequested = "auth.review_signup.requested"
	EventReviewSignUpSignedIn  = "auth.review_signup.signed_in"
	EventReviewSignUpFailed    = "auth.review_signup.failed"
	EventReviewSignUpRefused   = "auth.review_signup.refused"
)

// The test designer sign-in: one more address, TEST_DESIGNER_SIGNIN_EMAIL, takes the fixed code
// TEST_DESIGNER_SIGNIN_CODE the same way, so the staging escrow release leg can run with a real designer
// (the store review account is refused payouts by the database). It opens an ordinary account, creating it on first
// use, and is never on in production (config.Auth.TestDesignerEnabled). Its uses are audit lines of their own.
const (
	EventTestDesignerRequested = "auth.test_designer.requested"
	EventTestDesignerSignedIn  = "auth.test_designer.signed_in"
	EventTestDesignerFailed    = "auth.test_designer.failed"
	EventTestDesignerRefused   = "auth.test_designer.refused"
)

// Why a code request or a guess at the review address went no further.
const (
	ReviewRefusalResendGap        = "resend_gap"
	ReviewRefusalRequesterLimit   = "requester_limit"
	ReviewRefusalAddressLimit     = "address_limit"
	ReviewRefusalSourceLimit      = "source_limit"
	ReviewRefusalGlobalLimit      = "global_limit"
	ReviewRefusalMalformedBinding = "malformed_binding"
	ReviewRefusalHumanProof       = "human_proof"
	ReviewRefusalEmailUnavailable = "email_unavailable"
	ReviewFailedWrongCode         = "wrong_code"
	ReviewFailedNoLiveRequest     = "no_live_request"
	ReviewFailedVerifyLimit       = "verify_limit"
)

// reviewVerdictReason names each limit a code request can hit.
var reviewVerdictReason = map[repository.EmailCodeVerdict]string{
	repository.EmailCodeTooSoon:        ReviewRefusalResendGap,
	repository.EmailCodeRequesterLimit: ReviewRefusalRequesterLimit,
	repository.EmailCodeEmailLimit:     ReviewRefusalAddressLimit,
	repository.EmailCodeSourceLimit:    ReviewRefusalSourceLimit,
	repository.EmailCodeGlobalLimit:    ReviewRefusalGlobalLimit,
}

// AuditReviewRequestRefused writes the one line of a refused code request at
// the review address, with the source hash.
func AuditReviewRequestRefused(ctx context.Context, reason, sourceHash string) {
	auditReview(ctx, slog.LevelWarn, EventReviewRequestRefused, "review sign-in: the code request was refused", "reason", reason, "source", sourceHash)
}

// AuditReviewFailed writes the one line of a guess at the review address that
// did not sign in. The monitor in deploy-runbook.md counts these lines.
func AuditReviewFailed(ctx context.Context, reason string) {
	auditReview(ctx, slog.LevelWarn, EventReviewFailed, "review sign-in: the code did not sign in", "reason", reason)
}

// ErrReviewAddressTaken stops the server when REVIEW_SIGNIN_EMAIL is held by
// an account the seed did not mark: that person would silently stop getting
// emailed codes. It names neither the address nor the code.
var ErrReviewAddressTaken = errors.New("REVIEW_SIGNIN_EMAIL is held by an account that is not the store review account: " +
	"choose an unused address, or unset REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE (flows/auth.md \"Store review sign-in\")")

// CheckReviewAddress refuses to start the review sign-in on an address an
// ordinary account already holds. It does nothing while the feature is off.
func CheckReviewAddress(ctx context.Context, db *repository.DB, a config.Auth) error {
	if !a.ReviewSignInEnabled() {
		return nil
	}
	var taken bool
	err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		taken, err = repository.ReviewAddressTaken(ctx, tx, a.ReviewSignInEmail)
		return err
	})
	if err != nil {
		return err
	}
	if taken {
		return ErrReviewAddressTaken
	}
	return nil
}

// reviewPlaceholder is what a review code request stores in place of a code:
// 32 random bytes, so it is never six digits and nothing anyone types matches it.
func reviewPlaceholder() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

// sendPace keeps how long this instance's recent sign-in emails took to send,
// so a review code request, which sends nothing, answers no sooner than a
// request that sends: the answer's timing does not tell the review address
// from any other.
type sendPace struct {
	mu   sync.Mutex
	took [paceWindow]time.Duration
	n    int
	next int
}

// paceWindow is how many recent sends the wait is drawn from.
const paceWindow = 32

// paceBeforeAnySend is the wait drawn on an instance that has not sent yet,
// spread by a quarter either way.
const paceBeforeAnySend = 400 * time.Millisecond

func (p *sendPace) observe(d time.Duration) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.took[p.next] = d
	p.next = (p.next + 1) % paceWindow
	p.n = min(p.n+1, paceWindow)
}

// sample is one of the recent send times at random, or the default spread
// when there is none yet.
func (p *sendPace) sample() time.Duration {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.n == 0 {
		return paceBeforeAnySend*3/4 + time.Duration(mrand.Int64N(int64(paceBeforeAnySend/2)+1))
	}
	return p.took[mrand.IntN(p.n)]
}

// wait holds a review code request as long as a send takes, or until the
// request is cancelled.
func (p *sendPace) wait(ctx context.Context) {
	t := time.NewTimer(p.sample())
	defer t.Stop()
	select {
	case <-ctx.Done():
	case <-t.C:
	}
}

// auditReview writes the one audit line of a review sign-in use. It never
// carries the code or the address.
func auditReview(ctx context.Context, level slog.Level, event, msg string, args ...any) {
	slog.Log(ctx, level, msg, append([]any{"event", event}, args...)...)
}

// reviewSignUp reports the account at the review sign-up address: while the
// sign-up is on, it is a shopper and nothing more. Unset, it is an ordinary account.
func (s *Services) reviewSignUp(p *Principal) bool {
	return s.Config != nil && p != nil && s.Config.Auth.IsReviewSignUpEmail(auth.NormalizeEmail(p.Email))
}

// The refusals of the review sign-up account, each `403 forbidden` with
// `details.reason: review_signup` (flows/auth.md "Store review sign-up").
const (
	reviewSignUpDesigner = "This account can't become a designer."
	reviewSignUpPayout   = "Payout details can't be added to this account."
	reviewSignUpSell     = "This account can't sell."
	reviewSignUpBuy      = "This account can't pay for anything."
)

// reviewMoneyTestAllowed says whether the store review accounts may take part in test money on staging: the review
// designer holds Paystack payout details and the review sign-up account pays. The review account
// is never paid (App Review must not move money), so the answer is no everywhere except staging run on a Paystack
// test key: both must hold, so a production service that is misconfigured with a test key, or a staging service
// that holds a live key, stays closed. Staging's test key moves no real money, which is what lets the
// commission journey (quote, payment, refund) be proven there with the review designer.
func reviewMoneyTestAllowed(env, paystackSecretKey string) bool {
	return env == "staging" && strings.HasPrefix(strings.TrimSpace(paystackSecretKey), "sk_test_")
}

// allowReviewPayouts opens the database's review-account payout trigger (migration 0138) for this transaction when
// reviewMoneyTestAllowed says so; everywhere else it does nothing and the trigger stays closed.
func (s *Services) allowReviewPayouts(ctx context.Context, tx pgx.Tx) error {
	if !reviewMoneyTestAllowed(logging.Env(), s.Config.Paystack.SecretKey) {
		return nil
	}
	_, err := tx.Exec(ctx, `SELECT set_config('app.review_payouts', 'on', true)`)
	return err
}

// refuseReviewSignUp is the one gate: nil for every other account.
func (s *Services) refuseReviewSignUp(p *Principal, message string) error {
	// Paying is the one refusal staging opens, with the payout details (R167, one gate): on a Paystack test key no
	// real money moves, so the sign-up account may pay there. Selling, designing and payouts stay refused.
	if message == reviewSignUpBuy && reviewMoneyTestAllowed(logging.Env(), s.Config.Paystack.SecretKey) {
		return nil
	}
	if s.reviewSignUp(p) {
		return forbidden("review_signup", message)
	}
	return nil
}
