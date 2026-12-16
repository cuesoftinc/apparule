package service

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AppleRevoker ends a user's Apple authorization for the app.
type AppleRevoker interface {
	Revoke(ctx context.Context, refreshToken string) error
}

// DeletionGrace is how long a deletion request waits before the retention
// sweep purges the account; signing in during it cancels the deletion
// (flows/auth.md §4).
const DeletionGrace = 30 * 24 * time.Hour

// admitSignIn lets an account that just proved itself start a session. A
// suspended account is refused; an account waiting out its deletion grace has
// the deletion cancelled, with an in-app notice and an email to its address
// (flows/auth.md §4).
func (s *Services) admitSignIn(ctx context.Context, accountID string) error {
	var cancelled bool
	var email, lang string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		state, err := repository.GetSessionState(ctx, tx, accountID)
		if err != nil {
			return err
		}
		if state.Suspended {
			return auth.ErrAccountDisabled
		}
		// An account that picked no language takes the one the sign-in asked for (the Accept-Language header).
		if asked := i18n.FromContext(ctx); asked != "" {
			if err := repository.SetLanguageIfNone(ctx, tx, accountID, asked); err != nil {
				return err
			}
		}
		if !state.DeletionPending {
			return nil
		}
		if cancelled, err = repository.CancelDeletion(ctx, tx, accountID); err != nil || !cancelled {
			return err
		}
		to, err := repository.LoadAccountNotify(ctx, tx, accountID)
		if err != nil {
			return err
		}
		email, lang = to.Email, to.Language
		return notify(ctx, tx, note{To: accountID, Kind: "deletion_cancelled", PayloadRef: to.Username, RefKind: "account",
			Msg: say("n.deletion_cancelled")})
	})
	if err != nil || !cancelled {
		return err
	}
	slog.InfoContext(ctx, "account deletion cancelled by sign-in", "account", accountID)
	if email != "" && s.Mailer != nil {
		if err := s.Mailer.Send(ctx, mail.DeletionCancelled(email, lang, i18n.T(lang, "n.deletion_cancelled"))); err != nil {
			slog.WarnContext(ctx, "deletion cancelled notice not emailed", "error", err)
		}
	}
	return nil
}

func appleAAD(accountID string) []byte { return []byte("apple:" + accountID) }

// SignInApple resolves a verified Apple identity to its account id: by Apple
// subject, else by an address Apple vouches for as the user's own mailbox
// (binding the subject), else a new account. A private relay or unverified
// address is never stored as the account email and never links: the account
// is keyed on the Apple subject alone, so nobody can park someone else's
// address on an account they control (flows/auth.md §3). Apple sends the name
// once, on the first authorization, so it is read only for a new account.
//
// A refresh token the service will not keep is revoked. Revoking ends the
// whole Apple authorization, so a repeat sign-in replaces the stored token
// without revoking the old one: both belong to the same authorization.
func (s *Services) SignInApple(ctx context.Context, id *auth.AppleIdentity) (string, error) {
	if id.Sub == "" {
		s.DropAppleToken(ctx, id.RefreshToken)
		return "", errors.New("apple identity has no subject")
	}
	email := ""
	if id.EmailVerified && !id.PrivateRelay {
		email = auth.NormalizeEmail(id.Email)
	}
	var accountID string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		accountID, err = repository.FindAccountByAppleSub(ctx, tx, id.Sub)
		if !errors.Is(err, repository.ErrNotFound) || email == "" {
			return err
		}
		accountID, err = repository.FindAccountByEmail(ctx, tx, email)
		if err != nil {
			return err
		}
		// An account already linked to another Apple ID is ErrConflict: two Apple
		// IDs never share one account by email.
		return repository.BindAppleSub(ctx, tx, accountID, id.Sub)
	})
	created := false
	switch {
	case errors.Is(err, repository.ErrConflict):
		s.DropAppleToken(ctx, id.RefreshToken)
		return "", auth.ErrAppleAccountConflict
	case errors.Is(err, repository.ErrNotFound):
		name := strings.TrimSpace(id.Name)
		if name == "" && email == "" {
			name = "Apple user" // a relay or withheld address says nothing about the person
		}
		accountID, err = s.createAccount(ctx, newAccount{AppleSub: id.Sub, Email: email, Name: name},
			func(tx pgx.Tx) (string, error) { return repository.FindAccountByAppleSub(ctx, tx, id.Sub) })
		created = true
	}
	if err != nil {
		s.DropAppleToken(ctx, id.RefreshToken)
		return "", err
	}
	// The account now carries this Apple ID, so its token is kept for the
	// revocation at purge, even when the sign-in itself is refused below.
	if id.RefreshToken != "" {
		sealed, err := auth.SealSessionToken(s.Config.Auth.SessionSecret, id.RefreshToken, appleAAD(accountID))
		if err == nil {
			err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.SetAppleRefresh(ctx, tx, accountID, sealed) })
		}
		if err != nil {
			s.DropAppleToken(ctx, id.RefreshToken) // not kept, so not left live
			return "", err
		}
	}
	if !created {
		if err := s.admitSignIn(ctx, accountID); err != nil {
			return "", err
		}
	}
	return accountID, nil
}

