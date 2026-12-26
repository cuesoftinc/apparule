package service_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"sort"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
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
	a.execAll(t,
		[]any{`UPDATE account SET bio = 'Tailor in town', avatar_url = 'https://example.com/a.jpg', profile_location = '{"city": "Town"}', phone = '+2348012345678',
			username_changed_at = now(), age_checked_at = now(), is_private = true, notification_prefs = '{"social": false}',
			privacy_prefs = '{"nearby_recommendations": false}', messaging_restricted_until = now() + interval '7 days',
			live_suspended_until = now() + interval '7 days', session_epoch = 4, language = 'fr' WHERE id = $1`, d.AccountID},
		[]any{`UPDATE designer_profile SET bio = 'Gowns', bank_name = 'A Bank', bank_code = '058', account_last4 = '1234',
			account_name = 'Ada Obi', recipient_code = 'RCP_1', verified = true, kyc_state = 'verified', kyc_reason = 'checked',
			payout_attempt_id = gen_random_uuid() WHERE id = $1`, *d.DesignerID},
	)
	plain := a.viewer(t)
	fresh := a.viewer(t)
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
	// Every column but the id and the dates reads as an account and a profile nobody made.
	defaults := a.text(t, `SELECT jsonb_build_object('notification_prefs', notification_prefs, 'privacy_prefs', privacy_prefs)::text FROM account WHERE id = $1`, fresh.AccountID)
	var def map[string]any
	if err := json.Unmarshal([]byte(defaults), &def); err != nil {
		t.Fatal(err)
	}
	wantAccount := map[string]any{
		"email": "deleted+" + d.AccountID + "@invalid", "google_sub": "deleted:" + d.AccountID, "apple_sub": nil, "phone": nil,
		"apple_refresh_ciphertext": nil, "username": "deleted_" + strings.ReplaceAll(d.AccountID, "-", "")[:12],
		"username_changed_at": nil, "display_name": "Deleted user", "avatar_url": nil, "profile_location": nil, "bio": "", "body_choice": nil, "body_step_skipped_at": nil, "language": nil, "measurement_unit": nil,
		"deletion_state": "active", "deletion_requested_at": nil, "is_staff": false, "notification_prefs": def["notification_prefs"],
		"privacy_prefs": def["privacy_prefs"], "is_private": false, "age_band": nil, "age_checked_at": nil,
		"messaging_restricted_until": nil, "live_suspended_until": nil, "seed_set": nil, "review_account": false, "parent_consent_state": nil,
		"try_on_photo_consent": false, "try_on_photo_consent_at": nil, "session_epoch": float64(6),
	}
	wantDesigner := map[string]any{"display_name": "Deleted user", "bio": "", "verified": false, "kyc_state": "none", "kyc_reason": nil,
		"recipient_code": nil, "bank_code": nil, "bank_name": nil, "account_last4": nil, "account_name": nil, "payout_attempt_id": nil,
		"payout_attempt_bank_code": nil, "payout_attempt_bank_name": nil, "payout_attempt_last4": nil, "payout_attempt_reason": nil,
		"stripe_account_id": nil, "stripe_state": "none", "stripe_due": []any{}, "ship_from": nil}
	for name, rows := range map[string]struct {
		sql      string
		want     map[string]any
		reset    map[string]string
		skip     []string
		keyValue string
	}{
		"account":          {`SELECT (to_jsonb(a) - 'id' - 'created_at' - 'suspended_at' - 'parent_held')::text FROM account a WHERE id = $1 AND suspended_at IS NOT NULL AND parent_held IS FALSE`, wantAccount, sweep.AnonymousAccount, []string{"suspended_at"}, d.AccountID},
		"designer_profile": {`SELECT (to_jsonb(d) - 'id' - 'account_id' - 'created_at' - 'kind')::text FROM designer_profile d WHERE id = $1`, wantDesigner, sweep.AnonymousDesigner, []string{"created_at"}, *d.DesignerID},
	} {
		var got map[string]any
		if err := json.Unmarshal([]byte(a.text(t, rows.sql, rows.keyValue)), &got); err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if !reflect.DeepEqual(got, rows.want) {
			t.Errorf("anonymised %s = %v\nwant %v", name, got, rows.want)
		}
		if len(rows.want)+len(rows.skip) != len(rows.reset) {
			t.Errorf("%s: the test checks %d columns, the purge resets %d", name, len(rows.want)+len(rows.skip), len(rows.reset))
		}
	}
	// The kept rows carry no date but the one the account was made.
	if got := a.text(t, `SELECT (a.suspended_at = a.created_at) || '|' || (d.created_at = a.created_at) FROM account a JOIN designer_profile d ON d.account_id = a.id WHERE a.id = $1`, d.AccountID); got != "true|true" {
		t.Fatalf("suspended at the account's date | profile dated as the account = %s, want true|true", got)
	}
	if got := a.text(t, `SELECT name FROM ad_campaign WHERE id = $1`, campaign); got != "Deleted campaign" {
		t.Fatalf("kept campaign named %q", got)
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
		if _, err := tx.Exec(ctx, `INSERT INTO notification (account_id, kind, payload_ref, text, actor, actor_account_id) VALUES ($1, 'like', $2, 'liked your post', $3, $4)`,
			friend.AccountID, post, fmt.Sprintf(`{"username": %q}`, username), ada.AccountID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, subject_account_id, status, action)
			VALUES ($1, 'comment', $2, $3, 'spam', $4, 'dismissed', 'dismiss')`,
			friend.AccountID, post, fmt.Sprintf(`{"text": "Lovely", "author_username": %q}`, username), ada.AccountID)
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
// deleted: it stays as an anonymous Deleted user the report still names, so
// the report keeps who acted, and the week stays without its staff link.
func TestDeletingAStaffAccountKeepsWhoActedOnAReport(t *testing.T) {
	e := signinSetup(t)
	staff := e.signIn(t, "g-staff", "staff@example.com")
	reporter := e.signIn(t, "g-reporter", "reporter@example.com")
	var report, week string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID); err != nil {
			return err
		}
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
	if n := e.one(t, `SELECT count(*) FROM report WHERE id = $1 AND actioned_by = $2`, report, staff.AccountID); n != 1 {
		t.Fatal("the actioned report lost who acted on it")
	}
	if got := e.text(t, `SELECT display_name || '|' || is_staff || '|' || (email LIKE 'deleted+%@invalid') FROM account WHERE id = $1`, staff.AccountID); got != "Deleted user|false|true" {
		t.Fatalf("the staff account = %q, want an anonymous Deleted user with no staff rights", got)
	}
	if left := keysOf(e.leftovers(t, staff.AccountID, "")); left != "report.actioned_by" {
		t.Fatalf("rows still naming the staff account: %s (only the report it actioned may)", left)
	}
	if n := e.one(t, `SELECT count(*) FROM fashion_week WHERE id = $1 AND created_by IS NULL`, week); n != 1 {
		t.Fatal("the fashion week did not stay")
	}
}

// insertReport files a report as the system and returns its id.
func (e *signinEnv) insertReport(t *testing.T, sql string, args ...any) (id string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&id) })
	return id
}

// postWithImage gives the designer a post with one stored image and returns
// the post and the image's key.
func (a *adsEnv) postWithImage(t *testing.T, d *service.Principal, caption string) (post, key string) {
	t.Helper()
	post = a.post(t, d, caption)
	key = a.store.Prefix() + "/media/" + post + "/0.jpg"
	a.store.objects[key] = []byte("look")
	a.execAll(t, []any{`INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, $2, '', 1, 1)`, post, key})
	return post, key
}

// staffOf makes a staff member for acting on reports.
func (a *adsEnv) staffOf(t *testing.T) *service.Principal {
	t.Helper()
	staff := a.viewer(t)
	a.execAll(t, []any{`UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID})
	return a.refresh(t, staff)
}

