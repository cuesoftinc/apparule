package service_test

import (
	"fmt"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// blockedPairCall is one thing a person may try on another's account or
// content. refused is the code every refusal answers with under a block.
type blockedPairCall struct {
	name    string
	refused string
	call    func(t *testing.T, g *glue, actor, owner *service.Principal, post string) (int, map[string]any)
}

// blockedPairCalls is the rule of flows/trust-safety.md §3 as one list: with a
// block either way, the actor cannot read the owner's profile, list or posts,
// cannot follow, like, save, share, repost, comment, request, report or
// message them, and every refusal reads as nothing there (a block is never
// revealed); messaging answers its one code.
var blockedPairCalls = []blockedPairCall{
	{"read the profile", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username, nil)
	}},
	{"list the profile's looks", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/posts", nil)
	}},
	{"list the profile's followers", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/followers", nil)
	}},
	{"list the profile's reposts", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/reposts", nil)
	}},
	{"read a look", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "GET", "/posts/"+post, nil)
	}},
	{"read its comments", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "GET", "/posts/"+post+"/comments", nil)
	}},
	{"follow", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/follows/"+o.Username, nil)
	}},
	{"like", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/like", nil)
	}},
	{"save", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/save", nil)
	}},
	{"share", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/share", nil)
	}},
	{"repost", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/repost", nil)
	}},
	{"comment", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/comments", map[string]any{"body": "lovely work"})
	}},
	{"request an outfit", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/requests", map[string]any{
			"session_id": "00000000-0000-4000-8000-000000000001",
			"delivery": map[string]any{"recipient_name": "A", "phone": "+10000000000", "line1": "1 Road",
				"city": "City", "state": "State", "country": "US"},
		})
	}},
	{"report the account", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": o.Username, "reason": "spam"})
	}},
	{"report a look", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/reports", map[string]any{"subject_kind": "post", "subject_id": post, "reason": "spam"})
	}},
	{"message", "messaging_unavailable", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/conversations", map[string]any{"members": []string{o.AccountID}})
	}},
}

// TestABlockedPairCanDoNothingToEachOther runs every call of the rule both
// ways. Each call first answers something other than its refusal while the
// pair is clear, so a refusal later is the block and not a wrong route.
func TestABlockedPairCanDoNothingToEachOther(t *testing.T) {
	g := glueSetup(t)
	blocker := g.maker(t, "ada")
	blocked := g.maker(t, "bola")
	posts := map[string]string{
		blocker.AccountID: g.post(t, blocker, "ada look", 2),
		blocked.AccountID: g.post(t, blocked, "bola look", 1),
	}
	ways := []struct {
		name         string
		actor, owner *service.Principal
	}{
		{"the blocked account on the blocker", blocked, blocker},
		{"the blocker on the blocked account", blocker, blocked},
	}

	for _, w := range ways {
		for _, c := range blockedPairCalls {
			st, body := c.call(t, g, w.actor, w.owner, posts[w.owner.AccountID])
			if st == 404 || glueErrCode(body) == c.refused {
				t.Fatalf("%s, before any block, %s: %d %v", w.name, c.name, st, body)
			}
		}
	}
	// Before the block each side's feed lists the other's look, so its absence
	// later is the block and not a feed that never listed it.
	for _, who := range []*service.Principal{blocker, blocked} {
		if n := otherLooksIn(t, g, who, posts); n != 1 {
			t.Fatalf("%s's feed lists %d of the other side's looks before the block, want 1", who.Username, n)
		}
	}

	if st, body := g.call(t, blocker, "POST", "/blocks/"+blocked.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, body)
	}
	checked := 0
	for _, w := range ways {
		for _, c := range blockedPairCalls {
			st, body := c.call(t, g, w.actor, w.owner, posts[w.owner.AccountID])
			if code := glueErrCode(body); code != c.refused {
				t.Errorf("%s, %s: %d %v, want %s", w.name, c.name, st, body, c.refused)
			}
			checked++
		}
	}
	if want := 2 * len(blockedPairCalls); checked != want || checked == 0 {
		t.Fatalf("checked %d calls, want %d", checked, want)
	}

	// Neither side's feed carries the other.
	for _, who := range []*service.Principal{blocker, blocked} {
		if n := otherLooksIn(t, g, who, posts); n != 0 {
			t.Errorf("%s's feed shows %d of the other side's looks", who.Username, n)
		}
	}

	if st, body := g.call(t, blocker, "DELETE", "/blocks/"+blocked.Username, nil); st != 204 {
		t.Fatalf("unblock: %d %v", st, body)
	}
	for _, w := range ways {
		if st, body := g.call(t, w.actor, "GET", "/profiles/"+w.owner.Username, nil); st != 200 {
			t.Errorf("%s, after the unblock, reads the profile: %d %v", w.name, st, body)
		}
	}
}

