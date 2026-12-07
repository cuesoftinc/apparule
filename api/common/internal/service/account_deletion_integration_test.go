package service_test

import (
	"context"
	"fmt"
	"sort"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// deleteAndAge asks for the deletion of each account and moves it past the grace.
func (e *signinEnv) deleteAndAge(t *testing.T, people ...*service.Principal) {
	t.Helper()
	for _, p := range people {
		if _, err := e.s.DeleteAccount(context.Background(), p); err != nil {
			t.Fatalf("delete %s: %v", p.AccountID, err)
		}
		e.backdate(t, p.AccountID)
	}
}

func (e *signinEnv) one(t *testing.T, sql string, args ...any) (n int64) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&n) })
	return n
}

func (e *signinEnv) text(t *testing.T, sql string, args ...any) (s string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&s) })
	return s
}

// leftovers counts, per foreign key into account or designer_profile, the
// rows that still point at the account or its designer profile.
func (e *signinEnv) leftovers(t *testing.T, accountID, designerID string) map[string]int64 {
	t.Helper()
	out := map[string]int64{}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		refs, err := sweep.AccountReferences(ctx, tx)
		if err != nil {
			return err
		}
		for _, ref := range refs {
			table, column, _ := strings.Cut(ref.Key(), ".")
			owner := accountID
			if ref.Parent() == "designer_profile" {
				owner = designerID
			}
			if owner == "" {
				continue
			}
			var n int64
			sql := `SELECT count(*) FROM ` + pgx.Identifier{table}.Sanitize() + ` WHERE ` + pgx.Identifier{column}.Sanitize() + ` = $1::uuid`
			if err := tx.QueryRow(ctx, sql, owner).Scan(&n); err != nil {
				return err
			}
			if n > 0 {
				out[ref.Key()] = n
			}
		}
		return nil
	})
	return out
}

// keysOf lists a leftovers map as "table.column" names, sorted.
func keysOf(m map[string]int64) string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return strings.Join(keys, ",")
}

