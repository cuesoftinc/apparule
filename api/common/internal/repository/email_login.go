package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// EmailCodeLimits bound how many codes may be requested. A requester is one
// source asking for one address; callers whose source cannot be read share the
// one unattributed source. PerRequesterDay keeps one requester from filling the
// address's PerEmailDay alone, so locking an address out takes many sources.
type EmailCodeLimits struct {
	PerEmailHour     int
	PerEmailDay      int
	PerRequesterHour int
	PerRequesterDay  int
	PerSourceHour    int
	GlobalHour       int
	ResendGap        time.Duration
	// UncappedAddress lifts the per-address and per-requester caps (hour and day) for an address that sends no email: a
	// fixed-code address (review sign-in, review sign-up, test designer). Those caps exist to stop mail-bombing and to keep
	// one address from being locked out by many requests; with nothing sent the first protects nothing and the second is
	// only a way to lock a store reviewer or a release smoke test out. The resend gap, the source and global caps still apply.
	UncappedAddress bool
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
	var perEmailDay, perRequesterDay int
	err = tx.QueryRow(ctx, `SELECT count(*), count(*) FILTER (WHERE source_hash = $3) FROM email_login_code WHERE email = $1 AND created_at > $2`,
		email, now.Add(-24*time.Hour), sourceHash).Scan(&perEmailDay, &perRequesterDay)
	if err != nil {
		return EmailCodeAllowed, err
	}
	switch {
	case latest != nil && now.Sub(*latest) < l.ResendGap:
		return EmailCodeTooSoon, nil
	case !l.UncappedAddress && (perRequester >= l.PerRequesterHour || perRequesterDay >= l.PerRequesterDay):
		return EmailCodeRequesterLimit, nil
	case !l.UncappedAddress && (perEmail >= l.PerEmailHour || perEmailDay >= l.PerEmailDay):
		return EmailCodeEmailLimit, nil
	case perSource >= l.PerSourceHour:
		return EmailCodeSourceLimit, nil
	case global >= l.GlobalHour:
		return EmailCodeGlobalLimit, nil
	}
	return EmailCodeAllowed, nil
}

// StoreEmailCode stores the new code's hash and its client binding's hash,
// pruning rows a day past their use. Codes already stored stay valid: a binding
// is held only by the client that asked, so a request by someone else cannot
// end a code in an inbox.
func StoreEmailCode(ctx context.Context, tx pgx.Tx, email, codeHash, bindingHash, sourceHash string, now, expiresAt time.Time) error {
	if _, err := tx.Exec(ctx, `DELETE FROM email_login_code WHERE created_at < $1`, now.Add(-24*time.Hour)); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO email_login_code (email, code_hash, binding_hash, source_hash, expires_at, created_at)
		VALUES ($1, $2, $3, $4, $5, $6)`, email, codeHash, bindingHash, sourceHash, expiresAt, now)
	return translate(err)
}

// EmailCode is one live code of an address.
type EmailCode struct {
	ID       string
	CodeHash string
}

// CountEmailFailures is how many wrong guesses the codes of one binding took
// since the cutoff: a guess counts once for every live code it was tried on.
// It reads only the binding's own codes, since a guess can be tried only with
// the binding, so what another client does never uses up this client's tries.
func CountEmailFailures(ctx context.Context, tx pgx.Tx, email, bindingHash string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT COALESCE(sum(attempts), 0)::int FROM email_login_code
		WHERE email = $1 AND binding_hash = $2 AND created_at > $3`, email, bindingHash, since).Scan(&n)
	return n, err
}

// RecordReviewFailure appends one failed verify at the review address and drops rows a day old.
func RecordReviewFailure(ctx context.Context, tx pgx.Tx, email string, now time.Time) error {
	if _, err := tx.Exec(ctx, `DELETE FROM review_signin_failure WHERE created_at < $1`, now.Add(-24*time.Hour)); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO review_signin_failure (email, created_at) VALUES ($1, $2)`, email, now)
	return translate(err)
}

// CountReviewFailures is how many failed verifies the review address took since the cutoff, over every client binding.
func CountReviewFailures(ctx context.Context, tx pgx.Tx, email string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM review_signin_failure WHERE email = $1 AND created_at > $2`, email, since).Scan(&n)
	return n, err
}

// LockLiveEmailCodes reads and holds the codes of an address that a guess with
// this binding may be tried on: unused, unexpired and under the attempt cap,
// newest first; with freshOnly, only those that have taken no wrong guess yet.
// A binding that matches none (not the one the code was asked with, or none
// live) is an empty list, and nothing is locked.
func LockLiveEmailCodes(ctx context.Context, tx pgx.Tx, email, bindingHash string, now time.Time, maxAttempts int, freshOnly bool) ([]EmailCode, error) {
	rows, err := tx.Query(ctx, `SELECT id, code_hash FROM email_login_code
		WHERE email = $1 AND binding_hash = $2 AND consumed_at IS NULL AND expires_at > $3 AND attempts < $4
		AND (NOT $5 OR attempts = 0)
		ORDER BY created_at DESC, id FOR UPDATE`, email, bindingHash, now, maxAttempts, freshOnly)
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

// RecordEmailCodeFailure counts one wrong guess against every code it was tried
// on: a code is spent once it has taken its attempt cap of wrong guesses.
func RecordEmailCodeFailure(ctx context.Context, tx pgx.Tx, tried []EmailCode) error {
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