// otherLooksIn counts the looks of posts not by [who] that [who]'s For You
// feed lists.
func otherLooksIn(t *testing.T, g *glue, who *service.Principal, posts map[string]string) int {
	t.Helper()
	st, feed := g.call(t, who, "GET", "/feed?tab=for_you", nil)
	if st != 200 {
		t.Fatalf("%s's feed: %d %v", who.Username, st, feed)
	}
	n := 0
	for _, id := range glueIDs(glueItems(t, feed)) {
		for owner, post := range posts {
			if id == post && owner != who.AccountID {
				n++
			}
		}
	}
	return n
}

// blockRows reads the staff queue's blocked rows on [subject].
func blockRows(t *testing.T, g *glue, staff *service.Principal, subject string) []map[string]any {
	t.Helper()
	st, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=account&limit=100", nil)
	if st != 200 {
		t.Fatalf("queue: %d %v", st, q)
	}
	var rows []map[string]any
	for _, it := range glueItems(t, q) {
		if it["reason"] == "blocked" && it["subject_id"] == subject {
			rows = append(rows, it)
		}
	}
	return rows
}

// TestABlockTellsStaffAndNotTheBlockedAccount: Apple 1.2 asks that a block
// notifies the developer. A new block files one row in the staff queue (who
// blocked whom, from which content); the blocked account is told nothing and
// the blocker's own reads do not change.
func TestABlockTellsStaffAndNotTheBlockedAccount(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	cara := g.maker(t, "cara")
	staff := g.staff(t)
	look := g.post(t, bola, "bola look", 1)
	notes := func(who *service.Principal) int {
		return g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1`, who.AccountID)
	}
	before := notes(bola)
	if n := len(blockRows(t, g, staff, bola.AccountID)); n != 0 {
		t.Fatalf("no block yet, %d rows", n)
	}

	if st, b := g.call(t, ada, "POST", "/blocks/"+bola.Username, map[string]any{"from_kind": "post", "from_id": look}); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	rows := blockRows(t, g, staff, bola.AccountID)
	if len(rows) != 1 {
		t.Fatalf("one block files one staff row, got %v", rows)
	}
	row := rows[0]
	reporter, _ := row["reporter"].(map[string]any)
	if reporter == nil || reporter["username"] != ada.Username || row["source"] != "user" || row["status"] != "open" ||
		row["detail"] != "Blocked from post "+look {
		t.Fatalf("the row names who blocked whom and from where: %v", row)
	}
	if got := notes(bola); got != before {
		t.Fatalf("the blocked account is told nothing: %d notifications, had %d", got, before)
	}
	// The blocker's own list is the block alone.
	_, list := g.call(t, ada, "GET", "/blocks", nil)
	if items := glueItems(t, list); len(items) != 1 {
		t.Fatalf("the blocker's list is the one block: %v", items)
	}

	// The same block again, or a re-block while the row is open, adds nothing.
	g.call(t, ada, "POST", "/blocks/"+bola.Username, nil)
	g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil)
	g.call(t, ada, "POST", "/blocks/"+bola.Username, nil)
	if n := len(blockRows(t, g, staff, bola.AccountID)); n != 1 {
		t.Fatalf("one open row per pair, got %d", n)
	}

	// The row is not a report the blocker made: after an unblock, a report on
	// the account is filed as its own row.
	g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil)
	st, rep := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": bola.Username, "reason": "spam"})
	if st != 201 || rep["reason"] != "spam" {
		t.Fatalf("a report after the block is its own: %d %v", st, rep)
	}

	// A block with no body names no source; an unknown source is left out.
	if st, b := g.call(t, cara, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block without a source: %d %v", st, b)
	}
	if st, b := g.call(t, ada, "POST", "/blocks/"+cara.Username, map[string]any{"from_kind": "nonsense", "from_id": "x"}); st != 204 {
		t.Fatalf("block with an unknown source: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND detail = 'Blocked'`); n != 2 {
		t.Fatalf("two blocks with no source the queue can name, got %d", n)
	}
}

