package sweep

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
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
	"report.actioned_by":               "the staff member who acted on a report, kept as a safety record",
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

// hasKeptRecords is true for an account (alias a) that an order, a paid
// campaign or a staff action on a report names; such an account is
// anonymised, never deleted, so the record keeps who acted.
const hasKeptRecords = `(EXISTS (SELECT 1 FROM request r WHERE r.customer_account_id = a.id OR r.designer_account_id = a.id)
	OR EXISTS (SELECT 1 FROM ad_campaign c WHERE c.account_id = a.id AND ` + campaignHasMoney + `)
	OR EXISTS (SELECT 1 FROM report r WHERE r.actioned_by = a.id))`

// aboutAccount is true for a report (alias r) someone else made about the
// account (alias a): its subject is the account or belongs to it, or is an
// event it made or its designer profile hosts; a report from before 0069 that
// no subject ties to an account matches on the username. The purge marks each
// one subject_erased and never waits for it.
const aboutAccount = `r.reporter_id IS DISTINCT FROM a.id AND (r.subject_account_id = a.id
	OR (r.subject_kind = 'account' AND r.subject_id = a.id::text)
	OR (r.subject_kind = 'event' AND r.subject_id IN (SELECT e.id::text FROM event e LEFT JOIN designer_profile d ON d.id = e.host_id
		WHERE e.created_by = a.id OR d.account_id = a.id OR e.organiser_id = a.id))
	OR (r.subject_account_id IS NULL AND lower(r.subject_preview->>'author_username') = lower(a.username)))`

// soleWorkspaces are the workspaces whose only member is the account ($1).
const soleWorkspaces = `SELECT wm.workspace_id FROM workspace_member wm WHERE wm.account_id = $1
	AND NOT EXISTS (SELECT 1 FROM workspace_member o WHERE o.workspace_id = wm.workspace_id AND o.account_id <> $1)`

// ownedObjects lists every stored file the account ($1) or its designer
// profile ($2) owns, read before the rows that point at them go: capture
// photos and exports of its vault and of the client book entries its share made, its posts' images, posters and Reel
// sources, its stories, every upload it made (message photos, event, live and
// ad covers, unposted composer files), its live recordings, the copies the
// upload gate held for its appeal, an avatar kept in the store, its own Try On
// pictures and every shopper's pictures of its posts.
const ownedObjects = `SELECT ca.object_key FROM capture_asset ca
		LEFT JOIN measurement_session ms ON ms.id = ca.session_id LEFT JOIN customer c ON c.id = ms.customer_id
		WHERE c.account_id = $1::uuid OR c.source_account_id = $1::uuid OR ca.workspace_id IN (` + soleWorkspaces + `)
	UNION SELECT t.object_key FROM training_item t WHERE t.account_id = $1::uuid
	UNION SELECT se.object_key FROM session_export se
		LEFT JOIN measurement_session ms ON ms.id = se.session_id LEFT JOIN customer c ON c.id = ms.customer_id
		WHERE c.account_id = $1::uuid OR c.source_account_id = $1::uuid OR se.workspace_id IN (` + soleWorkspaces + `)
	UNION SELECT k FROM post_media m JOIN post p ON p.id = m.post_id, unnest(ARRAY[m.object_key, m.poster_object_key]) k
		WHERE p.designer_id = $2::uuid AND k IS NOT NULL
	UNION SELECT k FROM post_garment3d g JOIN post p ON p.id = g.post_id, unnest(ARRAY[g.glb_key, g.preview_key]) k
		WHERE p.designer_id = $2::uuid AND g.source = 'post' AND k IS NOT NULL
	UNION SELECT k FROM designer_garment_sketch s, unnest(ARRAY[s.image_key, s.glb_key, s.preview_key]) k WHERE s.designer_id = $2::uuid AND k IS NOT NULL
	UNION SELECT f.glb_key FROM garment_fit f WHERE f.account_id = $1::uuid
	UNION SELECT r.image_key FROM try_on_render r WHERE r.account_id = $1::uuid AND r.image_key IS NOT NULL
	UNION SELECT r.image_key FROM try_on_render r JOIN post p ON p.id = r.post_id
		WHERE p.designer_id = $2::uuid AND r.image_key IS NOT NULL
	UNION SELECT j.source_object_key FROM media_job j
		WHERE (j.owner_id = $1::uuid OR j.post_id IN (SELECT id FROM post WHERE designer_id = $2::uuid)) AND j.source_deleted_at IS NULL
	UNION SELECT k FROM story_item s, unnest(ARRAY[s.object_key, s.poster_object_key]) k WHERE s.author_id = $1::uuid AND k IS NOT NULL
	UNION SELECT k FROM media m, unnest(ARRAY[m.object_key, m.poster_object_key]) k WHERE m.account_id = $1::uuid AND k IS NOT NULL
	UNION SELECT l.recording_object_key FROM live_stream l WHERE (l.host_id = $2::uuid OR l.organiser_id = $1::uuid) AND l.recording_object_key IS NOT NULL
	UNION SELECT i->>'key' FROM upload_moderation u, jsonb_array_elements(CASE jsonb_typeof(u.appeal_images) WHEN 'array' THEN u.appeal_images ELSE '[]' END) i
		WHERE u.account_id = $1::uuid AND i->>'key' IS NOT NULL
	UNION SELECT a.avatar_url FROM account a WHERE a.id = $1::uuid AND a.avatar_url NOT LIKE '%://%'`

