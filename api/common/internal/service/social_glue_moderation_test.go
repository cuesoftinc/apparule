package service_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

func (g *glue) reporters(t *testing.T, n int, kind, id string) {
	t.Helper()
	for i := 0; i < n; i++ {
		who := g.person(t, "rep"+kind+strings.Repeat("x", i)+id[:4])
		if st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": "spam"}); st != 201 {
			t.Fatalf("reporter %d: %d %v", i, st, b)
		}
	}
}

func TestFiveDistinctReportersHideAStoryAChatMessageAndAnAdPendingReview(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	story, _ := g.story(t, ada, "everyone", 20)
	stream := g.liveStream(t, ada, "live")
	guest := g.person(t, "guest")
	chat := g.liveComment(t, stream, guest, "pay me off-platform")
	campaign, _ := g.campaign(t, ada, post, "active")

	g.reporters(t, 4, "story", story)
	if n := g.count(t, `SELECT count(*) FROM story_item WHERE id = $1 AND hidden_by_moderation`, story); n != 0 {
		t.Fatal("four reporters must not hide a story")
	}
	g.reporters(t, 5, "story", story) // the first four are the same accounts: the fifth distinct reporter is the new one
	if n := g.count(t, `SELECT count(*) FROM story_item WHERE id = $1 AND hidden_by_moderation`, story); n != 1 {
		t.Fatal("five distinct reporters hide the story pending review")
	}

	g.reporters(t, 4, "live", "live_comment:"+chat)
	if n := g.count(t, `SELECT count(*) FROM live_comment WHERE id = $1 AND hidden_by_moderation`, chat); n != 0 {
		t.Fatal("four reporters must not hide a chat message")
	}
	g.reporters(t, 5, "live", "live_comment:"+chat)
	if n := g.count(t, `SELECT count(*) FROM live_comment WHERE id = $1 AND hidden_by_moderation`, chat); n != 1 {
		t.Fatal("five reporters hide the chat message")
	}
	if n := g.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND status = 'live'`, stream); n != 1 {
		t.Fatal("reporting a chat message must not touch the stream")
	}

	g.reporters(t, 4, "ad", campaign)
	if n := g.count(t, `SELECT count(*) FROM ad_campaign WHERE id = $1 AND status = 'active'`, campaign); n != 1 {
		t.Fatal("four reporters must not pause an ad")
	}
	g.reporters(t, 5, "ad", campaign)
	if n := g.count(t, `SELECT count(*) FROM ad_campaign WHERE id = $1 AND status = 'paused' AND paused_reason = 'reports'`, campaign); n != 1 {
		t.Fatal("five reporters pause the ad pending review")
	}

	g.reporters(t, 6, "post", post)
	if n := g.count(t, `SELECT count(*) FROM post WHERE id = $1 AND hidden_at IS NULL`, post); n != 1 {
		t.Fatal("a post is never hidden by a count: staff decide")
	}
}

func TestReportsHoldTheirEvidenceForThirtyDaysAndOnlyThere(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	story, key := g.story(t, ada, "everyone", 20)

	if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "inappropriate"}); st != 201 {
		t.Fatalf("report: %d %v", st, b)
	}
	var held struct {
		keys  []string
		until time.Time
		n     int
	}
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT object_keys, held_until, (SELECT count(*) FROM evidence_hold) FROM evidence_hold`).Scan(&held.keys, &held.until, &held.n)
	})
	if held.n != 1 || len(held.keys) != 1 || !strings.Contains(held.keys[0], "/evidence/") {
		t.Fatalf("one hold with a copy under evidence/: %+v", held)
	}
	if string(g.store.objects[held.keys[0]]) != string(g.store.objects[key]) {
		t.Fatal("the held copy is not the story's media")
	}
	if d := time.Until(held.until); d < 29*24*time.Hour || d > 30*24*time.Hour+time.Minute {
		t.Fatalf("held for 30 days: %v", d)
	}

	// A second reporter shares the hold; the story can expire and be purged meanwhile.
	sam := g.person(t, "sam")
	g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"})
	if n := g.count(t, `SELECT count(*) FROM evidence_hold`); n != 1 {
		t.Fatalf("one hold per subject: %d", n)
	}
	delete(g.store.objects, key)
	g.exec(t, `DELETE FROM story_item WHERE id = $1`, story)
	if _, ok := g.store.objects[held.keys[0]]; !ok {
		t.Fatal("the purge took the evidence copy")
	}

	// Messages: the reported line and the ones around it are held; staff read them only from the hold.
	bob := g.person(t, "bob")
	conv, msgs := g.conversation(t, "direct", []*service.Principal{bob, rita}, 30)
	_ = conv
	if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "message", "subject_id": msgs[10], "reason": "harassment"}); st != 201 {
		t.Fatalf("message report: %d %v", st, b)
	}
	staff := g.staff(t)
	g.exec(t, `UPDATE message SET deleted_at = now(), body = NULL WHERE conversation_id = $1`, conv) // the sender unsends everything
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=message", nil)
	row := glueItems(t, q)[0]
	lines := row["preview"].(map[string]any)["messages"].([]any)
	if len(lines) != 21 {
		t.Fatalf("the reported message and 10 either side: %d", len(lines))
	}
	first, last := lines[0].(map[string]any), lines[20].(map[string]any)
	if first["body"] != "line 00" || last["body"] != "line 20" || lines[10].(map[string]any)["reported"] != true || lines[10].(map[string]any)["body"] != "line 10" {
		t.Fatalf("held lines: %v ... %v", first, last)
	}
	if row["evidence_hold_until"] == nil || row["preview"].(map[string]any)["text"] == "line 10" {
		t.Fatalf("the preview shows the hold, never message text: %v", row)
	}

	// A conversation report holds its last 20 lines.
	conv2, _ := g.conversation(t, "group", []*service.Principal{bob, rita, sam}, 25)
	if st, b := g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "conversation", "subject_id": conv2, "reason": "harassment"}); st != 201 {
		t.Fatalf("conversation report: %d %v", st, b)
	}
	if n := g.count(t, `SELECT jsonb_array_length(messages) FROM evidence_hold WHERE subject_kind = 'conversation'`); n != 20 {
		t.Fatalf("last 20 lines: %d", n)
	}

	// Dismissing drops the hold and its copies.
	_, q = g.call(t, staff, "GET", "/moderation/queue?subject_kind=story", nil)
	id := glueItems(t, q)[0]["id"].(string)
	if st, b := g.call(t, staff, "POST", "/moderation/reports/"+id+"/action", map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatalf("dismiss: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold WHERE subject_kind = 'story'`); n != 0 {
		t.Fatal("a dismissed report keeps no evidence")
	}
	if _, ok := g.store.objects[held.keys[0]]; ok {
		t.Fatal("the dismissed report's copy is still in storage")
	}
}

