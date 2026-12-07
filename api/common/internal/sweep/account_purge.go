package sweep

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/jackc/pgx/v5"
)

// KeptReferences are the foreign keys into account and designer_profile that
// have no delete rule on purpose: they hold the records kept after deletion
// (flows/auth.md §4). An account any of them points at is anonymised instead
// of deleted. A new reference without a delete rule fails the purge until it
// is listed here, and TestEveryReferenceToAnAccountHasADeleteRule fails first.
var KeptReferences = map[string]string{
	"request.customer_account_id":      "the order, kept as a transaction record",
	"request.designer_account_id":      "the order, kept as a transaction record",
	"request.designer_id":              "the order, kept as a transaction record",
	"payout.designer_id":               "the payout, kept as a transaction record",
	"thread_message.author_account_id": "the order's thread, pruned 30 days after the order closes",
}

// KeptCampaignReferences are the money records that point at ad_campaign with
// no delete rule: a campaign one of them names is kept, anonymised.
var KeptCampaignReferences = map[string]string{
	"ad_charge.campaign_id":    "the charge, kept as a transaction record",
	"ad_receipt.campaign_id":   "the receipt, kept as a transaction record",
	"ledger_entry.campaign_id": "the ledger line, kept as a transaction record",
}

// campaignHasMoney is true for a campaign (alias c) that a kept money record names.
const campaignHasMoney = `(EXISTS (SELECT 1 FROM ad_charge x WHERE x.campaign_id = c.id)
	OR EXISTS (SELECT 1 FROM ad_receipt x WHERE x.campaign_id = c.id)
	OR EXISTS (SELECT 1 FROM ledger_entry x WHERE x.campaign_id = c.id))`

// hasKeptRecords is true for an account (alias a) that an order or a paid
// campaign names; such an account is anonymised, never deleted.
const hasKeptRecords = `(EXISTS (SELECT 1 FROM request r WHERE r.customer_account_id = a.id OR r.designer_account_id = a.id)
	OR EXISTS (SELECT 1 FROM ad_campaign c WHERE c.account_id = a.id AND ` + campaignHasMoney + `))`

// soleWorkspaces are the workspaces whose only member is the account ($1).
const soleWorkspaces = `SELECT wm.workspace_id FROM workspace_member wm WHERE wm.account_id = $1
	AND NOT EXISTS (SELECT 1 FROM workspace_member o WHERE o.workspace_id = wm.workspace_id AND o.account_id <> $1)`

// purgeDueAccounts purges or anonymises every account due for it, each in its
// own transaction, so an account that cannot go holds back only itself. It
// returns the object keys of the captures that went.
func (s *Sweeper) purgeDueAccounts(ctx context.Context, counts map[string]int64) ([]string, error) {
	settled := settledDeletion + ` AND a.apple_refresh_ciphertext IS NULL`
	var due []string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		due, err = idList(ctx, tx, `SELECT a.id::text FROM account a WHERE `+settled+` ORDER BY a.id`)
		return err
	}); err != nil {
		return nil, err
	}
	counts["accounts_deleted"], counts["accounts_anonymized"], counts["accounts_failed"] = 0, 0, 0
	var keys []string
	var failed []error
	for _, id := range due {
		var k []string
		var outcome string
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			var err error
			k, outcome, err = s.purgeAccount(ctx, tx, id, settled)
			return err
		})
		if err != nil {
			slog.ErrorContext(ctx, "account purge failed", "step", "sweep", "account", id, "error", err)
			counts["accounts_failed"]++
			failed = append(failed, fmt.Errorf("purge account %s: %w", id, err))
			continue
		}
		keys = append(keys, k...)
		if outcome != "" {
			counts["accounts_"+outcome]++
		}
	}
	return keys, errors.Join(failed...)
}