// TestABlockNamesOnlyContentTheBlockedAccountOwns: the staff row's "from
// which content" is the blocked account's own content the blocker could see,
// never a source the blocker typed. A made-up id, a third person's look or
// another account reads "Blocked", and the block itself always goes through.
func TestABlockNamesOnlyContentTheBlockedAccountOwns(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	cara := g.maker(t, "cara")
	staff := g.staff(t)
	bolaLook := g.post(t, bola, "bola look", 1)
	caraLook := g.post(t, cara, "cara look", 1)
	bolaLine := g.comment(t, bola, caraLook, "bola on cara's look", nil)

	detail := func(blocker *service.Principal, from map[string]any) string {
		t.Helper()
		if st, b := g.call(t, blocker, "POST", "/blocks/"+bola.Username, from); st != 204 {
			t.Fatalf("block from %v: %d %v", from, st, b)
		}
		rows := blockRows(t, g, staff, bola.AccountID)
		var got string
		for _, r := range rows {
			if rep, _ := r["reporter"].(map[string]any); rep != nil && rep["username"] == blocker.Username {
				got, _ = r["detail"].(string)
			}
		}
		g.call(t, blocker, "DELETE", "/blocks/"+bola.Username, nil)
		g.exec(t, `DELETE FROM report WHERE reason = 'blocked'`)
		return got
	}

	cases := []struct {
		name string
		from map[string]any
		want string
	}{
		{"bola's own look", map[string]any{"from_kind": "post", "from_id": bolaLook}, "Blocked from post " + bolaLook},
		{"bola's comment", map[string]any{"from_kind": "comment", "from_id": bolaLine}, "Blocked from comment " + bolaLine},
		{"bola's profile", map[string]any{"from_kind": "account", "from_id": bola.Username}, "Blocked from the profile"},
		{"cara's look, not bola's", map[string]any{"from_kind": "post", "from_id": caraLook}, "Blocked"},
		{"cara's profile, not bola's", map[string]any{"from_kind": "account", "from_id": cara.Username}, "Blocked"},
		{"a look that does not exist", map[string]any{"from_kind": "post", "from_id": "0b6d2b7e-6f5e-4b8e-9a43-5d2f1c0e9a11"}, "Blocked"},
		{"free text", map[string]any{"from_kind": "post", "from_id": "staff, this person is a scammer"}, "Blocked"},
		{"a live line that does not exist", map[string]any{"from_kind": "live", "from_id": "live_comment:0b6d2b7e-6f5e-4b8e-9a43-5d2f1c0e9a11"}, "Blocked"},
	}
	for _, c := range cases {
		if got := detail(ada, c.from); got != c.want {
			t.Errorf("%s: the staff row reads %q, want %q", c.name, got, c.want)
		}
	}
}

