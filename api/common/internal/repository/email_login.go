package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// LiveEmailCodes is how many of an address's newest unexpired codes stay valid:
// a new request ends only codes older than these, so asking again, or someone
// else asking for the same address, does not kill a code already in an inbox.
const LiveEmailCodes = 5

// EmailCodeLimits bound how many codes may be requested. A requester is one
// source asking for one address. Attributed is false when the source address
// cannot be told apart (no trusted proxy setting behind a load balancer); the
// per-source limit is then skipped rather than shared by every caller.
type EmailCodeLimits struct {
	PerEmailHour     int
	PerRequesterHour int
	PerSourceHour    int
	GlobalHour       int
	ResendGap        time.Duration
	Attributed       bool
}

// EmailCodeVerdict says why a code request was refused.
type EmailCodeVerdict int

const (
	EmailCodeAllowed EmailCodeVerdict = iota
	EmailCodeTooSoon
	EmailCodeRequesterLimit
	EmailCodeEmailLimit
	EmailCodeSourceLimit
	EmailCodeGlobalLimit
)

// LockEmailCodes serializes code requests and checks for one address for the
// rest of the transaction, so parallel calls cannot both pass the limits.
func LockEmailCodes(ctx context.Context, tx pgx.Tx, email string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('email-code:' || $1, 0))`, email)
	return err
}

// CountEmailCodes applies the request limits at now and reports the first one hit.
func CountEmailCodes(ctx context.Context, tx pgx.Tx, email, sourceHash string, now time.Time, l EmailCodeLimits) (EmailCodeVerdict, error) {
	hour := now.Add(-time.Hour)
	var perEmail, perRequester, perSource, global int
	var latest *time.Time
	err := tx.QueryRow(ctx, `SELECT
			count(*) FILTER (WHERE email = $1),
			count(*) FILTER (WHERE email = $1 AND source_hash = $2),
			count(*) FILTER (WHERE source_hash = $2),
			count(*),
			max(created_at) FILTER (WHERE email = $1 AND source_hash = $2)
		FROM email_login_code WHERE created_at > $3`, email, sourceHash, hour).Scan(&perEmail, &perRequester, &perSource, &global, &latest)
	if err != nil {
		return EmailCodeAllowed, err
	}
	switch {
	case latest != nil && now.Sub(*latest) < l.ResendGap:
		return EmailCodeTooSoon, nil
	case l.Attributed && perRequester >= l.PerRequesterHour:
		return EmailCodeRequesterLimit, nil
	case perEmail >= l.PerEmailHour:
		return EmailCodeEmailLimit, nil
	case l.Attributed && perSource >= l.PerSourceHour:
		return EmailCodeSourceLimit, nil
	case global >= l.GlobalHour:
		return EmailCodeGlobalLimit, nil
	}
	return EmailCodeAllowed, nil
}

// StoreEmailCode stores the new code's hash and ends the address's live codes
// beyond the newest LiveEmailCodes, pruning rows a day past their use.
func StoreEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash, sourceHash string, now, expiresAt time.Time) error {
	day := now.Add(-24 * time.Hour)
	if _, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE created_at < $1`, day); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `DELETE FROM email_login_failure WHERE created_at < $1`, day); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `INSERT INTO email_login_code (email, code_hash, source_hash, expires_at, created_at)
		VALUES ($1, $2, $3, $4, $5)`, email, codeHash, sourceHash, expiresAt, now); err != nil {
		return translate(err)
	}
	_, err := tx.Exec(ctx, `UPDATE email_login_code SET consumed_at = $2 WHERE id IN (
			SELECT id FROM email_login_code WHERE email = $1 AND consumed_at IS NULL AND expires_at > $2
			ORDER BY created_at DESC, id OFFSET $3)`, email, now, LiveEmailCodes)
	return err
}

// EmailCode is one live code of an address.
type EmailCode struct {
	ID       string
	CodeHash string
}

// LockLiveEmailCodes reads and holds the address's unused, unexpired codes,
// newest first; none is an empty list.
func LockLiveEmailCodes(ctx context.Context, tx pgx.Tx, email string, now time.Time) ([]EmailCode, error) {
	rows, err := tx.Query(ctx, `SELECT id, code_hash FROM email_login_code
		WHERE email = $1 AND consumed_at IS NULL AND expires_at > $2
		ORDER BY created_at DESC, id LIMIT $3 FOR UPDATE`, email, now, LiveEmailCodes)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (EmailCode, error) {
		var c EmailCode
		err := r.Scan(&c.ID, &c.CodeHash)
		return c, err
	})
}

// ConsumeEmailCodes spends every live code of the address, so the one used
// cannot sign in twice and the others die with it.
func ConsumeEmailCodes(ctx context.Context, tx pgx.Tx, email string, now time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE email_login_code SET consumed_at = $2 WHERE email = $1 AND consumed_at IS NULL`, email, now)
	return err
}

// EmailFailureLimits bound wrong guesses per hour, across every code.
type EmailFailureLimits struct {
	PerEmailHour  int
	PerSourceHour int
	Attributed    bool
}

// EmailCodeLockout reports whether wrong guesses lock the address or the
// source out at now, and when the oldest guess that counts ages out.
func EmailCodeLockout(ctx context.Context, tx pgx.Tx, email, sourceHash string, now time.Time, l EmailFailureLimits) (bool, time.Duration, error) {
	hour := now.Add(-time.Hour)
	var perEmail, perSource int
	var oldestEmail, oldestSource *time.Time
	err := tx.QueryRow(ctx, `SELECT
			count(*) FILTER (WHERE email = $1),
			count(*) FILTER (WHERE source_hash = $2),
			min(created_at) FILTER (WHERE email = $1),
			min(created_at) FILTER (WHERE source_hash = $2)
		FROM email_login_failure WHERE created_at > $3 AND (email = $1 OR source_hash = $2)`,
		email, sourceHash, hour).Scan(&perEmail, &perSource, &oldestEmail, &oldestSource)
	if err != nil {
		return false, 0, err
	}
	switch {
	case perEmail >= l.PerEmailHour:
		return true, oldestEmail.Add(time.Hour).Sub(now), nil
	case l.Attributed && perSource >= l.PerSourceHour:
		return true, oldestSource.Add(time.Hour).Sub(now), nil
	}
	return false, 0, nil
}

// RecordEmailCodeFailure counts one wrong guess against the address and source.
func RecordEmailCodeFailure(ctx context.Context, tx pgx.Tx, email, sourceHash string, now time.Time) error {
	_, err := tx.Exec(ctx, `INSERT INTO email_login_failure (email, source_hash, created_at) VALUES ($1, $2, $3)`, email, sourceHash, now)
	return err
}

// DiscardEmailCode deletes a code whose email could not be sent.
func DiscardEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash string) error {
	_, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE email = $1 AND code_hash = $2`, email, codeHash)
	return err
}