func TestSocialRetentionSweepEndsHoldsAfterThirtyDays(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	story, _ := g.story(t, ada, "everyone", 20)
	g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"})
	var copyKey string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT object_keys[1] FROM evidence_hold`).Scan(&copyKey)
	})
	job := &sweep.Sweeper{DB: g.db, Store: g.store, Services: g.s, Now: time.Now}
	if err := job.SocialRetention(context.Background()); err != nil {
		t.Fatal(err)
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold`); n != 1 {
		t.Fatal("a hold inside its 30 days must stay")
	}
	g.exec(t, `UPDATE evidence_hold SET held_until = now() - interval '1 minute'`)
	if err := job.SocialRetention(context.Background()); err != nil {
		t.Fatal(err)
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold`); n != 0 {
		t.Fatal("an expired hold is deleted")
	}
	if _, ok := g.store.objects[copyKey]; ok {
		t.Fatal("the expired hold's copy stays in storage")
	}
	if _, ok := job.Jobs()["social_retention"]; !ok {
		t.Fatal("the job is not registered")
	}
}

func TestQueueSortsByReviewTargetThenReportCountAndTakesAFilter(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	staff := g.staff(t)
	young := g.post(t, ada, "young look", 3)
	loud := g.post(t, ada, "loud look", 3)
	quiet := g.post(t, ada, "quiet look", 3)
	scam := g.post(t, ada, "scam look", 3)
	story, _ := g.story(t, ada, "everyone", 20)

	file := func(name, kind, id, reason string) {
		who := g.person(t, name)
		if st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": reason}); st != 201 {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	file("q1", "post", quiet, "spam")
	file("l1", "post", loud, "spam")
	file("l2", "post", loud, "counterfeit")
	file("l3", "post", loud, "other")
	file("s1", "post", scam, "scam")
	file("y1", "post", young, "minor_safety")
	file("t1", "story", story, "harassment")
	// A system report has no reporter.
	g.exec(t, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, source, due_at)
		VALUES (NULL, 'account', $1, '{"text":"flagged"}', 'other', 'system', now() + interval '12 hours')`, ada.AccountID)

	if st, _ := g.call(t, g.person(t, "plain"), "GET", "/moderation/queue", nil); st != 403 {
		t.Fatalf("non-staff: %d", st)
	}
	if st, _ := g.call(t, nil, "GET", "/moderation/queue", nil); st != 401 {
		t.Fatalf("no session: %d", st)
	}
	_, q := g.call(t, staff, "GET", "/moderation/queue", nil)
	got := glueItems(t, q)
	var order []string
	for _, it := range got {
		order = append(order, it["subject_id"].(string))
	}
	// minor_safety (1 h), scam (4 h), the system flag (12 h), then the 24 h reports by report count: loud (3), then the singles.
	want := []string{young, scam, ada.AccountID, loud}
	if len(order) != 6 || strings.Join(order[:4], ",") != strings.Join(want, ",") {
		t.Fatalf("order %v want prefix %v", order, want)
	}
	if got[3]["report_count"] != float64(3) || got[2]["source"] != "system" || got[2]["reporter"] != nil {
		t.Fatalf("report_count %v, system row %v", got[3]["report_count"], got[2])
	}
	for _, it := range got {
		for _, f := range []string{"id", "subject_kind", "subject_id", "reason", "report_count", "due_at", "status", "source"} {
			if it[f] == nil {
				t.Fatalf("queue item lacks %s: %v", f, it)
			}
		}
		if it["status"] != "open" {
			t.Fatalf("only open reports so far: %v", it)
		}
	}
	// One row per subject even with three reporters.
	counts := map[string]int{}
	for _, id := range order {
		counts[id]++
	}
	if counts[loud] != 1 {
		t.Fatalf("a subject is one row: %v", order)
	}

	_, q = g.call(t, staff, "GET", "/moderation/queue?subject_kind=story", nil)
	if f := glueItems(t, q); len(f) != 1 || f[0]["subject_kind"] != "story" {
		t.Fatalf("filter: %v", f)
	}
	if st, b := g.call(t, staff, "GET", "/moderation/queue?subject_kind=banana", nil); st != 422 {
		t.Fatalf("unknown filter: %d %v", st, b)
	}
	_, q = g.call(t, staff, "GET", "/moderation/queue?limit=4", nil)
	if len(glueItems(t, q)) != 4 || q["next_cursor"] == nil {
		t.Fatalf("paging: %v", q)
	}
	_, q2 := g.call(t, staff, "GET", "/moderation/queue?limit=4&cursor="+q["next_cursor"].(string), nil)
	if len(glueItems(t, q2)) != 2 || q2["next_cursor"] != nil {
		t.Fatalf("second page: %v", q2)
	}
}

