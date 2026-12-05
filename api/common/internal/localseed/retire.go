package localseed

import (
	"context"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// Retired counts the rows of the earlier seed that a run removed.
type Retired struct {
	Accounts int `json:"accounts"`
	Posts    int `json:"posts"`
	Orders   int `json:"orders"`
}

// retire removes the earlier seed: the accounts in retiredAccounts (only when
// their email is on EmailDomain), their posts, and every order on them. It
// returns the object keys to delete once the transaction commits. An order on a
// retired designer that the seed did not write, or one that has ledger lines,
// stops the run instead of being deleted.
func (r *run) retire(tx pgx.Tx) (Retired, []string, error) {
	var out Retired
	emails := make([]string, len(retiredAccounts))
	for i, u := range retiredAccounts {
		emails[i] = email(u)
	}
	accounts, err := textColumn(r, tx, `SELECT id::text FROM account WHERE email = ANY($1)`, emails)
	if err != nil {
		return out, nil, err
	}
	postIDs := make([]string, len(retiredPosts))
	for i, k := range retiredPosts {
		postIDs[i] = seedID("post", k)
	}
	designers, err := textColumn(r, tx, `SELECT id::text FROM designer_profile WHERE account_id::text = ANY($1)`, accounts)
	if err != nil {
		return out, nil, err
	}
	posts, err := textColumn(r, tx, `SELECT id::text FROM post WHERE id::text = ANY($1) OR designer_id::text = ANY($2)`, postIDs, designers)
	if err != nil {
		return out, nil, err
	}
	orders, err := r.retiredOrders(tx, accounts, designers, posts)
	if err != nil {
		return out, nil, err
	}
	if len(accounts) == 0 && len(posts) == 0 && len(orders) == 0 {
		return out, nil, nil
	}
	keys, err := textColumn(r, tx, `SELECT object_key FROM post_media WHERE post_id::text = ANY($1)`, posts)
	if err != nil {
		return out, nil, err
	}
	for _, u := range retiredAccounts {
		keys = append(keys, r.avatarKey(u))
	}
	workspaces, err := textColumn(r, tx, `SELECT workspace_id::text FROM workspace_member WHERE account_id::text = ANY($1)`, accounts)
	if err != nil {
		return out, nil, err
	}
	for _, step := range []string{
		`DELETE FROM notification WHERE payload_ref = ANY($1)`,
		`DELETE FROM payment_attempt WHERE request_id::text = ANY($1)`,
		`DELETE FROM payment WHERE request_id::text = ANY($1)`,
		`DELETE FROM payout WHERE request_id::text = ANY($1)`,
		`DELETE FROM request WHERE id::text = ANY($1)`,
	} {
		if _, err := tx.Exec(r.ctx, step, orders); err != nil {
			return out, nil, fmt.Errorf("retire orders: %w", err)
		}
	}
	// A message keeps no sender once its account goes, so the conversations
	// the retired accounts were in go first and the seed writes them again.
	if _, err := tx.Exec(r.ctx, `DELETE FROM conversation WHERE id IN
		(SELECT conversation_id FROM conversation_member WHERE account_id::text = ANY($1))`, accounts); err != nil {
		return out, nil, fmt.Errorf("retire conversations: %w", err)
	}
	// Accounts take their profile, posts, likes, comments, saves, follows,
	// notifications, customer and measurements with them; the workspace does not.
	tag, err := tx.Exec(r.ctx, `DELETE FROM account WHERE id::text = ANY($1)`, accounts)
	if err != nil {
		return out, nil, fmt.Errorf("retire accounts: %w", err)
	}
	out.Accounts = int(tag.RowsAffected())
	if _, err := tx.Exec(r.ctx, `DELETE FROM workspace w WHERE w.id::text = ANY($1)
		AND NOT EXISTS (SELECT 1 FROM workspace_member m WHERE m.workspace_id = w.id)`, workspaces); err != nil {
		return out, nil, fmt.Errorf("retire workspaces: %w", err)
	}
	out.Posts, out.Orders = len(posts), len(orders)
	return out, keys, nil
}

// retiredOrders finds the orders on retired designers, posts or accounts and
// checks that the earlier seed wrote each of them.
func (r *run) retiredOrders(tx pgx.Tx, accounts, designers, posts []string) ([]string, error) {
	rows, err := tx.Query(r.ctx, `SELECT id::text, customer_account_id::text, snapshot_id::text FROM request
		WHERE designer_id::text = ANY($1) OR post_id::text = ANY($2)
			OR customer_account_id::text = ANY($3) OR designer_account_id::text = ANY($3)`, designers, posts, accounts)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id, customer, marker string
		if err := rows.Scan(&id, &customer, &marker); err != nil {
			return nil, err
		}
		if !isRetiredOrder(customer, marker) {
			return nil, fmt.Errorf("order %s is on a retired seed designer but the seed did not write it: delete it by hand, then rerun", id)
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	rows.Close()
	var ledger int
	if err := tx.QueryRow(r.ctx, `SELECT (SELECT count(*) FROM ledger_entry WHERE request_id::text = ANY($1))
		+ (SELECT count(*) FROM payment_outcome WHERE request_id::text = ANY($1))`, ids).Scan(&ledger); err != nil {
		return nil, err
	}
	if ledger > 0 {
		return nil, fmt.Errorf("%d ledger or outcome rows belong to retired seed orders: the ledger is append-only, so they cannot be removed", ledger)
	}
	return ids, nil
}

func isRetiredOrder(customer, marker string) bool {
	for _, k := range retiredOrderKeys {
		if marker == seedID("order", customer, k) {
			return true
		}
	}
	return false
}

func textColumn(r *run, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(r.ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []string{}
	for rows.Next() {
		var s string
		if err := rows.Scan(&s); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}

// deleteObjects removes the retired media. A key that is already gone is not an error.
func deleteObjects(ctx context.Context, store storage.Store, keys []string) error {
	for _, k := range keys {
		if !strings.HasPrefix(k, store.Prefix()+"/media/") {
			continue
		}
		if err := store.Delete(ctx, k); err != nil {
			return fmt.Errorf("delete %s: %w", k, err)
		}
	}
	return nil
}