// purgeAccount deletes one account that is due, or anonymises it when an
// order or a paid campaign names it (flows/auth.md §4). Both ways its vault,
// posts, stories, social activity, hosted events and personal workspace go,
// and the text of the messages it sent is erased. The outcome is "deleted",
// "anonymized", or "" when the account is no longer due. Notifications and
// report previews in other people's records that name it go too.
func (s *Sweeper) purgeAccount(ctx context.Context, tx pgx.Tx, id, settled string) ([]string, string, error) {
	var username string
	var designerID *string
	err := tx.QueryRow(ctx, `SELECT a.username, (SELECT d.id::text FROM designer_profile d WHERE d.account_id = a.id)
		FROM account a WHERE a.id = $1::uuid AND `+settled+` FOR UPDATE OF a`, id).Scan(&username, &designerID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, "", nil // signed in again, or money moved, since the list was read
	}
	if err != nil {
		return nil, "", err
	}
	designer := ""
	if designerID != nil {
		designer = *designerID
	}
	// A host whose account goes airs nothing: their open and scheduled streams end first.
	if err := s.Services.EndHostStreams(ctx, tx, id); err != nil {
		return nil, "", fmt.Errorf("end streams: %w", err)
	}
	keys, err := idList(ctx, tx, `SELECT ca.object_key FROM capture_asset ca
		LEFT JOIN measurement_session ms ON ms.id = ca.session_id LEFT JOIN customer c ON c.id = ms.customer_id
		WHERE c.account_id = $1::uuid OR ca.workspace_id IN (`+soleWorkspaces+`)`, id)
	if err != nil {
		return nil, "", err
	}
	steps := []struct {
		name, sql string
		args      []any
	}{
		{"messages", `UPDATE message SET body = NULL, media_id = NULL, reaction = NULL, shared_ref = NULL, deleted_at = now()
			WHERE sender_id = $1::uuid AND deleted_at IS NULL`, []any{id}},
		{"events", `DELETE FROM event WHERE created_by = $1::uuid OR host_id = $2::uuid`, []any{id, designerID}},
		{"notifications", `DELETE FROM notification WHERE actor->>'username' = $1`, []any{username}},
		// Reports others made stay as safety records, without the account's name or words.
		{"reports", `UPDATE report SET subject_preview = '{"text": ""}' WHERE subject_preview->>'author_username' = $1
			OR (subject_kind = 'account' AND subject_id = $2)`, []any{username, id}},
		{"workspaces", `DELETE FROM workspace WHERE id IN (` + soleWorkspaces + `)`, []any{id}},
	}
	for _, step := range steps {
		if _, err := tx.Exec(ctx, step.sql, step.args...); err != nil {
			return nil, "", fmt.Errorf("%s: %w", step.name, err)
		}
	}
	var kept bool
	if err := tx.QueryRow(ctx, `SELECT `+hasKeptRecords+` FROM account a WHERE a.id = $1::uuid`, id).Scan(&kept); err != nil {
		return nil, "", err
	}
	if !kept {
		if _, err := tx.Exec(ctx, `DELETE FROM account WHERE id = $1::uuid`, id); err != nil {
			return nil, "", err
		}
		return keys, "deleted", nil
	}
	if err := anonymise(ctx, tx, id, designer); err != nil {
		return nil, "", err
	}
	return keys, "anonymized", nil
}

