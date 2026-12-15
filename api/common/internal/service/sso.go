package service

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	// ssoHandoffTTL is how long the browser has to redeem a handoff.
	ssoHandoffTTL = 5 * time.Minute
	// ssoHandoffReplayTTL is how long a redeemed code returns the same session.
	ssoHandoffReplayTTL = time.Minute
)

func randomURLToken() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

// CreateSSOHandoff signs the account in after Google and returns the two
// one-time codes: the URL-visible body code (redeemed with the PKCE verifier)
// and the cookie code (redeemed from an HttpOnly cookie).
func (s *Services) CreateSSOHandoff(ctx context.Context, accountID, challenge string) (bodyCode, cookieCode string, err error) {
	if bodyCode, err = randomURLToken(); err != nil {
		return "", "", err
	}
	if cookieCode, err = randomURLToken(); err != nil {
		return "", "", err
	}
	now := s.Now()
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.CreateSSOHandoff(ctx, tx, repository.NewSSOHandoff{
			BodyCodeHash:   auth.HashHandoffCode(bodyCode),
			CookieCodeHash: auth.HashHandoffCode(cookieCode),
			AccountID:      accountID,
			Challenge:      challenge,
			ExpiresAt:      now.Add(ssoHandoffTTL),
		}, now)
	})
	return bodyCode, cookieCode, err
}

// RedeemSSOHandoff turns a handoff code into the session token. The first
// redemption issues and seals the token; a repeat on the same channel within
// the replay window returns the same one, anything else is invalid.
func (s *Services) RedeemSSOHandoff(ctx context.Context, code, channel, verifier string) (string, error) {
	codeHash := auth.HashHandoffCode(code)
	var token string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		now := s.Now()
		h, err := repository.LockSSOHandoff(ctx, tx, codeHash, channel, now)
		if err != nil {
			return err
		}
		if channel == auth.HandoffChannelBody && !auth.VerifierMatchesChallenge(verifier, h.Challenge) {
			return auth.ErrHandoffInvalid
		}
		if h.Channel != nil && *h.Channel != channel {
			return auth.ErrHandoffInvalid
		}
		state, err := repository.GetSessionState(ctx, tx, h.AccountID)
		if err != nil {
			return err
		}
		if state.Suspended {
			return auth.ErrHandoffInvalid
		}
		aad := auth.HandoffAAD(channel, codeHash)
		if len(h.TokenCiphertext) > 0 {
			if state.Epoch != h.SessionEpoch {
				return auth.ErrHandoffInvalid
			}
			token, err = auth.OpenSessionToken(s.Config.Auth.SessionSecret, h.TokenCiphertext, aad)
			return err
		}
		if h.Channel != nil || h.ConsumedAt != nil {
			return auth.ErrHandoffInvalid
		}
		p, err := repository.LoadPrincipal(ctx, tx, h.AccountID)
		if err != nil {
			return err
		}
		token, err = auth.IssueToken(s.Config.Auth.JWTSecret, s.Config.Auth.JWTAccessTTL, h.AccountID, p.Email, state.Epoch, now)
		if err != nil {
			return err
		}
		sealed, err := auth.SealSessionToken(s.Config.Auth.SessionSecret, token, aad)
		if err != nil {
			return err
		}
		return repository.MarkSSOHandoffRedeemed(ctx, tx, h.ID, channel, sealed, state.Epoch, now, now.Add(ssoHandoffReplayTTL))
	})
	if errors.Is(err, repository.ErrNotFound) {
		return "", auth.ErrHandoffInvalid
	}
	if err != nil {
		return "", err
	}
	return token, nil
}

// ResolveSession checks a verified token against the account: the epoch must
// match, so a revoke ends every older token. It returns auth.ErrSessionInvalid
// for a stale token and the principal otherwise.
func (s *Services) ResolveSession(ctx context.Context, claims *auth.Claims) (*Principal, error) {
	// A resolved session is reused for readcache.SessionTTL; a revoke or any change to the account's auth state drops
	// it first (repository.TouchAuth). A cache that errors reads the database.
	look := s.ReadCache.GetSession(ctx, claims.Subject, claims.ID, claims.SessionEpoch)
	if look.Hit {
		var p Principal
		if json.Unmarshal(look.Body, &p) == nil && p.AccountID == claims.Subject {
			return &p, nil
		}
	}
	state, p, err := repository.ReadSession(ctx, s.DB, claims.Subject, claims.ID)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, auth.ErrSessionInvalid
	}
	if err == nil && (state.Epoch != claims.SessionEpoch || state.Revoked) {
		return nil, auth.ErrSessionInvalid
	}
	if err == nil && look.Usable() {
		if b, merr := json.Marshal(p); merr == nil {
			s.ReadCache.PutSession(ctx, look, b)
		}
	}
	return p, err
}

// RevokeSessionToken ends only the session the token belongs to (logout), so
// the person's other devices stay signed in.
func (s *Services) RevokeSessionToken(ctx context.Context, claims *auth.Claims) error {
	now := s.Now()
	expires := now.Add(24 * time.Hour)
	if claims.ExpiresAt != nil {
		expires = claims.ExpiresAt.Time
	}
	expires = expires.Add(auth.TokenLeeway)
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.RevokeSessionToken(ctx, tx, claims.Subject, claims.ID, expires, now)
	})
}

// RevokeSession ends every session of the account (sign out everywhere) when
// the token is still the account's current one: its epoch matches and its own
// session was not logged out. It reports whether sessions were ended.
func (s *Services) RevokeSession(ctx context.Context, claims *auth.Claims) (bool, error) {
	var revoked bool
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		gone, err := repository.SessionTokenRevoked(ctx, tx, claims.ID)
		if err != nil || gone {
			return err
		}
		revoked, err = repository.BumpSessionEpochFrom(ctx, tx, claims.Subject, claims.SessionEpoch)
		return err
	})
	return revoked, err
}