// reelLadder is the folder a Reel's transcoded files sit in, as the
// transcoder is told to write it (service.transcodeOutputsOwned).
func reelLadder(store storage.Store, postID string) string {
	return fmt.Sprintf("%s/media/video/%s/", store.Prefix(), postID)
}

// AnonymousAccount is what each column of a kept account row becomes; the
// columns KeptAccountColumns names stay. Neither says who the person was, and
// the suspension that refuses every sign-in carries the account's own date.
var AnonymousAccount = map[string]string{
	"email":                      `'deleted+' || a.id || '@invalid'`,
	"google_sub":                 `'deleted:' || a.id`,
	"apple_sub":                  `NULL`,
	"phone":                      `NULL`,
	"apple_refresh_ciphertext":   `NULL`,
	"username":                   `'deleted_' || substr(replace(a.id::text, '-', ''), 1, 12)`,
	"username_changed_at":        `NULL`,
	"display_name":               `'Deleted user'`,
	"avatar_url":                 `NULL`,
	"profile_location":           `NULL`,
	"bio":                        `''`,
	"deletion_state":             `'active'`,
	"deletion_requested_at":      `NULL`,
	"is_staff":                   `false`,
	"suspended_at":               `a.created_at`,
	"notification_prefs":         `DEFAULT`,
	"privacy_prefs":              `DEFAULT`,
	"body_choice":                `NULL`,
	"body_step_skipped_at":       `NULL`,
	"language":                   `NULL`,
	"measurement_unit":           `NULL`,
	"is_private":                 `DEFAULT`,
	"age_band":                   `NULL`,
	"age_checked_at":             `NULL`,
	"messaging_restricted_until": `NULL`,
	"live_suspended_until":       `NULL`,
	"seed_set":                   `NULL`,
	"review_account":             `false`,
	"parent_consent_state":       `NULL`,
	"try_on_photo_consent":       `DEFAULT`,
	"try_on_photo_consent_at":    `NULL`,
	"session_epoch":              `a.session_epoch + 1`,
}

// KeptAccountColumns stay on a kept account row, with why.
var KeptAccountColumns = map[string]string{
	"id":         "the key the kept records point at",
	"created_at": "the date the account was made",
}

// AnonymousDesigner is what each column of a kept designer profile becomes;
// its date becomes the account's, so the profile keeps no date of its own.
var AnonymousDesigner = map[string]string{
	"created_at":               `(SELECT a.created_at FROM account a WHERE a.id = designer_profile.account_id)`,
	"display_name":             `'Deleted user'`,
	"bio":                      `''`,
	"verified":                 `false`,
	"kyc_state":                `'none'`,
	"kyc_reason":               `NULL`,
	"recipient_code":           `NULL`,
	"bank_code":                `NULL`,
	"bank_name":                `NULL`,
	"account_last4":            `NULL`,
	"account_name":             `NULL`,
	"payout_attempt_id":        `NULL`,
	"payout_attempt_bank_code": `NULL`,
	"payout_attempt_bank_name": `NULL`,
	"payout_attempt_last4":     `NULL`,
	"payout_attempt_reason":    `NULL`,
	"stripe_account_id":        `NULL`,
	"stripe_state":             `'none'`,
	"stripe_due":               `'{}'`,
	"ship_from":                `NULL`,
}