func (g *glue) act(t *testing.T, staff *service.Principal, report string, body map[string]any) (int, map[string]any) {
	t.Helper()
	return g.call(t, staff, "POST", "/moderation/reports/"+report+"/action", body)
}

func (g *glue) reportOn(t *testing.T, name, kind, id, reason string) string {
	t.Helper()
	who := g.person(t, name)
	st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": reason})
	if st != 201 {
		t.Fatalf("%s: %d %v", name, st, b)
	}
	return b["id"].(string)
}

func TestStaffActionsApplyToTheirSubjectAndSettleEveryReporter(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	staff := g.staff(t)
	post := g.post(t, ada, "ankara dress", 2)

	r1 := g.reportOn(t, "a1", "post", post, "counterfeit")
	r2 := g.reportOn(t, "a2", "post", post, "spam")
	plain := g.person(t, "plain")
	if st, _ := g.act(t, plain, r1, map[string]any{"action": "hide_post"}); st != 403 {
		t.Fatalf("non-staff: %d", st)
	}
	if st, b := g.act(t, staff, r1, map[string]any{"action": "explode"}); st != 422 {
		t.Fatalf("unknown action: %d %v", st, b)
	}
	if st, b := g.act(t, staff, r1, map[string]any{"action": "hide_story"}); st != 422 {
		t.Fatalf("hide_story on a post report: %d %v", st, b)
	}
	if st, b := g.act(t, staff, r1, map[string]any{"action": "approve_upload"}); st != 422 {
		t.Fatalf("approve_upload on a post report: %d %v", st, b)
	}
	if st, _ := g.act(t, staff, "not-a-report", map[string]any{"action": "dismiss"}); st != 404 {
		t.Fatalf("unknown report: %d", st)
	}
	st, rep := g.act(t, staff, r1, map[string]any{"action": "hide_post"})
	if st != 200 || rep["status"] != "actioned" || rep["action"] != "hide_post" || rep["actioned_by"].(map[string]any)["username"] != staff.Username || rep["actioned_at"] == nil {
		t.Fatalf("hide_post: %d %v", st, rep)
	}
	if n := g.count(t, `SELECT count(*) FROM post WHERE id = $1 AND hidden_at IS NOT NULL`, post); n != 1 {
		t.Fatal("the post is not hidden")
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE id = $1 AND status = 'actioned' AND action = 'hide_post' AND actioned_by IS NOT NULL`, r2); n != 1 {
		t.Fatal("the other reporter's report is settled with the same action")
	}
	if st, b := g.act(t, staff, r1, map[string]any{"action": "dismiss"}); st != 409 || glueErrCode(b) != "already_actioned" {
		t.Fatalf("answering twice: %d %v", st, b)
	}
	_, q := g.call(t, staff, "GET", "/moderation/queue", nil)
	for _, it := range glueItems(t, q) {
		if it["status"] == "open" {
			t.Fatalf("nothing is left open: %v", it)
		}
	}

	// Stories and events.
	story, _ := g.story(t, ada, "everyone", 20)
	rs := g.reportOn(t, "s1", "story", story, "inappropriate")
	if st, b := g.act(t, staff, rs, map[string]any{"action": "hide_post"}); st != 422 {
		t.Fatalf("hide_post on a story: %d %v", st, b)
	}
	if st, _ := g.act(t, staff, rs, map[string]any{"action": "hide_story"}); st != 200 {
		t.Fatal("hide_story")
	}
	if n := g.count(t, `SELECT count(*) FROM story_item WHERE id = $1 AND hidden_by_moderation`, story); n != 1 {
		t.Fatal("the story is not hidden")
	}
	ev := g.event(t, ada, "published")
	re := g.reportOn(t, "e1", "event", ev, "scam")
	if st, _ := g.act(t, staff, re, map[string]any{"action": "hide_event"}); st != 200 {
		t.Fatal("hide_event")
	}
	if n := g.count(t, `SELECT count(*) FROM event WHERE id = $1 AND hidden_by_moderation`, ev); n != 1 {
		t.Fatal("the event is not hidden")
	}

	// An ad.
	post2 := g.post(t, ada, "second look", 1)
	campaign, _ := g.campaign(t, ada, post2, "active")
	ra := g.reportOn(t, "ad1", "ad", campaign, "misleading_ad")
	if st, _ := g.act(t, staff, ra, map[string]any{"action": "pause_ad"}); st != 200 {
		t.Fatal("pause_ad")
	}
	if n := g.count(t, `SELECT count(*) FROM ad_campaign WHERE id = $1 AND status = 'paused' AND paused_reason = 'staff'`, campaign); n != 1 {
		t.Fatal("the campaign is not paused by staff")
	}

	// A chat message: hide_post hides it, cut_live does not apply.
	stream := g.liveStream(t, ada, "live")
	chat := g.liveComment(t, stream, g.person(t, "chatter"), "link in bio")
	rc := g.reportOn(t, "c1", "live", "live_comment:"+chat, "spam")
	if st, b := g.act(t, staff, rc, map[string]any{"action": "cut_live"}); st != 422 {
		t.Fatalf("cut_live on a chat message: %d %v", st, b)
	}
	if st, _ := g.act(t, staff, rc, map[string]any{"action": "hide_post"}); st != 200 {
		t.Fatal("hide_post on a chat message")
	}
	if n := g.count(t, `SELECT count(*) FROM live_comment WHERE id = $1 AND hidden_by_moderation`, chat); n != 1 {
		t.Fatal("the chat message is not hidden")
	}

	// A suspension.
	ru := g.reportOn(t, "u1", "account", ada.Username, "impersonation")
	if st, _ := g.act(t, staff, ru, map[string]any{"action": "suspend_account"}); st != 200 {
		t.Fatal("suspend_account")
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE id = $1 AND suspended_at IS NOT NULL`, ada.AccountID); n != 1 {
		t.Fatal("the account is not suspended")
	}
}

