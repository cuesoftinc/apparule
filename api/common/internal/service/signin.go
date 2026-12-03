package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AppleRevoker ends a user's Apple authorization for the app.
type AppleRevoker interface {
	Revoke(ctx context.Context, refreshToken string) error
}

// requireSignInAllowed refuses an account that is suspended or on its way out,
// so no method can start a session on it (flows/auth.md §4).
func (s *Services) requireSignInAllowed(ctx context.Context, accountID string) error {
	var state repository.SessionState
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		state, err = repository.GetSessionState(ctx, tx, accountID)
		return err
	})
	switch {
	case err != nil:
		return err
	case state.Suspended:
		return auth.ErrAccountDisabled
	case state.DeletionPending:
		return auth.ErrAccountDeleting
	}
	return nil
}

func appleAAD(accountID string) []byte { return []byte("apple:" + accountID) }

// SignInApple resolves a verified Apple identity to its account id: by Apple
// subject, else by Apple's verified real email (binding the subject), else a
// new account. A private relay address is not a mailbox the user proved, so it
// never links to an existing account; it only names a new one. Apple sends the
// name once, on the first authorization, so it is read only for a new account.
func (s *Services) SignInApple(ctx context.Context, id *auth.AppleIdentity) (string, error) {
	if id.Sub == "" {
		return "", errors.New("apple identity has no subject")
	}
	var accountID string
	created := false
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		accountID, err = repository.FindAccountByAppleSub(ctx, tx, id.Sub)
		if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		if id.Email == "" || !id.EmailVerified || id.PrivateRelay {
			return repository.ErrNotFound
		}
		accountID, err = repository.FindAccountByEmail(ctx, tx, id.Email)
		if err != nil {
			return err
		}
		return repository.BindAppleSub(ctx, tx, accountID, id.Sub)
	})
	switch {
	case errors.Is(err, repository.ErrConflict):
		return "", auth.ErrAppleAccountConflict
	case errors.Is(err, repository.ErrNotFound):
		if id.Email == "" {
			return "", auth.ErrAppleNoEmail
		}
		name := strings.TrimSpace(id.Name)
		if name == "" && id.PrivateRelay {
			name = "Apple user" // a relay address says nothing about the person
		}
		accountID, err = s.createAccount(ctx, newAccount{AppleSub: id.Sub, Email: id.Email, Name: name},
			func(tx pgx.Tx) (string, error) { return repository.FindAccountByAppleSub(ctx, tx, id.Sub) })
		created = true
	}
	if err != nil {
		return "", err
	}
	if !created {
		if err := s.requireSignInAllowed(ctx, accountID); err != nil {
			s.dropAppleToken(ctx, id.RefreshToken) // never kept for an account on its way out
			return "", err
		}
	}
	if id.RefreshToken != "" {
		sealed, err := auth.SealSessionToken(s.Config.Auth.SessionSecret, id.RefreshToken, appleAAD(accountID))
		if err != nil {
			return "", err
		}
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.SetAppleRefresh(ctx, tx, accountID, sealed) }); err != nil {
			return "", err
		}
	}
	return accountID, nil
}

// dropAppleToken revokes a token the service will not keep, best effort.
func (s *Services) dropAppleToken(ctx context.Context, token string) {
	if token == "" || s.Apple == nil {
		return
	}
	if err := s.Apple.Revoke(ctx, token); err != nil {
		slog.WarnContext(ctx, "apple token not revoked", "error", err)
	}
}