// DropAppleToken revokes a refresh token the service will not keep (a refused
// or failed sign-in), best effort, so no Apple authorization outlives the
// service's record of it.
func (s *Services) DropAppleToken(ctx context.Context, token string) {
	if token == "" || s.Apple == nil {
		return
	}
	if err := s.Apple.Revoke(context.WithoutCancel(ctx), token); err != nil {
		slog.WarnContext(ctx, "apple token not revoked", "error", err)
	}
}

// RevokeAppleOnPurge ends the Apple authorization of an account the retention
// sweep is about to purge, then forgets the token. A token sealed under a
// retired secret cannot be read and is forgotten unrevoked, since keeping it
// would hold the deletion forever; any other failure leaves the token so the
// account waits for the next sweep.
func (s *Services) RevokeAppleOnPurge(ctx context.Context, accountID string, sealed []byte) error {
	token, err := auth.OpenSessionToken(s.Config.Auth.SessionSecret, sealed, appleAAD(accountID))
	switch {
	case err != nil:
		slog.ErrorContext(ctx, "apple token unreadable; purging without revoking", "account", accountID, "error", err)
	case s.Apple == nil:
		return errors.New("apple sign-in is not configured, so the apple authorization cannot be revoked")
	default:
		if err := s.Apple.Revoke(ctx, token); err != nil {
			return err
		}
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.ClearAppleRefresh(ctx, tx, accountID, sealed) })
}

// IssueSession signs the session token for an account that just proved itself,
// admitting it first (a suspended account is refused, a pending deletion is
// cancelled).
func (s *Services) IssueSession(ctx context.Context, accountID string) (string, error) {
	if err := s.admitSignIn(ctx, accountID); err != nil {
		return "", err
	}
	var token string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		state, err := repository.GetSessionState(ctx, tx, accountID)
		if err != nil {
			return err
		}
		if state.Suspended {
			return auth.ErrAccountDisabled
		}
		p, err := repository.LoadPrincipal(ctx, tx, accountID)
		if err != nil {
			return err
		}
		token, err = auth.IssueToken(s.Config.Auth.JWTSecret, s.Config.Auth.JWTAccessTTL, accountID, p.Email, state.Epoch, s.Now())
		return err
	})
	return token, err
}

