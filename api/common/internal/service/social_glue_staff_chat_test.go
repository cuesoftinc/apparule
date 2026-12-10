package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// chatImage adds a photo message from sender, its object in the store.
func (g *glue) chatImage(t *testing.T, conv string, sender *service.Principal) (msg, key string) {
	t.Helper()
	key = fmt.Sprintf("apparule/test/media/chat/%s-%d.jpg", sender.Username, len(g.store.objects))
	g.store.objects[key] = []byte("chat-photo:" + key)
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var batch, media string
		if err := tx.QueryRow(ctx, `INSERT INTO media_batch (account_id, kind, status) VALUES ($1, 'attachment', 'ready') RETURNING id`, sender.AccountID).Scan(&batch); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height) VALUES ($1, $2, 'attachment', 0, $3, 1, 1) RETURNING id::text`,
			batch, sender.AccountID, key).Scan(&media); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `INSERT INTO message (conversation_id, sender_id, kind, media_id) VALUES ($1, $2, 'image', $3) RETURNING id::text`,
			conv, sender.AccountID, media).Scan(&msg); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO message_attachment (message_id, media_id, position) VALUES ($1, $2, 0)`, msg, media)
		return err
	})
	return msg, key
}

// chatShared adds a shared look from sender.
func (g *glue) chatShared(t *testing.T, conv string, sender *service.Principal, post string) (msg string) {
	t.Helper()
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO message (conversation_id, sender_id, kind, shared_ref) VALUES ($1, $2, 'shared_post', jsonb_build_object('type', 'post', 'id', $3::text)) RETURNING id::text`,
			conv, sender.AccountID, post).Scan(&msg)
	})
	return msg
}

// chatLine is one message as a member reads it.
func (g *glue) chatLine(t *testing.T, who *service.Principal, conv, id string) map[string]any {
	t.Helper()
	st, b := g.call(t, who, "GET", "/conversations/"+conv+"/messages?limit=100", nil)
	if st != 200 {
		t.Fatalf("read messages: %d %v", st, b)
	}
	for _, m := range glueItems(t, b) {
		if m["id"] == id {
			return m
		}
	}
	t.Fatalf("message %s not listed for %s", id, who.Username)
	return nil
}

func heldLine(t *testing.T, row map[string]any, id string) map[string]any {
	t.Helper()
	preview, _ := row["preview"].(map[string]any)
	lines, _ := preview["messages"].([]any)
	for _, l := range lines {
		if m := l.(map[string]any); m["id"] == id {
			return m
		}
	}
	t.Fatalf("the queue row holds no line %s: %v", id, row)
	return nil
}

func queueRow(t *testing.T, g *glue, staff *service.Principal, kind, report string) map[string]any {
	t.Helper()
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind="+kind+"&limit=100", nil)
	for _, it := range glueItems(t, q) {
		if it["id"] == report {
			return it
		}
	}
	t.Fatalf("report %s not in the %s queue", report, kind)
	return nil
}

func TestStaffRemoveAReportedMessageForEveryParticipantAndKeepItForTheReport(t *testing.T) {
	g := glueSetup(t)
	bob := g.person(t, "bob")
	rita := g.person(t, "rita")
	staff := g.staff(t)
	ada := g.maker(t, "ada")
	look := g.post(t, ada, "ankara dress", 2)
	conv, msgs := g.conversation(t, "direct", []*service.Principal{bob, rita}, 4)
	photo, key := g.chatImage(t, conv, rita)
	shared := g.chatShared(t, conv, rita, look)

	file := func(id, reason string) string {
		st, b := g.call(t, bob, "POST", "/reports", map[string]any{"subject_kind": "message", "subject_id": id, "reason": reason})
		if st != 201 {
			t.Fatalf("report %s: %d %v", id, st, b)
		}
		return b["id"].(string)
	}
	rPhoto := file(photo, "minor_safety")
	rShared := file(shared, "inappropriate")
	var copies []string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT object_keys FROM evidence_hold WHERE subject_kind = 'message' AND subject_id = $1`, photo).Scan(&copies)
	})
	if len(copies) != 1 || g.store.objects[copies[0]] == nil {
		t.Fatalf("the report holds a copy of the photo: %v", copies)
	}
	notesBefore := g.count(t, `SELECT count(*) FROM notification WHERE account_id IN ($1, $2) AND kind <> 'report_update'`, bob.AccountID, rita.AccountID)
	outboxBefore := g.count(t, `SELECT count(*) FROM outbox`)

	if st, b := g.act(t, g.person(t, "plain"), rPhoto, map[string]any{"action": "remove_message"}); st != 403 {
		t.Fatalf("non-staff: %d %v", st, b)
	}
	for name, body := range map[string]map[string]any{
		"message_ids on a message report":  {"action": "remove_message", "message_ids": []string{msgs[0]}},
		"an account on a message report":   {"action": "remove_message", "account": rita.Username},
		"remove_member on a message":       {"action": "remove_member", "account": rita.Username},
		"an account on a message restrict": {"action": "restrict_messaging", "days": 7, "account": bob.Username},
		"an account on a message suspend":  {"action": "suspend_account", "account": bob.Username},
	} {
		if st, b := g.act(t, staff, rPhoto, body); st != 422 {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	st, rep := g.act(t, staff, rPhoto, map[string]any{"action": "remove_message"})
	if st != 200 || rep["action"] != "remove_message" || rep["status"] != "actioned" {
		t.Fatalf("remove_message: %d %v", st, rep)
	}
	if by, _ := rep["actioned_by"].(map[string]any); by == nil || by["id"] != staff.AccountID || rep["actioned_at"] == nil {
		t.Fatalf("the audit trail names who acted and when: %v", rep)
	}
	if st, b := g.act(t, staff, rShared, map[string]any{"action": "remove_message"}); st != 200 {
		t.Fatalf("remove the shared look: %d %v", st, b)
	}

	// Every participant reads the removed-message line the sender's own delete leaves.
	for _, who := range []*service.Principal{bob, rita} {
		for _, id := range []string{photo, shared} {
			m := g.chatLine(t, who, conv, id)
			if m["deleted"] != true || m["body"] != nil || m["image_url"] != nil || m["shared_ref"] != nil {
				t.Fatalf("%s reads the removed message %s: %v", who.Username, id, m)
			}
		}
		if m := g.chatLine(t, who, conv, msgs[1]); m["deleted"] == true || m["body"] != "line 01" {
			t.Fatalf("only the reported message goes: %v", m)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM message WHERE id IN ($1, $2) AND deleted_at IS NOT NULL AND body IS NULL AND media_id IS NULL AND shared_ref IS NULL`, photo, shared); n != 2 {
		t.Fatalf("the rows are tombstones: %d", n)
	}
	if g.store.objects[key] != nil || g.count(t, `SELECT count(*) FROM media WHERE object_key = $1`, key) != 0 {
		t.Fatal("the photo is no longer served")
	}
	// Kept for staff and the report: the copy and the held lines, for the hold's 30 days.
	if g.store.objects[copies[0]] == nil {
		t.Fatal("the evidence copy of the photo is kept")
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold WHERE subject_kind = 'message' AND subject_id IN ($1, $2)
		AND held_until > now() + interval '29 days'`, photo, shared); n != 2 {
		t.Fatalf("the holds stay for their 30 days: %d", n)
	}
	row := queueRow(t, g, staff, "message", rShared)
	if l := heldLine(t, row, shared); l["kind"] != "shared_post" || l["shared_ref"].(map[string]any)["id"] != look {
		t.Fatalf("staff still read the shared look: %v", l)
	}
	// Nothing is pushed or notified again to the participants; the reporter hears the decision.
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id IN ($1, $2) AND kind <> 'report_update'`, bob.AccountID, rita.AccountID); n != notesBefore {
		t.Fatalf("a removal notifies no participant: %d then %d", notesBefore, n)
	}
	if n := g.count(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.notifications.created' AND payload->>'kind' <> 'report_update'`); n > outboxBefore {
		t.Fatalf("a removal pushes nothing: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'report_update' AND text = 'We acted on the message you reported'`, bob.AccountID); n != 2 {
		t.Fatalf("the reporter hears both decisions: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'report_update'`, rita.AccountID); n != 0 {
		t.Fatal("the sender never learns who reported")
	}
}

func TestStaffActOnAReportedConversationAndGroup(t *testing.T) {
	g := glueSetup(t)
	bob := g.person(t, "bob")
	rita := g.person(t, "rita")
	sam := g.person(t, "sam")
	dee := g.person(t, "dee")
	staff := g.staff(t)
	group, msgs := g.conversation(t, "group", []*service.Principal{bob, rita, sam}, 25) // bob owns it
	other, otherMsgs := g.conversation(t, "group", []*service.Principal{bob, rita, dee}, 2)
	report := func(who *service.Principal, conv string) string {
		st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": "conversation", "subject_id": conv, "reason": "minor_safety"})
		if st != 201 {
			t.Fatalf("report: %d %v", st, b)
		}
		return b["id"].(string)
	}

	g.exec(t, `UPDATE conversation_member SET joined_at = joined_at - interval '1 hour' WHERE conversation_id = $1 AND account_id = $2`, group, rita.AccountID)
	r1 := report(sam, group)
	for name, body := range map[string]map[string]any{
		"remove_message names no message":     {"action": "remove_message"},
		"a message the report does not hold":  {"action": "remove_message", "message_ids": []string{msgs[0]}},
		"a message of another conversation":   {"action": "remove_message", "message_ids": []string{otherMsgs[0]}},
		"not a message id":                    {"action": "remove_message", "message_ids": []string{"line"}},
		"restrict names no member":            {"action": "restrict_messaging", "days": 7},
		"suspend names no member":             {"action": "suspend_account"},
		"remove_member names no member":       {"action": "remove_member"},
		"suspend someone outside the group":   {"action": "suspend_account", "account": dee.Username},
		"an account on a dismissal":           {"action": "dismiss", "account": rita.Username},
		"hide_post is not a conversation act": {"action": "hide_post"},
	} {
		if st, b := g.act(t, staff, r1, body); st != 422 {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM message WHERE conversation_id = $1 AND deleted_at IS NOT NULL`, group); n != 0 {
		t.Fatal("a refused action removes nothing")
	}
	// The held lines are the last 20: msgs[5] to msgs[24]; rita sent msgs[7] and msgs[10].
	st, rep := g.act(t, staff, r1, map[string]any{"action": "remove_message", "message_ids": []string{msgs[7], msgs[10], msgs[7]}})
	if st != 200 || rep["action"] != "remove_message" {
		t.Fatalf("remove the held messages: %d %v", st, rep)
	}
	if n := g.count(t, `SELECT count(*) FROM message WHERE conversation_id = $1 AND deleted_at IS NOT NULL`, group); n != 2 {
		t.Fatalf("exactly the two named messages go: %d", n)
	}
	for _, who := range []*service.Principal{bob, rita, sam} {
		if m := g.chatLine(t, who, group, msgs[7]); m["deleted"] != true || m["body"] != nil {
			t.Fatalf("%s reads the removed line: %v", who.Username, m)
		}
	}
	row := queueRow(t, g, staff, "conversation", r1)
	if l := heldLine(t, row, msgs[7]); l["body"] != "line 07" {
		t.Fatalf("staff still read the removed text in the hold: %v", l)
	}
	if row["preview"].(map[string]any)["conversation_kind"] != "group" {
		t.Fatalf("a group report says it is a group: %v", row["preview"])
	}

	// The member reported: restrict, suspend (by id or username) and remove from the group.
	if st, b := g.act(t, staff, report(sam, group), map[string]any{"action": "restrict_messaging", "days": 7, "account": rita.Username}); st != 200 {
		t.Fatalf("restrict: %d %v", st, b)
	}
	if g.refresh(t, rita).MessagingRestrictedUntil == nil || g.refresh(t, sam).MessagingRestrictedUntil != nil {
		t.Fatal("only the named member is restricted")
	}
	if st, b := g.act(t, staff, report(sam, group), map[string]any{"action": "remove_member", "account": bob.AccountID}); st != 200 {
		t.Fatalf("remove the owner: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND account_id = $2 AND state = 'removed' AND role = 'member'`, group, bob.AccountID); n != 1 {
		t.Fatal("the member is removed from the group")
	}
	if n := g.count(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND account_id = $2 AND role = 'owner'`, group, rita.AccountID); n != 1 {
		t.Fatal("the owner's role passes to whoever has been in the group longest")
	}
	if n := g.count(t, `SELECT count(*) FROM message m JOIN account a ON a.id = $2 WHERE m.conversation_id = $1 AND m.kind = 'system'
		AND m.body = 'Apparule removed ' || coalesce((SELECT nullif(display_name, '') FROM designer_profile WHERE account_id = a.id), nullif(a.display_name, ''), a.username)`, group, bob.AccountID); n != 1 {
		t.Fatalf("the group reads who was removed: %d", n)
	}
	if st, b := g.act(t, staff, report(sam, group), map[string]any{"action": "remove_member", "account": bob.Username}); st != 422 {
		t.Fatalf("a member already removed: %d %v", st, b)
	}
	if st, b := g.act(t, staff, report(sam, group), map[string]any{"action": "suspend_account", "account": bob.Username}); st != 200 {
		t.Fatalf("a removed member can still be suspended: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE id = $1 AND suspended_at IS NOT NULL`, bob.AccountID); n != 1 {
		t.Fatal("suspended")
	}

	// A direct conversation has no members to remove.
	direct, _ := g.conversation(t, "direct", []*service.Principal{dee, sam}, 2)
	rd := report(sam, direct)
	if st, b := g.act(t, staff, rd, map[string]any{"action": "remove_member", "account": dee.Username}); st != 422 || !strings.Contains(fmt.Sprint(b), "group") {
		t.Fatalf("remove_member on a direct chat: %d %v", st, b)
	}
	if st, b := g.act(t, staff, rd, map[string]any{"action": "suspend_account", "account": dee.Username}); st != 200 {
		t.Fatalf("suspend the other side of a direct chat: %d %v", st, b)
	}
	_ = other
}

func TestAChildSafetyReportTopsTheQueueAndIsNeverDismissedForAnother(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	staff := g.staff(t)
	overdue := g.post(t, ada, "overdue spam", 30)
	look := g.post(t, ada, "a look", 2)
	rOverdue := g.reportOn(t, "o1", "post", overdue, "spam")
	g.exec(t, `UPDATE report SET created_at = now() - interval '23 hours 50 minutes', due_at = now() + interval '10 minutes' WHERE id = $1`, rOverdue)
	rSpam := g.reportOn(t, "s1", "post", look, "spam")
	g.exec(t, `UPDATE report SET created_at = now() - interval '23 hours 55 minutes', due_at = now() + interval '5 minutes' WHERE id = $1`, rSpam)
	rChild := g.reportOn(t, "c1", "post", look, "minor_safety")

	_, q := g.call(t, staff, "GET", "/moderation/queue", nil)
	items := glueItems(t, q)
	if len(items) < 2 || items[0]["subject_id"] != look || items[0]["reason"] != "minor_safety" || items[0]["id"] != rChild {
		t.Fatalf("the child safety report tops the queue, even over a report due sooner: %v", items)
	}

	// Dismissing the other report on the subject leaves the child safety report open.
	if st, b := g.act(t, staff, rSpam, map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatalf("dismiss: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE id = $1 AND status = 'open'`, rChild); n != 1 {
		t.Fatal("a child safety report is dismissed only by a decision on it")
	}
	heard := func(report string) int {
		return g.count(t, `SELECT count(*) FROM notification n JOIN report r ON r.reporter_id = n.account_id WHERE r.id = $1 AND n.kind = 'report_update'`, report)
	}
	if heard(rChild) != 0 {
		t.Fatal("the child safety reporter is not told their report broke no rules")
	}
	if heard(rSpam) != 1 {
		t.Fatal("the dismissed reporter hears the decision")
	}
	_, q = g.call(t, staff, "GET", "/moderation/queue", nil)
	if items := glueItems(t, q); items[0]["id"] != rChild || items[0]["status"] != "open" {
		t.Fatalf("the child safety row is still on top: %v", items[0])
	}
	// A decision on the child safety report settles it.
	if st, b := g.act(t, staff, rChild, map[string]any{"action": "hide_post"}); st != 200 {
		t.Fatalf("hide: %d %v", st, b)
	}

	// Approving an ad under review dismisses its other open reports, never a child safety one.
	campaign, creative := g.campaign(t, ada, look, "active")
	_ = campaign
	g.exec(t, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, source, due_at, subject_account_id)
		VALUES ($1, 'ad', $2, '{"text":"ad"}', 'minor_safety', 'user', now() + interval '1 hour', $4),
		       ($3, 'ad', $2, '{"text":"ad"}', 'spam', 'user', now() + interval '24 hours', $4)`,
		g.person(t, "a1").AccountID, creative, g.person(t, "a2").AccountID, ada.AccountID)
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return repository.CloseAdReports(ctx, tx, creative, staff.AccountID, "dismiss")
	})
	if n := g.count(t, `SELECT count(*) FROM report WHERE subject_id = $1 AND reason = 'minor_safety' AND status = 'open'`, creative); n != 1 {
		t.Fatal("an ad approval never dismisses a child safety report")
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE subject_id = $1 AND reason = 'spam' AND status = 'dismissed'`, creative); n != 1 {
		t.Fatal("the ad approval still settles the other reports")
	}
}