// KeptDesignerColumns stay on a kept designer profile, with why.
var KeptDesignerColumns = map[string]string{
	"id":         "the key the kept orders and payouts point at",
	"account_id": "the kept account it belongs to",
	"kind":       "designer or organiser: what the profile is, not who it is",
}

// AnonymousOrder is what each column of an order the deleted account placed
// becomes: the recipient, phone and address, the whole measurement copy (its
// values, method and date), the notes, the tracking number and the dispute's
// words go; the country it was sent to stays beside the amounts and dates,
// for the tax record.
var AnonymousOrder = map[string]string{
	"delivery":       `jsonb_build_object('recipient_name', 'Deleted user', 'phone', '', 'line1', '', 'city', '', 'state', '', 'country', coalesce(delivery->>'country', ''))`,
	"snapshot":       `'{"measurements": []}'`,
	"notes":          `''`,
	"tracking":       `NULL`,
	"dispute_detail": `NULL`,
}

// KeptOrderColumns stay on an order the deleted account placed, with why.
var KeptOrderColumns = map[string]string{
	"id":                   "the key the payment, payout and ledger point at",
	"order_number":         "the number on the transaction record",
	"post_id":              "the look bought, cleared when its post goes",
	"fabric":               "the fabric picked from the designer's list, part of what was bought",
	"colour":               "the colour picked from the designer's list, part of what was bought",
	"post_caption":         "the designer's description of what was bought",
	"post_thumb_key":       "the designer's picture of what was bought",
	"customer_account_id":  "the kept, anonymous account",
	"designer_id":          "the designer who sold it",
	"designer_account_id":  "the designer who sold it",
	"status":               "how the order ended",
	"budget_cents":         "an amount on the record",
	"quote_cents":          "an amount on the record",
	"refund_cents":         "an amount on the record",
	"currency":             "an amount on the record",
	"due_at":               "a date on the record",
	"target_date":          "a date on the record",
	"decline_reason":       "the designer's words, not the customer's",
	"dispute_reason":       "a reason from a fixed list",
	"snapshot_id":          "an id with no values",
	"quoted_at":            "a date on the record",
	"shipped_at":           "a date on the record",
	"carrier_delivered_at": "a date on the record",
	"terminal_at":          "a date on the record",
	"created_at":           "a date on the record",
}

// setList is the SET clause of columns, in name order.
func setList(columns map[string]string) string {
	names := make([]string, 0, len(columns))
	for c := range columns {
		names = append(names, c)
	}
	sort.Strings(names)
	parts := make([]string, len(names))
	for i, c := range names {
		parts[i] = pgx.Identifier{c}.Sanitize() + " = " + columns[c]
	}
	return strings.Join(parts, ", ")
}

// purgeDueAccounts purges or anonymises every account due for it, each in its
// own transaction, so an account that cannot go holds back only itself. It
// returns the object keys of the files that went with them. Once Budget has
// passed since started it starts no more accounts; they stay due for the next run.
func (s *Sweeper) purgeDueAccounts(ctx context.Context, counts map[string]int64, started time.Time) ([]string, error) {
	settled := settledDeletion + ` AND a.apple_refresh_ciphertext IS NULL
		AND NOT EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = a.id AND d.stripe_account_id IS NOT NULL)`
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
	counts["accounts_deferred"] = 0
	for i, id := range due {
		if s.overBudget(started) {
			counts["accounts_deferred"] = int64(len(due) - i)
			break
		}
		var k, ladders []string
		var outcome string
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			var err error
			k, ladders, outcome, err = s.purgeAccount(ctx, tx, id, settled)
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
		for _, prefix := range ladders {
			objects, err := s.Store.List(ctx, prefix)
			if err != nil {
				failed = append(failed, fmt.Errorf("list the folder files of account %s: %w", id, err))
				continue
			}
			for _, o := range objects {
				keys = append(keys, o.Key)
			}
		}
	}
	return keys, errors.Join(failed...)
}

// overBudget reports whether a retention run that began at started has used
// its Budget.
func (s *Sweeper) overBudget(started time.Time) bool {
	return s.Budget > 0 && time.Since(started) > s.Budget
}