// TestBlockSignalsAreBoundedAndSkipDepartingAccounts: blocking never stops,
// but one account files at most blockSignalsPerHour staff rows an hour, as it
// may file reportsPerHour reports, and an account on its way out files none,
// so blocks cannot flood the 24-hour queue past what reports may.
func TestBlockSignalsAreBoundedAndSkipDepartingAccounts(t *testing.T) {
	g := glueSetup(t)
	mr := miniredis.RunT(t)
	g.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	ada := g.person(t, "ada")
	const limit = 20
	for i := 0; i < limit+5; i++ {
		other := g.person(t, fmt.Sprintf("other%02d", i))
		if st, b := g.call(t, ada, "POST", "/blocks/"+other.Username, nil); st != 204 {
			t.Fatalf("block %d refused: %d %v", i, st, b)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM block WHERE blocker_id = $1`, ada.AccountID); n != limit+5 {
		t.Fatalf("every block lands, got %d of %d", n, limit+5)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND reporter_id = $1`, ada.AccountID); n != limit {
		t.Fatalf("staff rows are bounded at %d an hour, got %d", limit, n)
	}

	leaving := g.person(t, "leaving")
	g.exec(t, `UPDATE account SET deletion_state = 'deletion_pending', deletion_requested_at = now() WHERE id = $1`, leaving.AccountID)
	target := g.person(t, "target")
	if st, b := g.call(t, leaving, "POST", "/blocks/"+target.Username, nil); st != 204 {
		t.Fatalf("an account on its way out still blocks: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM block WHERE blocker_id = $1`, leaving.AccountID); n != 1 {
		t.Fatalf("the departing account's block lands, got %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND reporter_id = $1`, leaving.AccountID); n != 0 {
		t.Fatalf("an account on its way out files no staff row, got %d", n)
	}
}

// TestAStaffDecisionTellsEveryReporter: Report Sent promises "We will review
// this ... and let you know what we decide". Once staff act, every person
// whose report the decision answers gets one report_update; the reported
// account and a blocker whose row the decision closed are told nothing.
func TestAStaffDecisionTellsEveryReporter(t *testing.T) {
	g := glueSetup(t)
	bola := g.maker(t, "bola")
	ada := g.person(t, "ada")
	cara := g.person(t, "cara")
	dayo := g.person(t, "dayo")
	staff := g.staff(t)
	look := g.post(t, bola, "bola look", 1)
	updates := func(who *service.Principal) []string {
		t.Helper()
		_, list := g.call(t, who, "GET", "/notifications", nil)
		var out []string
		for _, n := range glueItems(t, list) {
			if n["kind"] == "report_update" {
				out = append(out, n["text"].(string))
			}
		}
		return out
	}
	report := func(who *service.Principal, kind, id string) string {
		t.Helper()
		st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": "inappropriate"})
		if st != 201 {
			t.Fatalf("report: %d %v", st, b)
		}
		return b["id"].(string)
	}
	act := func(id, action string) {
		t.Helper()
		if st, b := g.call(t, staff, "POST", "/moderation/reports/"+id+"/action", map[string]any{"action": action}); st != 200 {
			t.Fatalf("%s: %d %v", action, st, b)
		}
	}

	first := report(ada, "post", look)
	report(cara, "post", look)
	if got := updates(ada); len(got) != 0 {
		t.Fatalf("nothing is decided yet: %v", got)
	}
	act(first, "hide_post")
	for _, who := range []*service.Principal{ada, cara} {
		got := updates(who)
		if len(got) != 1 || got[0] != "We acted on the post you reported" {
			t.Fatalf("%s is told the decision once: %v", who.Username, got)
		}
	}
	if got := updates(bola); len(got) != 0 {
		t.Fatalf("the reported account is not sent a reporter's update: %v", got)
	}

	// A dismissal says so; a blocker whose staff row it closes was never a reporter.
	if st, b := g.call(t, dayo, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	profile := report(cara, "account", bola.Username)
	act(profile, "dismiss")
	if got := updates(cara); len(got) != 2 || got[0] != "The profile you reported broke no rules" {
		t.Fatalf("the dismissal reaches the reporter: %v", got)
	}
	if got := updates(dayo); len(got) != 0 {
		t.Fatalf("a block is not a report, so the blocker is not told: %v", got)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND reporter_id = $1 AND status = 'open'`, dayo.AccountID); n != 1 {
		t.Fatalf("a report's decision leaves the block row open as its own queue row, got %d open", n)
	}
}

// subjectRows are the open queue rows on an account, by reason.
func subjectRows(t *testing.T, g *glue, staff *service.Principal, subject string) map[string]map[string]any {
	t.Helper()
	st, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=account&limit=100", nil)
	if st != 200 {
		t.Fatalf("queue: %d %v", st, q)
	}
	rows := map[string]map[string]any{}
	for _, it := range glueItems(t, q) {
		if it["subject_id"] == subject && it["status"] == "open" {
			if _, dup := rows[it["reason"].(string)]; dup {
				t.Fatalf("two open rows read %q on one subject: %v", it["reason"], it)
			}
			rows[it["reason"].(string)] = it
		}
	}
	return rows
}

// TestABlockRowNeverStandsForAReport: the queue shows one row per subject,
// and a block's staff row is its own. Whichever came first, staff see both
// the report (with its reporters counted) and who blocked whom from where;
// dismissing the block settles no one's report and tells the reporter
// nothing, and a report's decision leaves the block row standing.
func TestABlockRowNeverStandsForAReport(t *testing.T) {
	g := glueSetup(t)
	bola := g.maker(t, "bola")
	femi := g.maker(t, "femi")
	cara := g.person(t, "cara")
	dayo := g.person(t, "dayo")
	staff := g.staff(t)
	updates := func(who *service.Principal) int {
		return g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'report_update'`, who.AccountID)
	}
	act := func(id, action string) {
		t.Helper()
		if st, b := g.call(t, staff, "POST", "/moderation/reports/"+id+"/action", map[string]any{"action": action}); st != 200 {
			t.Fatalf("%s: %d %v", action, st, b)
		}
	}
	block := func(who, whom *service.Principal) {
		t.Helper()
		if st, b := g.call(t, who, "POST", "/blocks/"+whom.Username, map[string]any{"from_kind": "account", "from_id": whom.Username}); st != 204 {
			t.Fatalf("block: %d %v", st, b)
		}
	}
	report := func(who, whom *service.Principal) {
		t.Helper()
		if st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": whom.Username, "reason": "harassment"}); st != 201 {
			t.Fatalf("report: %d %v", st, b)
		}
	}

	// The block first, then a report: two rows, each counting its own.
	block(dayo, bola)
	report(cara, bola)
	rows := subjectRows(t, g, staff, bola.AccountID)
	blocked, harassment := rows["blocked"], rows["harassment"]
	if len(rows) != 2 || blocked == nil || harassment == nil {
		t.Fatalf("staff see the block and the report as two rows: %v", rows)
	}
	if blocked["report_count"] != float64(1) || harassment["report_count"] != float64(1) {
		t.Fatalf("each row counts its own people: blocked %v, harassment %v", blocked["report_count"], harassment["report_count"])
	}
	act(blocked["id"].(string), "dismiss")
	if n := updates(cara); n != 0 {
		t.Fatalf("dismissing a block tells the reporter nothing, got %d updates", n)
	}
	rows = subjectRows(t, g, staff, bola.AccountID)
	if len(rows) != 1 || rows["harassment"] == nil || rows["harassment"]["id"] != harassment["id"] {
		t.Fatalf("the report is still open for staff after the block is dismissed: %v", rows)
	}

	// A report first, then a block: the block's who, whom and from still show.
	report(cara, femi)
	block(dayo, femi)
	rows = subjectRows(t, g, staff, femi.AccountID)
	blocked = rows["blocked"]
	if len(rows) != 2 || blocked == nil || rows["harassment"] == nil {
		t.Fatalf("a block after a report is its own row: %v", rows)
	}
	reporter, _ := blocked["reporter"].(map[string]any)
	if reporter == nil || reporter["username"] != dayo.Username || blocked["detail"] != "Blocked from the profile" {
		t.Fatalf("the block row names who blocked whom from where: %v", blocked)
	}
	act(rows["harassment"]["id"].(string), "dismiss")
	if n := updates(cara); n != 1 {
		t.Fatalf("the reporter hears the decision on her report once, got %d", n)
	}
	rows = subjectRows(t, g, staff, femi.AccountID)
	if len(rows) != 1 || rows["blocked"] == nil {
		t.Fatalf("the report's decision leaves the block row for staff: %v", rows)
	}
}

// TestNoOneFilesABlockedReport: `blocked` is the reason only a block's staff
// signal carries (flows/trust-safety.md §3). The database accepts it since
// migration 0079, so the reasons a person may file are the only guard.
func TestNoOneFilesABlockedReport(t *testing.T) {
	g := glueSetup(t)
	ada := g.person(t, "ada")
	bola := g.maker(t, "bola")
	st, b := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": bola.Username, "reason": "blocked"})
	if st != 400 && st != 422 {
		t.Fatalf("a person cannot file a blocked report: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reporter_id = $1`, ada.AccountID); n != 0 {
		t.Fatalf("no row is filed, got %d", n)
	}
	// The same call with a reason a person may file goes through.
	if st, b := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": bola.Username, "reason": "spam"}); st != 201 {
		t.Fatalf("a spam report is filed: %d %v", st, b)
	}
}

// TestARepeatedBlockFilesNoNewSignal: POST /blocks for an account already
// blocked changes nothing, so it files no staff row even once staff have
// closed the row the block filed; only a new block (after an unblock) does.
func TestARepeatedBlockFilesNoNewSignal(t *testing.T) {
	g := glueSetup(t)
	ada := g.person(t, "ada")
	bola := g.maker(t, "bola")
	staff := g.staff(t)
	signals := func() int {
		return g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND reporter_id = $1`, ada.AccountID)
	}
	if st, b := g.call(t, ada, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	rows := blockRows(t, g, staff, bola.AccountID)
	if len(rows) != 1 {
		t.Fatalf("one block files one row, got %v", rows)
	}
	if st, b := g.call(t, staff, "POST", "/moderation/reports/"+rows[0]["id"].(string)+"/action", map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatalf("dismiss: %d %v", st, b)
	}
	if st, b := g.call(t, ada, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("the repeated block still answers: %d %v", st, b)
	}
	if n := signals(); n != 1 {
		t.Fatalf("a block that changed nothing files nothing, got %d rows", n)
	}
	g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil)
	if st, b := g.call(t, ada, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block again: %d %v", st, b)
	}
	if n := signals(); n != 2 {
		t.Fatalf("a new block after an unblock files its own row, got %d rows", n)
	}
}
