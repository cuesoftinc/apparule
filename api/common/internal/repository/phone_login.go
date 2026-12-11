package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// PhoneCodeLimits bound how many codes may be texted.
type PhoneCodeLimits struct {
	PerPhoneHour  int
	PerSourceHour int
	ResendGap     time.Duration
}

// PhoneCodeVerdict says why a code request was refused.
type PhoneCodeVerdict int

const (
	PhoneCodeAllowed PhoneCodeVerdict = iota
	PhoneCodeTooSoon
	PhoneCodeLimit
)

// LockPhoneCodes serializes code requests and checks for one number.
func LockPhoneCodes(ctx context.Context, tx pgx.Tx, phone string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('phone-code:' || $1, 0))`, phone)
	return err
}

// CountPhoneCodes applies the request limits at now.
func CountPhoneCodes(ctx context.Context, tx pgx.Tx, phone, sourceHash string, now time.Time, l PhoneCodeLimits) (PhoneCodeVerdict, error) {
	var perPhone, perSource int
	var latest *time.Time
	err := tx.QueryRow(ctx, `SELECT count(*) FILTER (WHERE phone = $1), count(*) FILTER (WHERE source_hash = $2),
			max(created_at) FILTER (WHERE phone = $1 AND source_hash = $2)
		FROM phone_login_code WHERE created_at > $3`, phone, sourceHash, now.Add(-time.Hour)).Scan(&perPhone, &perSource, &latest)
	if err != nil {
		return PhoneCodeAllowed, err
	}
	switch {
	case latest != nil && now.Sub(*latest) < l.ResendGap:
		return PhoneCodeTooSoon, nil
	case perPhone >= l.PerPhoneHour, perSource >= l.PerSourceHour:
		return PhoneCodeLimit, nil
	}
	return PhoneCodeAllowed, nil
}

// StorePhoneCode stores a code's hash and its client binding's hash.
func StorePhoneCode(ctx context.Context, tx pgx.Tx, phone, codeHash, bindingHash, sourceHash string, now, expiresAt time.Time) error {
	if _, err := tx.Exec(ctx, `DELETE FROM phone_login_code WHERE created_at < $1`, now.Add(-24*time.Hour)); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO phone_login_code (phone, code_hash, binding_hash, source_hash, expires_at, created_at)
		VALUES ($1, $2, $3, $4, $5, $6)`, phone, codeHash, bindingHash, sourceHash, expiresAt, now)
	return translate(err)
}

// LockLivePhoneCodes reads and holds the codes a guess with this binding may
// be tried on: unused, unexpired and under the attempt cap, newest first.
func LockLivePhoneCodes(ctx context.Context, tx pgx.Tx, phone, bindingHash string, now time.Time, maxAttempts int) ([]EmailCode, error) {
	rows, err := tx.Query(ctx, `SELECT id, code_hash FROM phone_login_code
		WHERE phone = $1 AND binding_hash = $2 AND consumed_at IS NULL AND expires_at > $3 AND attempts < $4
		ORDER BY created_at DESC, id FOR UPDATE`, phone, bindingHash, now, maxAttempts)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (EmailCode, error) {
		var c EmailCode
		err := r.Scan(&c.ID, &c.CodeHash)
		return c, err
	})
}

// ConsumePhoneCodes spends every live code of the number.
func ConsumePhoneCodes(ctx context.Context, tx pgx.Tx, phone string, now time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE phone_login_code SET consumed_at = $2 WHERE phone = $1 AND consumed_at IS NULL`, phone, now)
	return err
}

// RecordPhoneCodeFailure counts one wrong guess against every code it was tried on.
func RecordPhoneCodeFailure(ctx context.Context, tx pgx.Tx, tried []EmailCode) error {
	if len(tried) == 0 {
		return nil
	}
	ids := make([]string, len(tried))
	for i, c := range tried {
		ids[i] = c.ID
	}
	_, err := tx.Exec(ctx, `UPDATE phone_login_code SET attempts = attempts + 1 WHERE id = ANY($1::uuid[])`, ids)
	return err
}

// DiscardPhoneCode deletes a code whose text could not be sent.
func DiscardPhoneCode(ctx context.Context, tx pgx.Tx, phone, codeHash string) error {
	_, err := tx.Exec(ctx, `DELETE FROM phone_login_code WHERE phone = $1 AND code_hash = $2`, phone, codeHash)
	return err
}

// FindAccountByPhone returns the account id for a number.
func FindAccountByPhone(ctx context.Context, tx pgx.Tx, phone string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE phone = $1`, phone).Scan(&id)
	return id, translate(err)
}