// purgeAccount deletes one account that is due, or anonymises it when an
// order, a paid campaign or a staff action on a report names it (flows/auth.md
// §4). Both ways its vault, posts, stories, uploads, social activity, hosted
// events and personal workspace go with their files, and the text of the
// messages it sent is erased. A report about it never holds it back: the
// report keeps its preview, and its subject's evidence hold keeps its copies,
// for at most 30 days from the report, and the preview goes sooner once the
// report is closed and no hold is left (ScrubErasedReports, the evidence
// expiry). A hold made for a report the account filed passes to
// another report on the same subject, or goes with its copies when there is
// none. Notifications naming it as their actor go by their foreign key. It
// returns the files to delete once the transaction commits, the Reel folders
// to empty, and the outcome: "deleted", "anonymized", or "" when the account
// is no longer due.
func (s *Sweeper) purgeAccount(ctx context.Context, tx pgx.Tx, id, settled string) (keys, ladders []string, outcome string, err error) {
	repository.TouchAuth(tx, id)
	var designerID *string
	err = tx.QueryRow(ctx, `SELECT (SELECT d.id::text FROM designer_profile d WHERE d.account_id = a.id)
		FROM account a WHERE a.id = $1::uuid AND `+settled+` FOR UPDATE OF a`, id).Scan(&designerID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil, "", nil // signed in again, or money moved, since the list was read
	}
	if err != nil {
		return nil, nil, "", err
	}
	designer := ""
	if designerID != nil {
		designer = *designerID
	}
	// A host whose account goes airs nothing: their open and scheduled streams end first.
	if err := s.Services.EndHostStreams(ctx, tx, id); err != nil {
		return nil, nil, "", fmt.Errorf("end streams: %w", err)
	}
	if keys, err = idList(ctx, tx, ownedObjects, id, designerID); err != nil {
		return nil, nil, "", fmt.Errorf("files: %w", err)
	}
	reels, err := idList(ctx, tx, `SELECT DISTINCT m.post_id::text FROM post_media m JOIN post p ON p.id = m.post_id
		WHERE p.designer_id = $1::uuid AND m.hls_prefix IS NOT NULL`, designerID)
	if err != nil {
		return nil, nil, "", fmt.Errorf("reels: %w", err)
	}
	for _, post := range reels {
		ladders = append(ladders, reelLadder(s.Store, post))
	}
	customers, err := idList(ctx, tx, `SELECT id::text FROM customer WHERE account_id = $1::uuid`, id)
	if err != nil {
		return nil, nil, "", fmt.Errorf("customers: %w", err)
	}
	for _, c := range customers {
		ladders = append(ladders, service.BodyPrefix(s.Store, c))
	}
	// The account's whole Try On folder: its pictures are rows above, but the photographed stand-ins of its body (made for a shopper with no photo),
	// and any picture whose row is already gone, have none.
	ladders = append(ladders, s.Store.Prefix()+"/media/tryon-render/"+id+"/")
	steps := []struct {
		name, sql string
		args      []any
	}{
		{"message photos", `DELETE FROM message_attachment WHERE message_id IN (SELECT id FROM message WHERE sender_id = $1::uuid)`, []any{id}},
		{"messages", `UPDATE message SET body = NULL, media_id = NULL, reaction = NULL, shared_ref = NULL, deleted_at = now()
			WHERE sender_id = $1::uuid AND deleted_at IS NULL`, []any{id}},
		// Reports others made about it are marked before what they name goes; ScrubErasedReports
		// blanks each 30 days after the report, or once it is closed and no evidence is held.
		{"reports", `UPDATE report r SET subject_erased = true FROM account a WHERE a.id = $1::uuid AND ` + aboutAccount, []any{id}},
		// A hold made for a report the account filed is the evidence of any other report on the subject.
		{"evidence", `UPDATE evidence_hold h SET report_id = (SELECT o.id FROM report o
				WHERE o.subject_kind = h.subject_kind AND o.subject_id = h.subject_id AND o.reporter_id IS DISTINCT FROM $1::uuid
				ORDER BY o.created_at, o.id LIMIT 1)
			WHERE h.report_id IN (SELECT r.id FROM report r WHERE r.reporter_id = $1::uuid)
				AND EXISTS (SELECT 1 FROM report o WHERE o.subject_kind = h.subject_kind AND o.subject_id = h.subject_id
					AND o.reporter_id IS DISTINCT FROM $1::uuid)`, []any{id}},
		{"events", `DELETE FROM event x WHERE x.created_by = $1::uuid OR x.host_id = $2::uuid`, []any{id, designerID}},
		{"workspaces", `DELETE FROM workspace WHERE id IN (` + soleWorkspaces + `)`, []any{id}},
	}
	for _, step := range steps {
		if _, err := tx.Exec(ctx, step.sql, step.args...); err != nil {
			return nil, nil, "", fmt.Errorf("%s: %w", step.name, err)
		}
	}
	// The holds left on reports the account filed go with those reports, and their copies with them.
	held, err := idList(ctx, tx, `WITH gone AS (DELETE FROM evidence_hold h USING report r WHERE r.id = h.report_id AND r.reporter_id = $1::uuid
		RETURNING h.object_keys) SELECT k FROM gone, unnest(gone.object_keys) k`, id)
	if err != nil {
		return nil, nil, "", fmt.Errorf("evidence of its reports: %w", err)
	}
	keys = append(keys, held...)
	if _, err := repository.ScrubErasedReports(ctx, tx); err != nil {
		return nil, nil, "", fmt.Errorf("report previews: %w", err)
	}
	var kept bool
	if err := tx.QueryRow(ctx, `SELECT `+hasKeptRecords+` FROM account a WHERE a.id = $1::uuid`, id).Scan(&kept); err != nil {
		return nil, nil, "", err
	}
	if !kept {
		if _, err := tx.Exec(ctx, `DELETE FROM account WHERE id = $1::uuid`, id); err != nil {
			return nil, nil, "", err
		}
		return keys, ladders, "deleted", nil
	}
	if err := anonymise(ctx, tx, id, designer); err != nil {
		return nil, nil, "", err
	}
	return keys, ladders, "anonymized", nil
}