// IssueSession signs the session token for an account that just proved itself.
func (s *Services) IssueSession(ctx context.Context, accountID string) (string, error) {
	var token string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		state, err := repository.GetSessionState(ctx, tx, accountID)
		if err != nil {
			return err
		}
		switch {
		case state.Suspended:
			return auth.ErrAccountDisabled
		case state.DeletionPending:
			return auth.ErrAccountDeleting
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

// RequestEmailCode sends a one-time sign-in code to an address. It answers the
// same whether or not the address has an account, and says nothing about an
// account that cannot sign in. Requests are limited per address and per source,
// and overall; a refused request stores and sends nothing.
func (s *Services) RequestEmailCode(ctx context.Context, rawEmail, sourceHash string) error {
	email := auth.NormalizeEmail(rawEmail)
	if !auth.ValidEmail(email) {
		return invalid("A valid email address is required")
	}
	if s.Mailer == nil {
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "Email sign-in is not available right now")
	}
	a := s.Config.Auth
	code, err := auth.NewEmailCode()
	if err != nil {
		return err
	}
	hash := auth.HashEmailCode(a.SessionSecret, email, code)
	now := s.Now()
	var refused error
	stored := false
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := repository.LockEmailCodes(ctx, tx, email); err != nil {
			return err
		}
		verdict, err := repository.CountEmailCodes(ctx, tx, email, sourceHash, now, repository.EmailCodeLimits{
			PerEmailHour: a.EmailCodePerEmailHour, PerSourceHour: a.EmailCodePerSourceHour,
			GlobalHour: a.EmailCodeGlobalHour, ResendGap: a.EmailCodeResendGap,
		})
		if err != nil {
			return err
		}
		switch verdict {
		case repository.EmailCodeTooSoon:
			refused = rateLimited(a.EmailCodeResendGap, "Wait a moment before asking for another code")
			return nil
		case repository.EmailCodeEmailLimit, repository.EmailCodeSourceLimit, repository.EmailCodeGlobalLimit:
			refused = rateLimited(time.Hour, "Too many code requests. Please try again later")
			return nil
		}
		if id, err := repository.FindAccountByEmail(ctx, tx, email); err == nil {
			state, err := repository.GetSessionState(ctx, tx, id)
			if err != nil {
				return err
			}
			if state.Suspended || state.DeletionPending {
				return nil // the caller sees the same answer; no code exists to use
			}
		} else if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		stored = true
		return repository.StoreEmailCode(ctx, tx, email, hash, sourceHash, now, now.Add(a.EmailCodeTTL))
	})
	if err != nil {
		return err
	}
	if refused != nil {
		return refused
	}
	if !stored {
		return nil
	}
	minutes := int(a.EmailCodeTTL / time.Minute)
	sendErr := s.Mailer.Send(ctx, mail.Message{
		To:      email,
		Subject: "Your Apparule sign-in code",
		Text: fmt.Sprintf("Your Apparule sign-in code is %s. It expires in %d minutes and works once. "+
			"If you did not ask for it, you can ignore this email.", code, minutes),
	})
	if sendErr != nil {
		slog.ErrorContext(ctx, "email code not sent", "error", sendErr)
		_ = s.DB.AsSystem(context.WithoutCancel(ctx), func(tx pgx.Tx) error { return repository.DiscardEmailCode(ctx, tx, email, hash) })
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "We couldn't send the code. Please try again")
	}
	return nil
}

// VerifyEmailCode spends a one-time code and signs the address in, returning
// the session token. A wrong guess counts against the code; the code is spent
// by one correct submission or after the allowed number of wrong ones. A
// first sign-in creates the account.
func (s *Services) VerifyEmailCode(ctx context.Context, rawEmail, code string) (string, error) {
	email := auth.NormalizeEmail(rawEmail)
	if !auth.ValidEmail(email) || !auth.IsCodeShape(code) {
		return "", auth.ErrEmailCodeInvalid
	}
	a := s.Config.Auth
	good := false
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		now := s.Now()
		live, err := repository.LockLiveEmailCode(ctx, tx, email, now)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		if !auth.EmailCodeMatches(a.SessionSecret, email, code, live.CodeHash) {
			return repository.FailEmailCode(ctx, tx, live.ID, a.EmailCodeMaxAttempts, now) // commits the guess
		}
		good, err = repository.ConsumeEmailCode(ctx, tx, live.ID, now)
		return err
	})
	if err != nil {
		return "", err
	}
	if !good {
		return "", auth.ErrEmailCodeInvalid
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
	return s.IssueSession(ctx, accountID)
}

// DeleteAccount is the in-app deletion: it refuses while money is in flight,
// revokes the user's Apple authorization when they signed in with Apple, then
// flags the account so the retention sweep purges or anonymises it
// (flows/auth.md §4). When Apple cannot be reached nothing changes and the
// request can be repeated.
func (s *Services) DeleteAccount(ctx context.Context, p *Principal) (*model.Account, error) {
	var sealed []byte
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		busy, err := repository.ActiveMoney(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if busy {
			return conflict("account_has_active_orders", "Finish or cancel your open orders before deleting your account")
		}
		sealed, err = repository.AppleRefresh(ctx, tx, p.AccountID)
		return err
	})
	if err != nil {
		return nil, err
	}
	if len(sealed) > 0 {
		token, err := auth.OpenSessionToken(s.Config.Auth.SessionSecret, sealed, appleAAD(p.AccountID))
		switch {
		case err != nil:
			// A token sealed under a retired secret cannot be read, and refusing would lock the user in.
			slog.ErrorContext(ctx, "apple token unreadable; deleting without revoking", "account", p.AccountID, "error", err)
		case s.Apple == nil:
			return nil, newErr(http.StatusServiceUnavailable, "apple_unavailable", "Apple sign-in is not configured here; try again later")
		default:
			if err := s.Apple.Revoke(ctx, token); err != nil {
				slog.ErrorContext(ctx, "apple revoke failed", "account", p.AccountID, "error", err)
				return nil, newErr(http.StatusServiceUnavailable, "apple_revoke_failed", "We couldn't reach Apple to disconnect your Apple ID. Please try again")
			}
		}
	}
	var out *model.Account
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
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
		if err := repository.SetAppleRefresh(ctx, tx, p.AccountID, nil); err != nil {
			return err
		}
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}