// RequestEmailCode sends a one-time sign-in code to an address. It behaves the
// same for every address: one with no account, an active, suspended or
// deleting account alike get a stored code, the same limits and an email, so
// neither the answer nor its timing says anything about the account. Requests
// are limited per address (an hour and a day), per requester (an hour and a
// day, so one source cannot fill the address's daily cap alone), per source and
// overall; a refused request stores and sends nothing, and callers whose source
// cannot be read share one unattributed source, as SSO starts do. The binding is
// a secret the client made: the code can be tried only with it, so a request by
// someone else neither ends a code already sent nor lets them guess it.
//
// The review address (REVIEW_SIGNIN_EMAIL) goes through the same checks, limits
// (but not the per-address and per-requester caps, which guard against mail it never sends) and write, but what it stores is a code nobody holds, nothing is sent, and the
// answer waits as long as a send takes, so neither the answer nor its timing
// tells it from another address.
func (s *Services) RequestEmailCode(ctx context.Context, rawEmail, binding, sourceHash string) error {
	email := auth.NormalizeEmail(rawEmail)
	if !auth.ValidEmail(email) {
		return invalid("A valid email address is required")
	}
	a := s.Config.Auth
	review := a.IsReviewSignInEmail(email)
	signUp := a.IsReviewSignUpEmail(email) // a fixed code stands in for the email here too
	testDesigner := a.IsTestDesignerEmail(email)
	if !auth.ValidEmailBinding(binding) {
		if review {
			AuditReviewRequestRefused(ctx, ReviewRefusalMalformedBinding, sourceHash)
		}
		return newErr(http.StatusBadRequest, "invalid_binding", "The sign-in request is not valid")
	}
	if s.Mailer == nil {
		if review {
			AuditReviewRequestRefused(ctx, ReviewRefusalEmailUnavailable, sourceHash)
		}
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "Email sign-in is not available right now")
	}
	code, err := auth.NewEmailCode()
	if (review || signUp || testDesigner) && err == nil {
		code, err = reviewPlaceholder()
	}
	if err != nil {
		return err
	}
	hash := auth.HashEmailCode(a.SessionSecret, email, code)
	bindingHash := auth.HashEmailBinding(a.SessionSecret, email, binding)
	limits := repository.EmailCodeLimits{
		PerEmailHour: a.EmailCodePerEmailHour, PerEmailDay: a.EmailCodePerEmailDay, PerRequesterHour: a.EmailCodePerRequesterHour,
		PerRequesterDay: a.EmailCodePerRequesterDay,
		PerSourceHour:   a.EmailCodePerSourceHour, GlobalHour: a.EmailCodeGlobalHour, ResendGap: a.EmailCodeResendGap,
	}
	// A fixed-code address sends nothing, so the per-address and per-requester caps (anti mail-bombing) protect nothing there
	// and only let anyone, or a day of test sign-ins, lock the store reviewer or the release smoke test out. They are lifted;
	// the resend gap, the per-source and global caps and the shared wrong-guess lockout (the real guard on the fixed code) stay.
	limits.UncappedAddress = review || signUp || testDesigner
	now := s.Now()
	var refused error
	var verdict repository.EmailCodeVerdict
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := repository.LockEmailCodes(ctx, tx, email); err != nil {
			return err
		}
		var err error
		verdict, err = repository.CountEmailCodes(ctx, tx, email, sourceHash, now, limits)
		if err != nil {
			return err
		}
		switch verdict {
		case repository.EmailCodeTooSoon:
			refused = rateLimited(a.EmailCodeResendGap, "Wait a moment before asking for another code")
			return nil
		case repository.EmailCodeAllowed:
			return repository.StoreEmailCode(ctx, tx, email, hash, bindingHash, sourceHash, now, now.Add(a.EmailCodeTTL))
		}
		refused = rateLimited(time.Hour, "Too many code requests. Please try again later")
		return nil
	})
	if err != nil {
		return err
	}
	if refused != nil {
		if review {
			AuditReviewRequestRefused(ctx, reviewVerdictReason[verdict], sourceHash)
		}
		return refused
	}
	if review {
		auditReview(ctx, slog.LevelInfo, EventReviewRequested, "review sign-in code requested; nothing sent", "source", sourceHash)
		s.pace.wait(ctx)
		return nil
	}
	if signUp {
		auditReview(ctx, slog.LevelInfo, EventReviewSignUpRequested, "review sign-up code requested; nothing sent", "source", sourceHash)
		s.pace.wait(ctx)
		return nil
	}
	if testDesigner {
		auditReview(ctx, slog.LevelInfo, EventTestDesignerRequested, "test designer code requested; nothing sent", "source", sourceHash)
		s.pace.wait(ctx)
		return nil
	}
	minutes := int(a.EmailCodeTTL / time.Minute)
	started := time.Now()
	sendErr := s.Mailer.Send(ctx, mail.SignInCode(email, i18n.FromContext(ctx), code, minutes))
	if sendErr == nil && !mail.Reserved(email) { // a reserved address is never sent to, so it is not a send's timing
		s.pace.observe(time.Since(started))
	}
	if sendErr != nil {
		slog.ErrorContext(ctx, "email code not sent", "error", sendErr)
		detached := context.WithoutCancel(ctx) // a cancelled request still removes the code it could not send
		_ = s.DB.AsSystem(detached, func(tx pgx.Tx) error { return repository.DiscardEmailCode(detached, tx, email, hash) })
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "We couldn't send the code. Please try again")
	}
	return nil
}

