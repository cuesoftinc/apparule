package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// AppAttestKey is a device key registered from an App Attest attestation.
type AppAttestKey struct {
	KeyID       string
	PublicKey   []byte
	Counter     uint32
	Environment string
}

// AppAttestKey reads one key; ErrNotFound when the id was never registered.
func (db *DB) AppAttestKey(ctx context.Context, keyID string) (*AppAttestKey, error) {
	var k AppAttestKey
	var counter int64
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT key_id, public_key, counter, environment FROM app_attest_key WHERE key_id = $1`, keyID).
			Scan(&k.KeyID, &k.PublicKey, &counter, &k.Environment)
	})
	if err != nil {
		return nil, translate(err)
	}
	k.Counter = uint32(counter)
	return &k, nil
}

// InsertAppAttestKey stores a key; ErrConflict when the id is registered.
func (db *DB) InsertAppAttestKey(ctx context.Context, k AppAttestKey, now time.Time) error {
	return translate(db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO app_attest_key (key_id, public_key, counter, environment, created_at, last_used_at)
			VALUES ($1, $2, $3, $4, $5, $5)`, k.KeyID, k.PublicKey, int64(k.Counter), k.Environment, now)
		return err
	}))
}

// AdvanceAppAttestCounter stores counter when it is above the stored one and
// reports whether it did; one statement, so two calls with the same counter
// cannot both win.
func (db *DB) AdvanceAppAttestCounter(ctx context.Context, keyID string, counter uint32, now time.Time) (bool, error) {
	var advanced bool
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE app_attest_key SET counter = $2, last_used_at = $3 WHERE key_id = $1 AND counter < $2`,
			keyID, int64(counter), now)
		advanced = tag.RowsAffected() == 1
		return err
	})
	return advanced, err
}
