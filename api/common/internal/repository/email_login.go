package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// EmailCodeLimits bound how many codes may be requested.
type EmailCodeLimits struct {
	PerEmailHour  int
	PerSourceHour int
	GlobalHour    int
	ResendGap     time.Duration
}

// EmailCodeVerdict says why a code request was refused.
type EmailCodeVerdict int

const (
	EmailCodeAllowed EmailCodeVerdict = iota
	EmailCodeTooSoon
	EmailCodeEmailLimit
	EmailCodeSourceLimit
	EmailCodeGlobalLimit
)

// LockEmailCodes serializes code requests for one address for the rest of the
// transaction, so two parallel requests cannot both pass the limits.
func LockEmailCodes(ctx context.Context, tx pgx.Tx, email string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('email-code:' || $1, 0))`, email)
	return err
}

// CountEmailCodes applies the request limits at now and reports the first one hit.
func CountEmailCodes(ctx context.Context, tx pgx.Tx, email, sourceHash string, now time.Time, l EmailCodeLimits) (EmailCodeVerdict, error) {
	hour := now.Add(-time.Hour)
	var perEmail, perSource, global int
	var latest *time.Time
	err := tx.QueryRow(ctx, `SELECT
			count(*) FILTER (WHERE email = $1),
			count(*) FILTER (WHERE source_hash = $2),
			count(*),
			max(created_at) FILTER (WHERE email = $1)
		FROM email_login_code WHERE created_at > $3`, email, sourceHash, hour).Scan(&perEmail, &perSource, &global, &latest)
	if err != nil {
		return EmailCodeAllowed, err
	}
	switch {
	case latest != nil && now.Sub(*latest) < l.ResendGap:
		return EmailCodeTooSoon, nil
	case perEmail >= l.PerEmailHour:
		return EmailCodeEmailLimit, nil
	case perSource >= l.PerSourceHour:
		return EmailCodeSourceLimit, nil
	case global >= l.GlobalHour:
		return EmailCodeGlobalLimit, nil
	}
	return EmailCodeAllowed, nil
}

// StoreEmailCode ends every earlier code for the address and stores the new
// one's hash, pruning rows a day past their use.
func StoreEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash, sourceHash string, now, expiresAt time.Time) error {
	if _, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE created_at < $1`, now.Add(-24*time.Hour)); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE email_login_code SET consumed_at = $2 WHERE email = $1 AND consumed_at IS NULL`, email, now); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO email_login_code (email, code_hash, source_hash, expires_at, created_at)
		VALUES ($1, $2, $3, $4, $5)`, email, codeHash, sourceHash, expiresAt, now)
	return translate(err)
}

// EmailCode is the live code of an address.
type EmailCode struct {
	ID       string
	CodeHash string
	Attempts int
}

// LockLiveEmailCode reads and holds the address's unused, unexpired code, or
// ErrNotFound when there is none.
func LockLiveEmailCode(ctx context.Context, tx pgx.Tx, email string, now time.Time) (*EmailCode, error) {
	var c EmailCode
	err := tx.QueryRow(ctx, `SELECT id, code_hash, attempts FROM email_login_code
		WHERE email = $1 AND consumed_at IS NULL AND expires_at > $2
		ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, email, now).Scan(&c.ID, &c.CodeHash, &c.Attempts)
	if err != nil {
		return nil, translate(err)
	}
	return &c, nil
}

// ConsumeEmailCode spends the code; it reports false when it was already spent.
func ConsumeEmailCode(ctx context.Context, tx pgx.Tx, id string, now time.Time) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE email_login_code SET consumed_at = $2 WHERE id = $1 AND consumed_at IS NULL`, id, now)
	return tag.RowsAffected() == 1, err
}

// FailEmailCode records a wrong guess and spends the code once maxAttempts is reached.
func FailEmailCode(ctx context.Context, tx pgx.Tx, id string, maxAttempts int, now time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE email_login_code SET attempts = attempts + 1,
		consumed_at = CASE WHEN attempts + 1 >= $2 THEN $3 ELSE consumed_at END WHERE id = $1`, id, maxAttempts, now)
	return err
}

// DiscardEmailCode deletes a code whose email could not be sent.
func DiscardEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash string) error {
	_, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE email = $1 AND code_hash = $2`, email, codeHash)
	return err
}