// A report never holds a deletion back: the account is purged 30 days after
// it asked, with reports about it and its content still open. Each report
// keeps its preview, and its subject's held copy stays stored, until the
// report is closed and the hold ends; then both are gone. A report filed
// against the purged account finds nothing to name.
func TestAReportedAccountIsPurgedOnTimeAndItsReportsKeepWhatTheyNeed(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	friend, stranger, staff := a.viewer(t), a.viewer(t), a.staffOf(t)
	username := a.text(t, `SELECT username FROM account WHERE id = $1`, d.AccountID)
	post, image := a.postWithImage(t, d, "Ada's gown")
	ev := a.insertReport(t, `INSERT INTO event (created_by, kind, title, starts_at, ends_at, timezone, online, status)
		VALUES ($1, 'popup', 'Ada''s pop-up', now() + interval '1 day', now() + interval '2 days', 'UTC', true, 'published') RETURNING id`, d.AccountID)
	onPost, err := a.s.FileReport(ctx, friend, "post", post, "counterfeit", nil)
	if err != nil {
		t.Fatal(err)
	}
	onAccount, err := a.s.FileReport(ctx, stranger, "account", d.AccountID, "harassment", nil)
	if err != nil {
		t.Fatal(err)
	}
	onEvent, err := a.s.FileReport(ctx, friend, "event", ev, "scam", nil)
	if err != nil {
		t.Fatal(err)
	}
	// Staff hide the post: its report is closed, and the hold stays as its proof.
	if _, err := a.s.ActOnReport(ctx, staff, onPost.ID, "hide_post"); err != nil {
		t.Fatal(err)
	}
	copies := a.objectsUnder("/evidence/")
	if copies != 1 {
		t.Fatalf("%d evidence copies before the deletion, want the post image's", copies)
	}
	reports := []string{onPost.ID, onAccount.ID, onEvent.ID}
	named := `SELECT count(*) FROM report WHERE id = ANY($1) AND subject_preview->>'author_username' = $2`

	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, d.AccountID); n != 0 {
		t.Fatal("the reported account was not purged on time")
	}
	for name, sql := range map[string]string{"post": `SELECT count(*) FROM post WHERE id = $1`, "event": `SELECT count(*) FROM event WHERE id = $1`} {
		id := map[string]string{"post": post, "event": ev}[name]
		if n := a.one(t, sql, id); n != 0 {
			t.Fatalf("the reported %s outlived the purge", name)
		}
	}
	if _, ok := a.store.objects[image]; ok {
		t.Fatal("the post's own image outlived the purge")
	}
	if n := a.one(t, named, reports, username); n != 3 {
		t.Fatalf("%d of 3 reports kept their preview through the purge", n)
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold WHERE report_id = $1 AND cardinality(object_keys) = 1 AND held_until > now()`, onPost.ID); n != 1 {
		t.Fatal("the post report's evidence hold did not outlive the purge")
	}
	if n := a.objectsUnder("/evidence/"); n != copies {
		t.Fatalf("%d of %d held copies are still stored after the purge", n, copies)
	}

	// Filed against the purged account and its content, a report finds nothing.
	for kind, id := range map[string]string{"post": post, "account": d.AccountID, "event": ev} {
		if _, err := a.s.FileReport(ctx, stranger, kind, id, "spam", nil); !notFound(err) {
			t.Fatalf("a report on the purged %s: err = %v, want not found", kind, err)
		}
	}
	if n := a.one(t, `SELECT count(*) FROM report`); n != 3 {
		t.Fatalf("%d reports after filing against the purged account, want the 3 from before", n)
	}

	// Closing a report with no evidence held blanks its preview at once.
	for _, id := range []string{onAccount.ID, onEvent.ID} {
		if _, err := a.s.ActOnReport(ctx, staff, id, "dismiss"); err != nil {
			t.Fatal(err)
		}
	}
	if n := a.one(t, named, reports, username); n != 1 {
		t.Fatalf("%d reports name the purged account once two are closed, want the post report, whose evidence is held", n)
	}
	// The daily pass keeps the closed post report's preview while its hold lasts.
	if err := a.sweeper().SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := a.one(t, named, []string{onPost.ID}, username); n != 1 {
		t.Fatal("the post report lost its preview while its evidence is held")
	}
	// The hold ends: the copy goes, and the preview with it.
	a.execAll(t, []any{`UPDATE evidence_hold SET held_until = now() - interval '1 minute' WHERE report_id = $1`, onPost.ID})
	if err := a.sweeper().SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := a.objectsUnder("/evidence/"); n != 0 {
		t.Fatalf("%d held copies outlived the hold", n)
	}
	if got := a.text(t, `SELECT string_agg(subject_preview::text, ',' ORDER BY id) FROM report WHERE id = ANY($1)`, reports); got != `{"text": ""},{"text": ""},{"text": ""}` {
		t.Fatalf("the closed reports still name the purged account: %s", got)
	}
}

// An open report about a purged account keeps its preview for its review
// for 30 days from the report, then is blanked though it is still open.
func TestAnOpenReportAboutAPurgedAccountIsBlankedAt30Days(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	stranger := a.viewer(t)
	report, err := a.s.FileReport(ctx, stranger, "account", d.AccountID, "harassment", nil)
	if err != nil {
		t.Fatal(err)
	}
	preview := a.text(t, `SELECT subject_preview::text FROM report WHERE id = $1`, report.ID)
	if preview == `{"text": ""}` {
		t.Fatal("the report was filed with an empty preview")
	}
	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, d.AccountID); n != 0 {
		t.Fatal("the reported account was not purged")
	}
	state := `SELECT status || ' ' || subject_preview::text FROM report WHERE id = $1`
	for _, age := range []string{"0 days", "30 days - 1 hour"} {
		a.execAll(t, []any{`UPDATE report SET created_at = now() - $2::interval WHERE id = $1`, report.ID, age})
		if err := a.sweeper().SocialRetention(ctx); err != nil {
			t.Fatal(err)
		}
		if got := a.text(t, state, report.ID); got != "open "+preview {
			t.Fatalf("%s after the report: %s, want it open with its preview", age, got)
		}
	}
	a.execAll(t, []any{`UPDATE report SET created_at = now() - interval '30 days 1 minute' WHERE id = $1`, report.ID})
	if err := a.sweeper().SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	if got := a.text(t, state, report.ID); got != `open {"text": ""}` {
		t.Fatalf("30 days after the report: %s, want it open and blanked", got)
	}
}

// A closed report about a purged account keeps its preview only while
// evidence is held on its subject, and never past 30 days from the report:
// an older report closed with a newer one loses it while the newer report's
// hold still lasts, and the newer report loses it when that hold ends.
func TestAClosedReportAboutAPurgedAccountKeepsItsPreviewOnlyWhileHeldWithin30Days(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	friend, stranger, staff := a.viewer(t), a.viewer(t), a.staffOf(t)
	username := a.text(t, `SELECT username FROM account WHERE id = $1`, d.AccountID)
	post, _ := a.postWithImage(t, d, "Ada's gown")
	older, err := a.s.FileReport(ctx, friend, "post", post, "counterfeit", nil)
	if err != nil {
		t.Fatal(err)
	}
	// The older report was filed 31 days ago and its hold has ended.
	a.execAll(t,
		[]any{`UPDATE report SET created_at = now() - interval '31 days', due_at = now() - interval '30 days' WHERE id = $1`, older.ID},
		[]any{`UPDATE evidence_hold SET held_until = now() - interval '1 day' WHERE report_id = $1`, older.ID})
	if err := a.sweeper().SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	newer, err := a.s.FileReport(ctx, stranger, "post", post, "counterfeit", nil)
	if err != nil {
		t.Fatal(err)
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold WHERE report_id = $1 AND held_until > now()`, newer.ID); n != 1 || a.objectsUnder("/evidence/") != 1 {
		t.Fatal("the newer report did not hold the post's image")
	}
	if _, err := a.s.ActOnReport(ctx, staff, older.ID, "hide_post"); err != nil {
		t.Fatal(err)
	}
	if n := a.one(t, `SELECT count(*) FROM report WHERE id = ANY($1) AND status = 'actioned'`, []string{older.ID, newer.ID}); n != 2 {
		t.Fatalf("%d of 2 reports closed by the action", n)
	}
	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, d.AccountID); n != 0 {
		t.Fatal("the reported account was not purged")
	}
	named := `SELECT count(*) FROM report WHERE id = $1 AND subject_preview->>'author_username' = $2`
	for _, step := range []string{"purge", "daily pass"} {
		if step == "daily pass" {
			if err := a.sweeper().SocialRetention(ctx); err != nil {
				t.Fatal(err)
			}
		}
		if n := a.one(t, named, older.ID, username); n != 0 {
			t.Fatalf("after the %s the report from 31 days ago still names the purged account while the newer hold lasts", step)
		}
		if n := a.one(t, named, newer.ID, username); n != 1 {
			t.Fatalf("after the %s the newer report lost its preview while its evidence is held", step)
		}
	}
	a.execAll(t, []any{`UPDATE evidence_hold SET held_until = now() - interval '1 minute' WHERE report_id = $1`, newer.ID})
	if err := a.sweeper().SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := a.objectsUnder("/evidence/"); n != 0 {
		t.Fatalf("%d held copies outlived the hold", n)
	}
	if got := a.text(t, `SELECT string_agg(subject_preview::text, ',') FROM report WHERE id = ANY($1)`, []string{older.ID, newer.ID}); got != `{"text": ""},{"text": ""}` {
		t.Fatalf("the closed reports still name the purged account once the hold ended: %s", got)
	}
}