// anonymise keeps the account, its designer profile and its paid campaigns as
// "Deleted user" rows the kept records point at, and removes everything else
// that names them: every row a foreign key ties to the account or the
// designer profile goes as a deletion would take it, read from the catalogue
// so a new table can't be missed.
func anonymise(ctx context.Context, tx pgx.Tx, accountID, designerID string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM ad_campaign c WHERE c.account_id = $1::uuid AND NOT `+campaignHasMoney, accountID); err != nil {
		return fmt.Errorf("unpaid campaigns: %w", err)
	}
	if _, err := tx.Exec(ctx, `DELETE FROM ad_creative WHERE campaign_id IN (SELECT id FROM ad_campaign WHERE account_id = $1::uuid)`, accountID); err != nil {
		return fmt.Errorf("creatives: %w", err)
	}
	if _, err := tx.Exec(ctx, `UPDATE ad_campaign SET name = 'Deleted campaign', audience = '{"kind": "everyone"}', idempotency_key = NULL
		WHERE account_id = $1::uuid`, accountID); err != nil {
		return fmt.Errorf("paid campaigns: %w", err)
	}
	refs, err := accountReferences(ctx, tx)
	if err != nil {
		return err
	}
	for _, ref := range refs {
		owner := accountID
		if ref.parent == "designer_profile" {
			owner = designerID
		}
		if owner == "" || ref.child == "designer_profile" || ref.child == "ad_campaign" {
			continue // no designer profile, or a row anonymised in place
		}
		table, column := pgx.Identifier{ref.child}.Sanitize(), pgx.Identifier{ref.column}.Sanitize()
		var sql string
		switch {
		case KeptReferences[ref.key()] != "":
			continue
		case ref.action == 'c':
			sql = `DELETE FROM ` + table + ` WHERE ` + column + ` = $1::uuid`
		case ref.action == 'n':
			sql = `UPDATE ` + table + ` SET ` + column + ` = NULL WHERE ` + column + ` = $1::uuid`
		default:
			return fmt.Errorf("%s references %s with no delete rule and is not a kept record", ref.key(), ref.parent)
		}
		if _, err := tx.Exec(ctx, sql, owner); err != nil {
			return fmt.Errorf("%s: %w", ref.key(), err)
		}
	}
	if designerID != "" {
		if _, err := tx.Exec(ctx, `UPDATE designer_profile SET display_name = 'Deleted user', bio = '', kyc_reason = NULL,
				recipient_code = NULL, bank_code = NULL, bank_name = NULL, account_last4 = NULL, account_name = NULL, payout_attempt_id = NULL
			WHERE id = $1::uuid`, designerID); err != nil {
			return fmt.Errorf("designer profile: %w", err)
		}
	}
	_, err = tx.Exec(ctx, `UPDATE account a SET email = 'deleted+' || a.id || '@invalid', google_sub = 'deleted:' || a.id,
			apple_sub = NULL, apple_refresh_ciphertext = NULL,
			username = 'deleted_' || substr(replace(a.id::text, '-', ''), 1, 12), display_name = 'Deleted user',
			avatar_url = NULL, profile_location = NULL, bio = '', deletion_state = 'active', suspended_at = coalesce(suspended_at, now())
		WHERE a.id = $1::uuid`, accountID)
	return err
}

// AccountReference is one foreign key into account or designer_profile.
type AccountReference struct {
	child, column, parent string
	action                byte // pg_constraint.confdeltype: c cascade, n set null, a no action, r restrict, d set default
}

func (r AccountReference) key() string { return r.child + "." + r.column }

// Key is the reference as table.column.
func (r AccountReference) Key() string { return r.key() }

// Parent is the table referenced: account or designer_profile.
func (r AccountReference) Parent() string { return r.parent }

// Action is the reference's delete rule as pg_constraint.confdeltype spells it.
func (r AccountReference) Action() byte { return r.action }

// accountReferences reads every foreign key into account and designer_profile
// from the catalogue. A key over more than one column is refused.
func accountReferences(ctx context.Context, tx pgx.Tx) ([]AccountReference, error) {
	rows, err := tx.Query(ctx, `SELECT ch.relname, a.attname, pa.relname, c.confdeltype::text, cardinality(c.conkey)
		FROM pg_constraint c
		JOIN pg_class ch ON ch.oid = c.conrelid JOIN pg_class pa ON pa.oid = c.confrelid
		JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
		WHERE c.contype = 'f' AND c.confrelid IN ('account'::regclass, 'designer_profile'::regclass)
		ORDER BY ch.relname, a.attname`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []AccountReference
	for rows.Next() {
		var r AccountReference
		var action string
		var columns int
		if err := rows.Scan(&r.child, &r.column, &r.parent, &action, &columns); err != nil {
			return nil, err
		}
		if columns != 1 {
			return nil, fmt.Errorf("%s references %s over %d columns, which the purge can't follow", r.child, r.parent, columns)
		}
		r.action = action[0]
		out = append(out, r)
	}
	return out, rows.Err()
}

// AccountReferences is accountReferences for the tests.
func AccountReferences(ctx context.Context, tx pgx.Tx) ([]AccountReference, error) {
	return accountReferences(ctx, tx)
}
