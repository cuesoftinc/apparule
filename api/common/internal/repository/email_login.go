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
// source asking for one address.
type EmailCodeLimits struct {
	PerEmailHour     int
	PerRequesterHour int
	PerSourceHour    int
	GlobalHour       int
	ResendGap        time.Duration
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
	case perRequester >= l.PerRequesterHour:
		return EmailCodeRequesterLimit, nil
	case perEmail >= l.PerEmailHour:
		return EmailCodeEmailLimit, nil
	case perSource >= l.PerSourceHour:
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

// LockLiveEmailCodes reads and holds the address's codes a guess may still be
// tried on: unused, unexpired and under the attempt cap, newest first. None is
// an empty list.
func LockLiveEmailCodes(ctx context.Context, tx pgx.Tx, email string, now time.Time, maxAttempts int) ([]EmailCode, error) {
	rows, err := tx.Query(ctx, `SELECT id, code_hash FROM email_login_code
		WHERE email = $1 AND consumed_at IS NULL AND expires_at > $2 AND attempts < $3
		ORDER BY created_at DESC, id LIMIT $4 FOR UPDATE`, email, now, maxAttempts, LiveEmailCodes)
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

// EmailFailureLimits bound wrong guesses per hour: from one source across every
// address, and from everyone together.
type EmailFailureLimits struct {
	PerSourceHour int
	GlobalHour    int
}

// EmailCodeLockout reports whether wrong guesses lock the source, or everyone,
// out at now, and when the oldest guess that counts ages out.
func EmailCodeLockout(ctx context.Context, tx pgx.Tx, sourceHash string, now time.Time, l EmailFailureLimits) (bool, time.Duration, error) {
	var perSource, global int
	var oldestSource, oldest *time.Time
	err := tx.QueryRow(ctx, `SELECT
			count(*) FILTER (WHERE source_hash = $1),
			count(*),
			min(created_at) FILTER (WHERE source_hash = $1),
			min(created_at)
		FROM email_login_failure WHERE created_at > $2`, sourceHash, now.Add(-time.Hour)).Scan(&perSource, &global, &oldestSource, &oldest)
	if err != nil {
		return false, 0, err
	}
	switch {
	case perSource >= l.PerSourceHour:
		return true, oldestSource.Add(time.Hour).Sub(now), nil
	case global >= l.GlobalHour:
		return true, oldest.Add(time.Hour).Sub(now), nil
	}
	return false, 0, nil
}

// RecordEmailCodeFailure counts one wrong guess against its source and overall,
// and against every code it was tried on: a code is spent once it has taken its
// attempt cap of wrong guesses.
func RecordEmailCodeFailure(ctx context.Context, tx pgx.Tx, sourceHash string, tried []EmailCode, now time.Time) error {
	if _, err := tx.Exec(ctx, `INSERT INTO email_login_failure (source_hash, created_at) VALUES ($1, $2)`, sourceHash, now); err != nil {
		return err
	}
	if len(tried) == 0 {
		return nil
	}
	ids := make([]string, len(tried))
	for i, c := range tried {
		ids[i] = c.ID
	}
	_, err := tx.Exec(ctx, `UPDATE email_login_code SET attempts = attempts + 1 WHERE id = ANY($1::uuid[])`, ids)
	return err
}

// DiscardEmailCode deletes a code whose email could not be sent.
func DiscardEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash string) error {
	_, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE email = $1 AND code_hash = $2`, email, codeHash)
	return err
}