func notFound(err error) bool {
	var apiErr *service.Error
	return errors.Is(err, repository.ErrNotFound) || errors.As(err, &apiErr) && apiErr.Status == 404
}

// A report filed while the account it names is purged brings nothing back:
// the subject is read again once the report holds the account, so a report
// whose subject the purge erased is refused, and nothing it read is stored.
func TestAReportFiledDuringThePurgeBringsNothingBack(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	viewer := a.viewer(t)
	a.withOrder(t, d.AccountID, "delivered") // the order keeps the account, anonymised
	post, _ := a.postWithImage(t, d, "Ada's gown")
	a.deleteAndAge(t, d)
	// The purge runs between the subject's first reading and the report's insert.
	a.onFirstCopy(func() {
		if err := a.sweeper().Retention(ctx); err != nil {
			t.Errorf("retention: %v", err)
		}
	})
	if _, err := a.s.FileReport(ctx, viewer, "post", post, "counterfeit", nil); !notFound(err) {
		t.Fatalf("a report on a post purged while it was filed: err = %v, want not found", err)
	}
	if got := a.text(t, `SELECT display_name FROM account WHERE id = $1`, d.AccountID); got != "Deleted user" {
		t.Fatalf("the account = %q, want the purge to have run", got)
	}
	if n := a.one(t, `SELECT count(*) FROM report WHERE reporter_id = $1`, viewer.AccountID); n != 0 {
		t.Fatal("a report filed during the purge was stored with what the purge erased")
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold`); n != 0 || a.objectsUnder("/evidence/") != 0 {
		t.Fatal("a report filed during the purge left evidence of what the purge erased")
	}
}

// A hold made for a report the deleted account filed stays as the evidence of
// another person's report on the same subject; one no other report needs goes
// with its copies.
func TestADeletedReportersEvidenceStaysForTheOtherReports(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	other := a.designer(t)
	ada, friend := a.viewer(t), a.viewer(t)
	shared, _ := a.postWithImage(t, other, "A gown")
	alone, _ := a.postWithImage(t, other, "A coat")
	first, err := a.s.FileReport(ctx, ada, "post", shared, "counterfeit", nil)
	if err != nil {
		t.Fatal(err)
	}
	second, err := a.s.FileReport(ctx, friend, "post", shared, "counterfeit", nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.s.FileReport(ctx, ada, "post", alone, "spam", nil); err != nil {
		t.Fatal(err)
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold WHERE report_id = $1`, first.ID); n != 1 || a.objectsUnder("/evidence/") != 2 {
		t.Fatal("the first report on each post did not hold its image")
	}

	a.deleteAndAge(t, ada)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, ada.AccountID); n != 0 {
		t.Fatal("the reporter was not deleted")
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold WHERE report_id = $1 AND subject_id = $2 AND cardinality(object_keys) = 1`, second.ID, shared); n != 1 {
		t.Fatal("the evidence of the other report on the shared post went with the deleted reporter")
	}
	if n := a.one(t, `SELECT count(*) FROM evidence_hold`); n != 1 || a.objectsUnder("/evidence/") != 1 {
		t.Fatalf("%d holds and %d copies left, want only the shared post's", n, a.objectsUnder("/evidence/"))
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
	t.Logf("%d blocking references, all kept records: %s", len(blocking), strings.Join(blocking, ", "))
}

// exec runs each statement as the system, failing the test on the first error.
func (e *signinEnv) execAll(t *testing.T, stmts ...[]any) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for _, st := range stmts {
			if _, err := tx.Exec(ctx, st[0].(string), st[1:]...); err != nil {
				return fmt.Errorf("%s: %w", st[0], err)
			}
		}
		return nil
	})
}

// A deleted designer's files go from the store with their rows: post images,
// Reel files and sources, stories, uploads such as event covers and message
// photos, live recordings and held appeal copies. Another designer's stay.
func TestDeletingADesignerErasesEveryFileTheyOwn(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	other := a.designer(t)
	post, reel, kept := a.post(t, d, "A look"), a.post(t, d, "A Reel"), a.post(t, other, "Another designer's look")
	p := a.store.Prefix()
	ladder := p + "/media/video/" + reel + "/"
	owned := []string{
		p + "/media/" + post + "/0.jpg", p + "/media/" + post + "/1.jpg",
		ladder + "poster.jpg", ladder + "master.m3u8", ladder + "720p/seg0.ts",
		p + "/tmp/reels/" + reel + ".mp4",
		p + "/media/stories/" + d.AccountID + "/s.jpg", p + "/media/stories/" + d.AccountID + "/s-poster.jpg",
		p + "/media/covers/" + d.AccountID + "/event.jpg",
		p + "/attachments/" + d.AccountID + "/photo.jpg",
		p + "/live/" + d.AccountID + "/recording.mp4",
		p + "/review/" + d.AccountID + "/appeal.jpg",
		p + "/media/tryon-render/" + d.AccountID + "/standin-0123456789abcdef.png",             // no row names the photographed stand-in of the body
		p + "/media/tryon-render/" + d.AccountID + "/0b9d6c4e-2f61-4a52-9d0e-7c1f3b8a5e21.jpg", // nor a picture whose row is already gone
	}
	keep := p + "/media/" + kept + "/0.jpg"
	for _, k := range append(owned, keep) {
		a.store.objects[k] = []byte("x")
	}
	var batch, attachments, appealed string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `INSERT INTO media_batch (account_id, kind, status) VALUES ($1, 'event_cover', 'ready') RETURNING id`, d.AccountID).Scan(&batch); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `INSERT INTO media_batch (account_id, kind, status) VALUES ($1, 'attachment', 'ready') RETURNING id`, d.AccountID).Scan(&attachments); err != nil {
			return err
		}
		// The upload the gate held stays open, so only the deletion can take its copy.
		return tx.QueryRow(ctx, `INSERT INTO media_batch (account_id, kind) VALUES ($1, 'post_media') RETURNING id`, d.AccountID).Scan(&appealed)
	})
	a.execAll(t,
		[]any{`INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, $2, '', 1, 1), ($1, 1, $3, '', 1, 1)`, post, owned[0], owned[1]},
		[]any{`UPDATE post SET kind = 'reel', duration_ms = 15000 WHERE id = $1`, reel},
		[]any{`INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, poster_object_key, hls_prefix) VALUES ($1, 0, $2, '', 1, 1, $2, $3)`, reel, owned[2], ladder},
		[]any{`INSERT INTO media_job (owner_id, post_id, source_object_key, state, finished_at) VALUES ($1, $2, $3, 'ready', now())`, d.AccountID, reel, owned[5]},
		[]any{`INSERT INTO story_item (author_id, object_key, poster_object_key, kind, width, height, duration_ms, expires_at) VALUES ($1, $2, $3, 'video', 1, 1, 1000, now() + interval '1 hour')`, d.AccountID, owned[6], owned[7]},
		[]any{`INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height) VALUES ($1, $2, 'event_cover', 0, $3, 1, 1)`, batch, d.AccountID, owned[8]},
		[]any{`INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height) VALUES ($1, $2, 'attachment', 0, $3, 1, 1)`, attachments, d.AccountID, owned[9]},
		[]any{`INSERT INTO live_stream (host_id, title, status, ended_at, ended_reason, recording_object_key) VALUES ($1, 'Fitting', 'ended', now(), 'host', $2)`, *d.DesignerID, owned[10]},
		[]any{`INSERT INTO upload_moderation (decision_id, account_id, ticket_id, target_kind, target_id, gate_kind, outcome, reason, checks,
				model_version, policy_version, items, decided_at, appeal_images, appeal_expires_at, appeal_status)
			VALUES (gen_random_uuid(), $1, 't', 'post_media', $3, 'post', 'refused_unsure', 'unsure', '{}', 'm', 'p', '[]', now(),
				jsonb_build_array(jsonb_build_object('key', $2::text)), now() + interval '7 days', 'available')`, d.AccountID, owned[11], appealed},
		[]any{`INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, $2, '', 1, 1)`, kept, keep},
	)

	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, d.AccountID); n != 0 {
		t.Fatal("the designer was not deleted")
	}
	var left []string
	for _, k := range owned {
		if _, ok := a.store.objects[k]; ok {
			left = append(left, strings.TrimPrefix(k, p))
		}
	}
	if len(left) > 0 {
		t.Fatalf("%d of %d files the deleted designer owned are still stored: %s", len(left), len(owned), strings.Join(left, ", "))
	}
	if _, ok := a.store.objects[keep]; !ok {
		t.Fatal("another designer's post image was deleted")
	}
}

// Notifications in other people's inboxes and the previews of reports about
// what an account wrote go with it, though it changed its username after
// they were written.
func TestDeletingARenamedAccountRemovesWhatNamesItsOldName(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	ada := a.viewer(t)
	friend := a.viewer(t)
	post := a.post(t, d, "A gown")
	designer := a.text(t, `SELECT username FROM account WHERE id = $1`, d.AccountID)
	old := a.text(t, `SELECT username FROM account WHERE id = $1`, ada.AccountID)
	if err := a.s.SetFollow(ctx, ada, designer, true); err != nil {
		t.Fatal(err)
	}
	c, err := a.s.AddComment(ctx, ada, post, "Lovely work", nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.s.FileReport(ctx, friend, "comment", c.ID, "spam", nil); err != nil {
		t.Fatal(err)
	}
	if _, err := a.s.FileReport(ctx, friend, "account", ada.AccountID, "harassment", nil); err != nil {
		t.Fatal(err)
	}
	renamed := "renamed_" + strings.ReplaceAll(ada.AccountID[:8], "-", "")
	if _, err := a.s.UpdateMe(ctx, ada, service.MePatch{Username: &renamed}); err != nil {
		t.Fatal(err)
	}
	if err := a.s.SetLike(ctx, ada, post, true); err != nil {
		t.Fatal(err)
	}
	naming := `SELECT count(*) FROM notification WHERE account_id = $1 AND (text LIKE $2 || ' %' OR text LIKE $3 || ' %')`
	if n := a.one(t, naming, d.AccountID, old, renamed); n != 3 {
		t.Fatalf("%d notifications name the account before its deletion, want the follow, the comment and the like", n)
	}
	if n := a.one(t, `SELECT count(*) FROM report WHERE reporter_id = $1 AND subject_preview->>'author_username' = $2`, friend.AccountID, old); n != 2 {
		t.Fatalf("%d reports name the old username, want 2", n)
	}
	// Staff close both reports, so the purge blanks their previews.
	a.execAll(t, []any{`UPDATE report SET status = 'dismissed', action = 'dismiss' WHERE reporter_id = $1`, friend.AccountID})

	a.deleteAndAge(t, ada)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, ada.AccountID); n != 0 {
		t.Fatal("the account was not deleted")
	}
	if n := a.one(t, naming, d.AccountID, old, renamed); n != 0 {
		t.Fatalf("%d notifications still name the deleted account in the designer's inbox", n)
	}
	if got := a.text(t, `SELECT string_agg(subject_preview::text, ',') FROM report WHERE reporter_id = $1`, friend.AccountID); got != `{"text": ""},{"text": ""}` {
		t.Fatalf("reports about the deleted account still name it: %s", got)
	}
}

// An event a designer hosts goes with them, whoever created it.
func TestDeletingADesignerRemovesTheEventsTheyHost(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	organiser := a.viewer(t)
	var ev string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO event (host_id, created_by, kind, title, starts_at, ends_at, timezone, online, status)
			VALUES ($1, $2, 'runway_show', 'The show', now() + interval '1 day', now() + interval '2 days', 'UTC', true, 'published') RETURNING id`,
			*d.DesignerID, organiser.AccountID).Scan(&ev)
	})
	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM event WHERE id = $1`, ev); n != 0 {
		t.Fatal("the event the deleted designer hosted survived")
	}
}

// An event a designer hosts is their content though someone else made it: a
// report open on it never holds the designer back; it keeps its preview until
// staff close it.
func TestAReportOnAnEventADesignerHostsDoesNotHoldThemBack(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	organiser, friend, staff := a.viewer(t), a.viewer(t), a.staffOf(t)
	var ev string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO event (host_id, created_by, kind, title, starts_at, ends_at, timezone, online, status)
			VALUES ($1, $2, 'runway_show', 'The show', now() + interval '1 day', now() + interval '2 days', 'UTC', true, 'published') RETURNING id`,
			*d.DesignerID, organiser.AccountID).Scan(&ev)
	})
	report, err := a.s.FileReport(ctx, friend, "event", ev, "scam", nil)
	if err != nil {
		t.Fatal(err)
	}
	a.deleteAndAge(t, d)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := a.one(t, `SELECT count(*) FROM account WHERE id = $1`, d.AccountID); n != 0 {
		t.Fatal("a report on an event the designer hosts held their deletion back")
	}
	if n := a.one(t, `SELECT count(*) FROM event WHERE id = $1`, ev); n != 0 {
		t.Fatal("the event the deleted designer hosted survived")
	}
	if got := a.text(t, `SELECT subject_preview->>'text' FROM report WHERE id = $1`, report.ID); got != "The show" {
		t.Fatalf("the open report's preview = %q, want it kept for the review", got)
	}
	if _, err := a.s.ActOnReport(ctx, staff, report.ID, "dismiss"); err != nil {
		t.Fatal(err)
	}
	if got := a.text(t, `SELECT subject_preview::text FROM report WHERE id = $1`, report.ID); got != `{"text": ""}` {
		t.Fatalf("the closed report's preview = %s, want it blanked", got)
	}
}