func TestRestrictMessagingTakesSevenOrThirtyDaysAndAConversationHasNoCulprit(t *testing.T) {
	g := glueSetup(t)
	bob := g.person(t, "bob")
	rita := g.person(t, "rita")
	sam := g.person(t, "sam")
	staff := g.staff(t)
	conv, msgs := g.conversation(t, "group", []*service.Principal{bob, rita, sam}, 4) // bob, rita, sam, bob
	reportAs := func(kind, id string) string {
		st, b := g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": "harassment"})
		if st != 201 {
			t.Fatalf("report: %d %v", st, b)
		}
		return b["id"].(string)
	}
	rm := reportAs("message", msgs[1]) // rita's line
	for name, days := range map[string]any{"no days": nil, "three days": 3, "zero": 0} {
		body := map[string]any{"action": "restrict_messaging"}
		if days != nil {
			body["days"] = days
		}
		if st, b := g.act(t, staff, rm, body); st != 422 {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	st, rep := g.act(t, staff, rm, map[string]any{"action": "restrict_messaging", "days": 7})
	if st != 200 || rep["action"] != "restrict_messaging" || rep["action_days"] != float64(7) {
		t.Fatalf("restrict: %d %v", st, rep)
	}
	p := g.refresh(t, rita)
	if p.MessagingRestrictedUntil == nil || !p.MessagingRestricted(time.Now()) || p.MessagingRestricted(time.Now().Add(8*24*time.Hour)) {
		t.Fatalf("the sender of the reported message is restricted for a window: %v", p.MessagingRestrictedUntil)
	}
	if d := time.Until(*p.MessagingRestrictedUntil); d < 6*24*time.Hour || d > 7*24*time.Hour+time.Minute {
		t.Fatalf("seven days: %v", d)
	}
	if g.refresh(t, bob).MessagingRestrictedUntil != nil || g.refresh(t, sam).MessagingRestrictedUntil != nil {
		t.Fatal("only the sender is restricted, not the reporter or the others")
	}
	// A later 30-day action extends and never shortens.
	if st, _ := g.act(t, staff, reportAs("message", msgs[1]), map[string]any{"action": "restrict_messaging", "days": 30}); st != 200 {
		t.Fatal("30 days")
	}
	if d := time.Until(*g.refresh(t, rita).MessagingRestrictedUntil); d < 29*24*time.Hour {
		t.Fatalf("thirty days: %v", d)
	}
	if st, _ := g.act(t, staff, reportAs("message", msgs[1]), map[string]any{"action": "restrict_messaging", "days": 7}); st != 200 {
		t.Fatal("7 days again")
	}
	if d := time.Until(*g.refresh(t, rita).MessagingRestrictedUntil); d < 29*24*time.Hour {
		t.Fatalf("a shorter action must not shorten a running one: %v", d)
	}

	// A conversation names no account to restrict or suspend.
	rc := reportAs("conversation", conv)
	for _, a := range []string{"restrict_messaging", "suspend_account", "hide_post"} {
		if st, b := g.act(t, staff, rc, map[string]any{"action": a, "days": 7}); st != 422 {
			t.Fatalf("%s on a conversation: %d %v", a, st, b)
		}
	}
	if st, _ := g.act(t, staff, rc, map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatal("a conversation report can be dismissed")
	}
}

func TestCuttingALiveStreamStrikesTheHostAndEndsTheChannel(t *testing.T) {
	g := glueSetup(t)
	host := g.maker(t, "host")
	staff := g.staff(t)
	stream := g.liveStream(t, host, "live")
	r := g.reportOn(t, "viewer1", "live", stream, "inappropriate")

	st, rep := g.act(t, staff, r, map[string]any{"action": "cut_live"})
	if st != 200 || rep["action"] != "cut_live" {
		t.Fatalf("cut: %d %v", st, rep)
	}
	var status, reason string
	var ended bool
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT status, ended_reason, ended_at IS NOT NULL FROM live_stream WHERE id = $1`, stream).Scan(&status, &reason, &ended)
	})
	if status != "cut" || reason != "cut" || !ended {
		t.Fatalf("stream: %s %s %v", status, reason, ended)
	}
	if n := g.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1 AND kind = 'live_cut' AND subject_id = $2`, host.AccountID, stream); n != 1 {
		t.Fatal("no strike recorded")
	}
	p := g.refresh(t, host)
	if !p.LiveSuspended(time.Now()) {
		t.Fatal("hosting is not suspended")
	}
	if d := time.Until(*p.LiveSuspendedUntil); d < 6*24*time.Hour || d > 7*24*time.Hour+time.Minute {
		t.Fatalf("seven days: %v", d)
	}
	ob := g.outbox(t, kafka.EventLiveRequested)
	if len(ob) != 1 || ob[0]["action"] != "end" || ob[0]["stream_id"] != stream || ob[0]["reason"] != "staff" {
		t.Fatalf("the channel must be asked to end: %v", ob)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE source = 'system'`); n != 0 {
		t.Fatal("one cut is not yet a review")
	}
}

func TestASecondCutWithinNinetyDaysPutsTheHostInTheStaffQueue(t *testing.T) {
	g := glueSetup(t)
	host := g.maker(t, "host")
	staff := g.staff(t)
	cut := func(name string) {
		stream := g.liveStream(t, host, "live")
		r := g.reportOn(t, name, "live", stream, "inappropriate")
		if st, b := g.act(t, staff, r, map[string]any{"action": "cut_live"}); st != 200 {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	cut("v1")
	if n := g.count(t, `SELECT count(*) FROM report WHERE source = 'system'`); n != 0 {
		t.Fatal("the first cut files nothing")
	}
	cut("v2")
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=account", nil)
	got := glueItems(t, q)
	if len(got) != 1 || got[0]["source"] != "system" || got[0]["subject_id"] != host.AccountID || got[0]["reporter"] != nil || got[0]["status"] != "open" {
		t.Fatalf("the repeat offender is in the queue: %v", got)
	}
	// A strike older than 90 days does not count.
	g.exec(t, `UPDATE account_strike SET created_at = now() - interval '91 days'`)
	g.exec(t, `DELETE FROM report WHERE source = 'system'`)
	cut("v3")
	if n := g.count(t, `SELECT count(*) FROM report WHERE source = 'system'`); n != 0 {
		t.Fatalf("one strike inside 90 days is no review: %d", n)
	}
	cut("v5")
	if n := g.count(t, `SELECT count(*) FROM report WHERE source = 'system'`); n != 1 {
		t.Fatalf("two strikes inside 90 days: %d", n)
	}
	// A stream that already ended cannot be cut.
	ended := g.liveStream(t, host, "live")
	r := g.reportOn(t, "v4", "live", ended, "inappropriate")
	g.exec(t, `UPDATE live_stream SET status = 'ended', ended_at = now(), ended_reason = 'host' WHERE id = $1`, ended)
	if st, b := g.act(t, staff, r, map[string]any{"action": "cut_live"}); st != 409 || glueErrCode(b) != "live_not_open" {
		t.Fatalf("cutting an ended stream: %d %v", st, b)
	}
}

func TestNotificationsListTheSocialKinds(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	kinds := []string{"message", "message_request", "story_reply", "event_reminder", "live_started", "ad_review", "ad_budget_used", "ad_ended", "like", "follow"}
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for _, k := range kinds {
			if _, _, err := repository.InsertNotification(ctx, tx, repository.NewNotification{AccountID: me.AccountID, Kind: k, PayloadRef: "ref-" + k, Text: k + " text"}); err != nil {
				return err
			}
		}
		_, _, err := repository.InsertNotification(ctx, tx, repository.NewNotification{AccountID: me.AccountID, Kind: "capture_result", PayloadRef: "x", Text: "push only"})
		return err
	})
	st, page := g.call(t, me, "GET", "/notifications?limit=50", nil)
	got := glueItems(t, page)
	seen := map[string]bool{}
	for _, it := range got {
		seen[it["kind"].(string)] = true
	}
	if st != 200 || len(got) != len(kinds) || seen["capture_result"] {
		raw, _ := json.Marshal(page)
		t.Fatalf("social kinds are listed and push-only kinds are not: %s", raw)
	}
	for _, k := range kinds {
		if !seen[k] {
			t.Fatalf("kind %s missing", k)
		}
	}
	other := g.person(t, "other")
	if _, p := g.call(t, other, "GET", "/notifications", nil); len(glueItems(t, p)) != 0 {
		t.Fatal("someone else's notifications")
	}
}