// A designer who bought a boost and has no orders is deleted like anyone
// else: the purge finishes, the account and the campaign become anonymous
// rows, and the charge, receipt and ledger lines read back unchanged.
func TestDeletingADesignerWhoBoughtABoostKeepsTheLedgerAndFinishes(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	campaign := a.running(t, d, campaignBody(a.post(t, d, "A boosted look"), nil))
	draft := a.create(t, d, campaignBody(a.post(t, d, "A look never paid for"), nil))
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET bio = 'Tailor in town' WHERE id = $1`, d.AccountID)
		if err == nil {
			_, err = tx.Exec(ctx, `UPDATE designer_profile SET bio = 'Gowns', bank_name = 'A Bank', bank_code = '058',
				account_last4 = '1234', account_name = 'Ada Obi', recipient_code = 'RCP_1' WHERE id = $1`, *d.DesignerID)
		}
		return err
	})
	plain := a.viewer(t)
	ledger := func() string {
		return a.text(t, `SELECT coalesce(string_agg(account || ':' || amount || ':' || currency, ',' ORDER BY account, amount), '')
			FROM ledger_entry WHERE campaign_id = $1`, campaign)
	}
	before := ledger()
	charges := a.one(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, campaign)
	receipts := a.one(t, `SELECT count(*) FROM ad_receipt WHERE campaign_id = $1`, campaign)
	if before == "" || charges == 0 {
		t.Fatalf("the boost made no money records: ledger %q, %d charges", before, charges)
	}

	a.deleteAndAge(t, d, plain)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}

	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, plain.AccountID); n != 0 {
		t.Fatal("the other account due in the same run was not deleted")
	}
	if got := ledger(); got != before {
		t.Fatalf("ledger lines changed: %q, want %q", got, before)
	}
	if n := a.one(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, campaign); n != charges {
		t.Fatalf("%d charges, want %d", n, charges)
	}
	if n := a.one(t, `SELECT count(*) FROM ad_receipt WHERE campaign_id = $1`, campaign); n != receipts {
		t.Fatalf("%d receipts, want %d", n, receipts)
	}
	if n := a.one(t, `SELECT count(*) FROM (SELECT outcome_id FROM ledger_entry WHERE campaign_id = $1 GROUP BY outcome_id HAVING sum(amount) <> 0) x`, campaign); n != 0 {
		t.Fatalf("%d ledger outcomes no longer sum to zero", n)
	}
	row := a.text(t, `SELECT a.email || '|' || a.display_name || '|' || a.bio || '|' || (a.suspended_at IS NOT NULL) || '|' ||
			d.display_name || '|' || d.bio || '|' || coalesce(d.bank_name, '-') || coalesce(d.bank_code, '-') || coalesce(d.account_last4, '-') ||
			coalesce(d.account_name, '-') || coalesce(d.recipient_code, '-') || '|' || c.name
		FROM account a JOIN designer_profile d ON d.account_id = a.id JOIN ad_campaign c ON c.account_id = a.id WHERE a.id = $1`, d.AccountID)
	want := "deleted+" + d.AccountID + "@invalid|Deleted user||true|Deleted user||-----|Deleted campaign"
	if row != want {
		t.Fatalf("kept rows = %q, want %q", row, want)
	}
	// Only the anonymised rows the kept money records point at still name them.
	if left := keysOf(a.leftovers(t, d.AccountID, *d.DesignerID)); left != "ad_campaign.account_id,ad_campaign.designer_id,designer_profile.account_id" {
		t.Fatalf("rows still naming the deleted designer: %s", left)
	}
	if n := a.one(t, `SELECT count(*) FROM ad_campaign WHERE id = $1`, draft); n != 0 {
		t.Fatal("the unpaid campaign was kept")
	}
	if n := a.one(t, `SELECT count(*) FROM ad_creative WHERE campaign_id = $1`, campaign); n != 0 {
		t.Fatal("the campaign's creative survived")
	}
}

// An account with orders loses everything a deletion takes, and only the
// order records and the anonymous rows they point at stay.
func TestDeletingAnAccountWithOrdersLeavesOnlyTheOrderRecords(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	ada := a.viewer(t)
	a.withOrder(t, ada.AccountID, "delivered")
	designer := a.text(t, `SELECT designer_account_id::text FROM request WHERE customer_account_id = $1`, ada.AccountID)
	designerProfile := a.text(t, `SELECT designer_id::text FROM request WHERE customer_account_id = $1`, ada.AccountID)
	friend := a.viewer(t)
	var post, conv, ev string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, style_tags, turnaround_days) VALUES ($1, 'A gown', '{}', 14) RETURNING id`,
			designerProfile).Scan(&post); err != nil {
			return err
		}
		for _, q := range []struct {
			sql  string
			args []any
		}{
			{`INSERT INTO follow (follower_id, designer_id) VALUES ($1, $2)`, []any{ada.AccountID, designerProfile}},
			{`INSERT INTO post_like (post_id, account_id) VALUES ($1, $2)`, []any{post, ada.AccountID}},
			{`INSERT INTO post_save (post_id, account_id) VALUES ($1, $2)`, []any{post, ada.AccountID}},
			{`INSERT INTO repost (post_id, account_id) VALUES ($1, $2)`, []any{post, ada.AccountID}},
			{`INSERT INTO comment (post_id, author_id, body) VALUES ($1, $2, 'Lovely')`, []any{post, ada.AccountID}},
			{`INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, []any{ada.AccountID, friend.AccountID}},
			{`UPDATE account SET bio = 'Ada from town', profile_location = '{"city": "Lagos"}' WHERE id = $1`, []any{ada.AccountID}},
		} {
			if _, err := tx.Exec(ctx, q.sql, q.args...); err != nil {
				return fmt.Errorf("%s: %w", q.sql, err)
			}
		}
		if err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, created_by, direct_key) VALUES ('direct', $1, $2) RETURNING id`,
			ada.AccountID, ada.AccountID+":"+friend.AccountID).Scan(&conv); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id) VALUES ($1, $2), ($1, $3)`, conv, ada.AccountID, friend.AccountID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'My address is 1 Long Road')`, conv, ada.AccountID); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `INSERT INTO event (created_by, kind, title, starts_at, ends_at, timezone, online, status)
			VALUES ($1, 'popup', 'Ada''s pop-up', now() + interval '1 day', now() + interval '2 days', 'UTC', true, 'published') RETURNING id`, ada.AccountID).Scan(&ev); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO event_rsvp (event_id, account_id, state) VALUES ($1, $2, 'going')`, ev, friend.AccountID); err != nil {
			return err
		}
		username := ""
		if err := tx.QueryRow(ctx, `SELECT username FROM account WHERE id = $1`, ada.AccountID).Scan(&username); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO notification (account_id, kind, payload_ref, text, actor) VALUES ($1, 'like', $2, 'liked your post', $3)`,
			friend.AccountID, post, fmt.Sprintf(`{"username": %q}`, username)); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason) VALUES ($1, 'comment', $2, $3, 'spam')`,
			friend.AccountID, post, fmt.Sprintf(`{"text": "Lovely", "author_username": %q}`, username))
		return err
	})

	a.deleteAndAge(t, ada)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}

	if left := keysOf(a.leftovers(t, ada.AccountID, "")); left != "request.customer_account_id" {
		t.Fatalf("rows still naming the deleted account: %s (only the order may)", left)
	}
	if got := a.text(t, `SELECT display_name || '|' || bio || '|' || (profile_location IS NULL) FROM account WHERE id = $1`, ada.AccountID); got != "Deleted user||true" {
		t.Fatalf("anonymised account = %q", got)
	}
	if got := a.text(t, `SELECT (body IS NULL) || '|' || (deleted_at IS NOT NULL) || '|' || (sender_id IS NULL) FROM message WHERE conversation_id = $1`, conv); got != "true|true|true" {
		t.Fatalf("the sent message = %q, want its text erased", got)
	}
	if n := a.one(t, `SELECT count(*) FROM event WHERE id = $1`, ev); n != 0 {
		t.Fatal("the hosted event survived")
	}
	if n := a.one(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'like'`, friend.AccountID); n != 0 {
		t.Fatal("a notification naming the deleted account survived in another inbox")
	}
	if got := a.text(t, `SELECT subject_preview::text FROM report WHERE reporter_id = $1`, friend.AccountID); got != `{"text": ""}` {
		t.Fatalf("the report about the deleted account still names it: %s", got)
	}
	if n := a.one(t, `SELECT count(*) FROM workspace w WHERE NOT EXISTS (SELECT 1 FROM workspace_member m WHERE m.workspace_id = w.id)`); n != 0 {
		t.Fatalf("%d personal workspaces left with no member", n)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, designer); n != 1 {
		t.Fatal("the designer on the order was touched")
	}
}