// Every column of account, designer_profile and request (an order the
// account placed) is either reset when a kept account is anonymised or kept
// for a stated reason: a new column fails here until the purge decides. A
// generated column (account.parent_held) follows the columns it is made from.
func TestEveryAccountColumnIsAnonymisedOrKept(t *testing.T) {
	e := signinSetup(t)
	for table, lists := range map[string][2]map[string]string{
		"account":          {sweep.AnonymousAccount, sweep.KeptAccountColumns},
		"designer_profile": {sweep.AnonymousDesigner, sweep.KeptDesignerColumns},
		"request":          {sweep.AnonymousOrder, sweep.KeptOrderColumns},
	} {
		var columns []string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			rows, err := tx.Query(ctx, `SELECT column_name::text FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = $1 AND is_generated = 'NEVER'`, table)
			if err != nil {
				return err
			}
			columns, err = pgx.CollectRows(rows, pgx.RowTo[string])
			return err
		})
		if len(columns) == 0 {
			t.Fatalf("%s: read no columns", table)
		}
		seen := map[string]bool{}
		for _, c := range columns {
			seen[c] = true
			_, reset := lists[0][c]
			_, kept := lists[1][c]
			if reset == kept {
				t.Errorf("%s.%s: anonymised %v, kept %v; want exactly one", table, c, reset, kept)
			}
		}
		for _, list := range lists {
			for c := range list {
				if !seen[c] {
					t.Errorf("%s.%s is listed but is not a column", table, c)
				}
			}
		}
		t.Logf("%s: %d columns classified", table, len(columns))
	}
}

// An account waiting out its 30 days leaves For You and every profile read at once.
func TestAnAccountAwaitingDeletionDropsOutOfForYouAndProfileReads(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	d := a.designer(t)
	viewer := a.viewer(t)
	post, _ := a.postWithImage(t, d, "Ada's gown")
	has := func() bool {
		page, err := a.s.Feed(ctx, viewer, service.FeedForYou, "", 20)
		if err != nil {
			t.Fatal(err)
		}
		for _, it := range page.Items {
			if it.ID == post {
				return true
			}
		}
		return false
	}
	if !has() {
		t.Fatal("the look is not in For You before the deletion request")
	}
	if _, err := a.s.DeleteAccount(ctx, d); err != nil {
		t.Fatal(err)
	}
	if has() {
		t.Fatal("a deletion_pending account's look is still in For You")
	}
	if _, err := a.s.Profile(ctx, viewer, d.Username); !notFound(err) {
		t.Fatalf("a signed-in viewer still reads the profile: err = %v", err)
	}
}
