package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
)

// phoneCodeLimits are the texted-code bounds: a code costs money, so they are
// tighter than the email ones.
func (s *Services) phoneCodeLimits() repository.PhoneCodeLimits {
	a := s.Config.Auth
	return repository.PhoneCodeLimits{PerPhoneHour: min(a.EmailCodePerEmailHour, 5), PerSourceHour: a.EmailCodePerSourceHour, ResendGap: a.EmailCodeResendGap}
}

// RequestPhoneCode texts a one-time sign-in code to a number. It answers the
// same for a number with an account and one without. The binding is a secret
// the client made: the code can be tried only with it.
func (s *Services) RequestPhoneCode(ctx context.Context, rawPhone, binding, sourceHash string) error {
	phone, ok := sms.NormalizePhone(rawPhone)
	if !ok {
		return invalid("A valid phone number with its country code is required")
	}
	if !auth.ValidEmailBinding(binding) {
		return newErr(http.StatusBadRequest, "invalid_binding", "The sign-in request is not valid")
	}
	if s.SMS == nil {
		return newErr(http.StatusServiceUnavailable, "phone_unavailable", "Phone sign-in is not available right now")
	}
	a := s.Config.Auth
	code, err := auth.NewEmailCode()
	if err != nil {
		return err
	}
	hash := auth.HashEmailCode(a.SessionSecret, phone, code)
	bindingHash := auth.HashEmailBinding(a.SessionSecret, phone, binding)
	now := s.Now()
	var refused error
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := repository.LockPhoneCodes(ctx, tx, phone); err != nil {
			return err
		}
		verdict, err := repository.CountPhoneCodes(ctx, tx, phone, sourceHash, now, s.phoneCodeLimits())
		if err != nil {
			return err
		}
		switch verdict {
		case repository.PhoneCodeTooSoon:
			refused = rateLimited(a.EmailCodeResendGap, "Wait a moment before asking for another code")
			return nil
		case repository.PhoneCodeLimit:
			refused = rateLimited(time.Hour, "Too many code requests. Please try again later")
			return nil
		}
		return repository.StorePhoneCode(ctx, tx, phone, hash, bindingHash, sourceHash, now, now.Add(a.EmailCodeTTL))
	})
	if err != nil {
		return err
	}
	if refused != nil {
		return refused
	}
	text := fmt.Sprintf("Your Apparule sign-in code is %s. It expires in %d minutes. If you did not ask for it, ignore this message.", code, int(a.EmailCodeTTL/time.Minute))
	if sendErr := s.SMS.Send(ctx, phone, text); sendErr != nil {
		slog.ErrorContext(ctx, "phone code not sent", "error", sendErr)
		detached := context.WithoutCancel(ctx)
		_ = s.DB.AsSystem(detached, func(tx pgx.Tx) error { return repository.DiscardPhoneCode(detached, tx, phone, hash) })
		switch {
		case sms.IsCode(sendErr, sms.CodeBadRequest):
			return newErr(http.StatusUnprocessableEntity, "phone_rejected", "That number can't receive a text. Check it and try again")
		case sms.IsCode(sendErr, sms.CodeRateLimited):
			return rateLimited(time.Minute, "Too many texts right now. Please try again in a minute")
		}
		return newErr(http.StatusServiceUnavailable, "phone_unavailable", "We couldn't send the code. Please try again")
	}
	return nil
}

// VerifyPhoneCode spends a texted code and signs the number in, returning the
// session token. A first sign-in creates the account. A wrong guess counts
// against every live code of the binding.
func (s *Services) VerifyPhoneCode(ctx context.Context, rawPhone, code, binding string) (string, error) {
	phone, ok := sms.NormalizePhone(rawPhone)
	if !ok || !auth.ValidEmailBinding(binding) {
		return "", auth.ErrEmailCodeInvalid
	}
	a := s.Config.Auth
	bindingHash := auth.HashEmailBinding(a.SessionSecret, phone, binding)
	good := false
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		now := s.Now()
		if err := repository.LockPhoneCodes(ctx, tx, phone); err != nil {
			return err
		}
		live, err := repository.LockLivePhoneCodes(ctx, tx, phone, bindingHash, now, a.EmailCodeMaxAttempts)
		if err != nil {
			return err
		}
		if auth.IsCodeShape(code) {
			for _, c := range live {
				if auth.EmailCodeMatches(a.SessionSecret, phone, code, c.CodeHash) {
					good = true
					return repository.ConsumePhoneCodes(ctx, tx, phone, now)
				}
			}
		}
		return repository.RecordPhoneCodeFailure(ctx, tx, live)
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
		accountID, err = repository.FindAccountByPhone(ctx, tx, phone)
		return err
	})
	if errors.Is(err, repository.ErrNotFound) {
		accountID, err = s.createAccount(ctx, newAccount{Phone: phone, Name: "Apparule user"},
			func(tx pgx.Tx) (string, error) { return repository.FindAccountByPhone(ctx, tx, phone) })
	}
	if err != nil {
		return "", err
	}
	return s.IssueSession(ctx, accountID)
}

// PhoneEnabled reports whether a text-message provider is wired.
func (s *Services) PhoneEnabled() bool { return s.SMS != nil }