// A staff account that actioned a report and entered a fashion week can be
// deleted; the report and the week stay.
func TestDeletingAStaffAccountKeepsTheRecordsItActioned(t *testing.T) {
	e := signinSetup(t)
	staff := e.signIn(t, "g-staff", "staff@example.com")
	reporter := e.signIn(t, "g-reporter", "reporter@example.com")
	var report, week string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, status, action, actioned_by, actioned_at)
			VALUES ($1::uuid, 'account', $1::text, '{}', 'spam', 'actioned', 'dismiss', $2, now()) RETURNING id`, reporter.AccountID, staff.AccountID).Scan(&report); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO fashion_week (slug, name, city, country, starts_on, ends_on, source_url, created_by)
			VALUES ('town-fw', 'Town Fashion Week', 'Town', 'NG', current_date, current_date + 3, 'https://example.com', $1) RETURNING id`, staff.AccountID).Scan(&week)
	})
	e.deleteAndAge(t, staff)
	if err := e.sweeper().Retention(context.Background()); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := e.one(t, `SELECT count(*) FROM account WHERE id = $1`, staff.AccountID); n != 0 {
		t.Fatal("the staff account was not deleted")
	}
	if n := e.one(t, `SELECT count(*) FROM report WHERE id = $1 AND actioned_by IS NULL`, report); n != 1 {
		t.Fatal("the actioned report did not stay")
	}
	if n := e.one(t, `SELECT count(*) FROM fashion_week WHERE id = $1 AND created_by IS NULL`, week); n != 1 {
		t.Fatal("the fashion week did not stay")
	}
}