// VerifyEmailCode spends a one-time code and signs the address in, returning
// the session token. The code is tried only with the binding of the request it
// came from: a call without that binding learns nothing, writes nothing and
// cannot spend anyone's attempts, so nobody else's guesses ever block the
// person who holds the code. A wrong guess counts against every live code of
// that binding (a code is spent after EmailCodeMaxAttempts of them, so guessing
// is bounded per code however many are asked for); a correct one spends all
// the address's live codes. Wrong guesses are also bounded per binding over a
// day: once the codes of a binding have taken EmailCodeDailyFailures of them,
// only a code that has taken none is tried, so a client takes at most
// EmailCodeDailyFailures plus one guess per code asked a day. The count reads
// the binding's own codes only, so a flood of guesses with other bindings never
// costs the person who holds this one a try. A guess equal to a code asked with
// another binding is an ordinary wrong guess: it is counted and answered exactly
// like any other, so nothing tells a guesser that a code is live. The address
// lock serializes the count and the guess, so parallel calls cannot slip past
// it. A first sign-in creates the account.
//
// For the review address the fixed review code (compared in constant time)
// stands in for the code that was never sent: it redeems a live code of the
// binding exactly as an emailed code would, so it needs a code request first and
// takes the same expiry, attempt cap and daily limit. It opens only the one
// account the seed marked for review, plain, and never creates one; any other
// account at that address takes it as a wrong guess.
//
// The review sign-up address takes its own fixed code the same way, with the
// same lockout, but then signs in as any first sign-in does: it creates the
// account, or opens the plain shopper account already there (never staff, the
// review account, a linked account, a designer or one with payout details).
func (s *Services) VerifyEmailCode(ctx context.Context, rawEmail, code, binding string) (string, error) {
	email := auth.NormalizeEmail(rawEmail)
	a := s.Config.Auth
	review := a.IsReviewSignInEmail(email)
	signUp := a.IsReviewSignUpEmail(email)
	testDesigner := a.IsTestDesignerEmail(email)
	if !auth.ValidEmail(email) || !auth.ValidEmailBinding(binding) {
		if review {
			AuditReviewFailed(ctx, ReviewRefusalMalformedBinding)
		}
		return "", auth.ErrEmailCodeInvalid
	}
	fixed := a.ReviewSignInCodeMatches(code)
	fixedSignUp := signUp && a.ReviewSignUpCodeMatches(code)
	fixedTestDesigner := testDesigner && a.TestDesignerCodeMatches(code)
	bindingHash := auth.HashEmailBinding(a.SessionSecret, email, binding)
	good, viaReview, viaSignUp, viaTestDesigner, locked := false, false, false, false, false
	var reviewID, refusal string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		now := s.Now()
		if err := repository.LockEmailCodes(ctx, tx, email); err != nil {
			return err
		}
		failures, err := repository.CountEmailFailures(ctx, tx, email, bindingHash, now.Add(-24*time.Hour))
		if err != nil {
			return err
		}
		if review || signUp || testDesigner {
			// Failed verifies at the address over every binding in a day switch the fixed code off, so a guesser who opens
			// bindings one after another still has only so many tries; a right guess is then answered as a wrong one.
			wrong, err := repository.CountReviewFailures(ctx, tx, email, now.Add(-24*time.Hour))
			if err != nil {
				return err
			}
			locked = wrong >= a.ReviewFailureLimit()
		}
		live, err := repository.LockLiveEmailCodes(ctx, tx, email, bindingHash, now, a.EmailCodeMaxAttempts, failures >= a.EmailCodeDailyFailures)
		if err != nil {
			return err
		}
		if auth.IsCodeShape(code) {
			for _, c := range live {
				if auth.EmailCodeMatches(a.SessionSecret, email, code, c.CodeHash) {
					good = true
					return repository.ConsumeEmailCodes(ctx, tx, email, now)
				}
			}
			if review && fixed && len(live) > 0 && !locked {
				if reviewID, refusal, err = repository.ReviewAccountAt(ctx, tx, email); err != nil {
					return err
				}
				if refusal == "" {
					good, viaReview = true, true
					return repository.ConsumeEmailCodes(ctx, tx, email, now)
				}
			}
			if fixedSignUp && len(live) > 0 && !locked {
				if reviewID, refusal, err = repository.ReviewSignUpAccountAt(ctx, tx, email); err != nil {
					return err
				}
				if refusal == "" {
					good, viaSignUp = true, true
					return repository.ConsumeEmailCodes(ctx, tx, email, now)
				}
			}
			if fixedTestDesigner && len(live) > 0 && !locked {
				if reviewID, refusal, err = repository.TestDesignerAccountAt(ctx, tx, email); err != nil {
					return err
				}
				if refusal == "" {
					good, viaTestDesigner = true, true
					return repository.ConsumeEmailCodes(ctx, tx, email, now)
				}
			}
		}
		if (review || signUp || testDesigner) && len(live) > 0 && auth.IsCodeShape(code) {
			// One append-only row per guess that spent an attempt on a live code of the caller's own binding (the bound
			// RecordEmailCodeFailure uses), so asking for fresh codes never resets the count and verifies with no live
			// code, which anyone can post, never count.
			if err := repository.RecordReviewFailure(ctx, tx, email, now); err != nil {
				return err
			}
		}
		return repository.RecordEmailCodeFailure(ctx, tx, live) // commits the guess
	})
	switch {
	case err != nil:
		return "", err
	case review && refusal != "":
		auditReview(ctx, slog.LevelError, EventReviewRefused, "review sign-in refused: the account at the review address is not the review account",
			"reason", refusal, "account", reviewID)
		return "", auth.ErrEmailCodeInvalid
	case review && locked && fixed:
		auditReview(ctx, slog.LevelWarn, EventReviewLockedOut, "review sign-in: the fixed code is off for 24 hours after repeated wrong codes",
			"limit", a.ReviewFailureLimit())
		return "", auth.ErrEmailCodeInvalid
	case review && !good:
		why := ReviewFailedWrongCode
		if fixed {
			why = ReviewFailedNoLiveRequest // the right code, but no request of this binding is live: never asked, expired or spent
		}
		AuditReviewFailed(ctx, why)
		return "", auth.ErrEmailCodeInvalid
	case signUp && refusal != "":
		auditReview(ctx, slog.LevelError, EventReviewSignUpRefused, "review sign-up refused: the account at the sign-up address is not a plain shopper's",
			"reason", refusal, "account", reviewID)
		return "", auth.ErrEmailCodeInvalid
	case signUp && !good:
		why := ReviewFailedWrongCode
		switch {
		case locked && fixedSignUp:
			why = ReviewFailedVerifyLimit // the fixed code is off for the day after repeated wrong codes
		case fixedSignUp:
			why = ReviewFailedNoLiveRequest
		}
		auditReview(ctx, slog.LevelWarn, EventReviewSignUpFailed, "review sign-up: the code did not sign in", "reason", why)
		return "", auth.ErrEmailCodeInvalid
	case testDesigner && refusal != "":
		auditReview(ctx, slog.LevelError, EventTestDesignerRefused, "test designer sign-in refused: the account at that address is staff, the review account or linked",
			"reason", refusal, "account", reviewID)
		return "", auth.ErrEmailCodeInvalid
	case testDesigner && !good:
		why := ReviewFailedWrongCode
		switch {
		case locked && fixedTestDesigner:
			why = ReviewFailedVerifyLimit
		case fixedTestDesigner:
			why = ReviewFailedNoLiveRequest
		}
		auditReview(ctx, slog.LevelWarn, EventTestDesignerFailed, "test designer sign-in: the code did not sign in", "reason", why)
		return "", auth.ErrEmailCodeInvalid
	case !good:
		return "", auth.ErrEmailCodeInvalid
	}
	if viaReview {
		token, err := s.IssueSession(ctx, reviewID)
		switch {
		case err == nil:
			auditReview(ctx, slog.LevelInfo, EventReviewSignedIn, "review sign-in: signed in with the review code", "account", reviewID)
		case errors.Is(err, auth.ErrAccountDisabled):
			auditReview(ctx, slog.LevelError, EventReviewRefused, "review sign-in refused: the review account is suspended", "reason", "suspended", "account", reviewID)
		}
		return token, err
	}
	var accountID string
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		accountID, err = repository.FindAccountByEmail(ctx, tx, email)
		return err
	})
	if errors.Is(err, repository.ErrNotFound) {
		accountID, err = s.createAccount(ctx, newAccount{Email: email},
			func(tx pgx.Tx) (string, error) { return repository.FindAccountByEmail(ctx, tx, email) })
	}
	if err != nil {
		return "", err
	}
	if viaTestDesigner {
		auditReview(ctx, slog.LevelInfo, EventTestDesignerSignedIn, "test designer sign-in: signed in with the test designer code", "account", accountID)
	}
	if viaSignUp {
		auditReview(ctx, slog.LevelInfo, EventReviewSignUpSignedIn, "review sign-up: signed in with the sign-up code", "account", accountID)
	}
	return s.IssueSession(ctx, accountID)
}

// DeleteAccount is the in-app deletion request: it refuses while money is in
// flight, then flags the account. Nothing leaves yet: for DeletionGrace the
// user can change their mind by signing in, and only then does the retention
// sweep revoke Apple and purge or anonymise the account (flows/auth.md §4).
func (s *Services) DeleteAccount(ctx context.Context, p *Principal) (*model.Account, error) {
	var out *model.Account
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		busy, err := repository.ActiveMoney(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if busy {
			return conflict("account_has_active_orders", "Finish or cancel your open orders before deleting your account")
		}
		if err := repository.RequestDeletion(ctx, tx, p.AccountID); err != nil {
			return err
		}
		// "You will be signed out everywhere": every session issued so far ends with the request;
		// signing in again inside the grace cancels the deletion.
		if err := repository.BumpSessionEpoch(ctx, tx, p.AccountID); err != nil {
			return err
		}
		if err := repository.DeleteDeviceTokens(ctx, tx, p.AccountID); err != nil {
			return err
		}
		if err := s.endHostStreams(ctx, tx, p.AccountID); err != nil {
			return err
		}
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}
