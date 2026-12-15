package repository

import (
	"context"
	"sync"

	"github.com/jackc/pgx/v5"
)

// Everything a signed-in request resolves from a session (the principal and the session state) is cached for a few
// seconds. A write that revokes a session or changes what one resolves to (sign-out, sign-out everywhere, suspension,
// deletion, a role, staff, a parent hold, the age band, a strike, KYC) calls TouchAuth in the transaction that makes
// it; the cached sessions of that account are dropped once the transaction has committed, before the caller's response.
// TestAuthWritesTouchAuth fails the build for a function that writes such state without it.

// authHook drops the cached sessions of an account ("" drops every account's); the app sets it.
var authHook func(ctx context.Context, account string)

// SetAuthHook installs the function TouchAuth's commit calls; nil turns it off.
func SetAuthHook(f func(ctx context.Context, account string)) { authHook = f }

var touched sync.Map // pgx.Tx -> *[]string, while the transaction runs

// TouchAuth records that the transaction changes the auth state of accountID.
func TouchAuth(tx pgx.Tx, accountID string) {
	if list, ok := touched.Load(tx); ok {
		l := list.(*[]string)
		*l = append(*l, accountID)
		return
	}
	if authHook != nil { // a transaction not opened by DB: drop now, before its commit
		authHook(context.Background(), accountID)
	}
}

// TouchAuthAll records a change whose accounts are not known here (a bulk update, a designer's payout state).
func TouchAuthAll(tx pgx.Tx) { TouchAuth(tx, "") }

// withTouch runs begin with fn wrapped so that the accounts fn touched are dropped from the session cache once the
// transaction committed.
func withTouch(ctx context.Context, begin func(fn func(pgx.Tx) error) error, fn func(pgx.Tx) error) error {
	var list []string
	var cur pgx.Tx
	err := begin(func(tx pgx.Tx) error {
		cur = tx
		touched.Store(tx, &list)
		return fn(tx)
	})
	if cur != nil {
		touched.Delete(cur)
	}
	if err == nil && authHook != nil {
		seen := map[string]bool{}
		for _, a := range list {
			if !seen[a] {
				seen[a] = true
				authHook(ctx, a)
			}
		}
	}
	return err
}