// One account that cannot be purged holds back only itself: the other
// accounts due go, and saved capture photos past their 30 days still expire.
func TestAnAccountThatCannotBePurgedHoldsBackOnlyItself(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	stuck := e.signIn(t, "g-stuck", "stuck@example.com")
	other := e.signIn(t, "g-other", "other@example.com")
	if other.AccountID < stuck.AccountID {
		stuck, other = other, stuck // the held account is purged first
	}
	kiki := e.signIn(t, "g-kiki", "kiki@example.com")
	id := pendingSave(t, e.env, kiki)
	if _, err := e.s.SaveSession(ctx, kiki, id); err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE capture_asset SET retention_until = now() - interval '1 day'`); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `CREATE FUNCTION test_hold_account() RETURNS trigger LANGUAGE plpgsql AS $$
			BEGIN RAISE EXCEPTION 'held for the test'; END $$`); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, fmt.Sprintf(`CREATE TRIGGER test_hold BEFORE DELETE ON account FOR EACH ROW
			WHEN (OLD.id = '%s') EXECUTE FUNCTION test_hold_account()`, stuck.AccountID))
		return err
	})
	e.deleteAndAge(t, stuck, other)
	err := e.sweeper().Retention(ctx)
	if err == nil || !strings.Contains(err.Error(), stuck.AccountID) {
		t.Fatalf("retention err = %v, want the held account named", err)
	}
	if n := e.one(t, `SELECT count(*) FROM account WHERE id = $1`, other.AccountID); n != 0 {
		t.Fatal("the account due beside the held one was not deleted")
	}
	if n := e.one(t, `SELECT count(*) FROM account WHERE id = $1 AND deletion_state = 'deletion_pending'`, stuck.AccountID); n != 1 {
		t.Fatal("the held account should still be pending")
	}
	if n := e.one(t, `SELECT count(*) FROM capture_asset`); n != 0 {
		t.Fatalf("%d capture photos past their 30 days did not expire", n)
	}
	if n := e.objectsUnder("/captures/"); n != 0 {
		t.Fatalf("%d capture objects left in the store", n)
	}
}

// Every foreign key that would stop an account's deletion is a kept record
// the purge knows: a new one fails here before it can stop every deletion.
func TestEveryReferenceToAnAccountHasADeleteRule(t *testing.T) {
	e := signinSetup(t)
	var blocking []string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `WITH RECURSIVE fk AS (
				SELECT ch.relname AS child, a.attname AS col, pa.relname AS parent, c.confdeltype AS act
				FROM pg_constraint c JOIN pg_class ch ON ch.oid = c.conrelid JOIN pg_class pa ON pa.oid = c.confrelid
				JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1] WHERE c.contype = 'f'),
			gone(t) AS (SELECT 'account'::name UNION SELECT fk.child FROM fk JOIN gone ON fk.parent = gone.t WHERE fk.act = 'c')
			SELECT fk.child || '.' || fk.col FROM fk WHERE fk.parent IN (SELECT t FROM gone) AND fk.act IN ('a', 'r', 'd')
			ORDER BY 1`)
		if err != nil {
			return err
		}
		blocking, err = pgx.CollectRows(rows, pgx.RowTo[string])
		return err
	})
	if len(blocking) == 0 {
		t.Fatal("read no references: the catalogue query found nothing")
	}
	known := map[string]bool{}
	for k := range sweep.KeptReferences {
		known[k] = true
	}
	for k := range sweep.KeptCampaignReferences {
		known[k] = true
	}
	for _, ref := range blocking {
		if !known[ref] {
			t.Errorf("%s stops an account's deletion and is not a kept record the purge handles", ref)
		}
		delete(known, ref)
	}
	for ref := range known {
		t.Errorf("%s is listed as a kept record but no longer blocks a deletion", ref)
	}
	t.Logf("%d blocking references, all kept records", len(blocking))
}