// anonymise keeps the account, its designer profile and its paid campaigns as
// "Deleted user" rows the kept records point at, and removes everything else
// that names them: every row a foreign key ties to the account or the
// designer profile goes as a deletion would take it, read from the catalogue
// so a new table can't be missed, and the orders it placed lose the
// recipient, address, measurements and words AnonymousOrder names.
func anonymise(ctx context.Context, tx pgx.Tx, accountID, designerID string) error {
	repository.TouchAuth(tx, accountID)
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
		if _, err := tx.Exec(ctx, `UPDATE designer_profile SET `+setList(AnonymousDesigner)+` WHERE id = $1::uuid`, designerID); err != nil {
			return fmt.Errorf("designer profile: %w", err)
		}
	}
	if _, err := tx.Exec(ctx, `UPDATE request SET `+setList(AnonymousOrder)+` WHERE customer_account_id = $1::uuid`, accountID); err != nil {
		return fmt.Errorf("orders placed: %w", err)
	}
	// A kept order's shipment held the same address, the carrier's tracking and the designer's pickup address.
	const goneAddress = `jsonb_build_object('name', 'Deleted user', 'phone', '', 'line1', '', 'city', '', 'state', '', 'postal_code', '', 'country', coalesce(%s->>'country', ''))`
	if _, err := tx.Exec(ctx, `UPDATE shipment SET ship_to = `+fmt.Sprintf(goneAddress, "ship_to")+`, tracking_number = NULL, carrier_ref = NULL, label_url = NULL
		WHERE request_id IN (SELECT id FROM request WHERE customer_account_id = $1::uuid)`, accountID); err != nil {
		return fmt.Errorf("shipments to the account: %w", err)
	}
	if _, err := tx.Exec(ctx, `DELETE FROM shipment_event WHERE request_id IN (SELECT id FROM request WHERE customer_account_id = $1::uuid)`, accountID); err != nil {
		return fmt.Errorf("shipment events: %w", err)
	}
	if _, err := tx.Exec(ctx, `DELETE FROM shipment_label_intent WHERE request_id IN
		(SELECT id FROM request WHERE customer_account_id = $1::uuid OR designer_account_id = $1::uuid)`, accountID); err != nil {
		return fmt.Errorf("label intents: %w", err)
	}
	if _, err := tx.Exec(ctx, `UPDATE shipment SET ship_from = `+fmt.Sprintf(goneAddress, "ship_from")+`
		WHERE request_id IN (SELECT id FROM request WHERE designer_account_id = $1::uuid)`, accountID); err != nil {
		return fmt.Errorf("shipments from the account: %w", err)
	}
	_, err = tx.Exec(ctx, `UPDATE account a SET `+setList(AnonymousAccount)+` WHERE a.id = $1::uuid`, accountID)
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
