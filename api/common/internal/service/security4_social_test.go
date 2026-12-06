package service_test

import (
	"fmt"
	"sync"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Round 4, the social domains.

// A mute or a decline answers a story reply as a request still waiting does,
// byte for byte, so a sender never learns they were declined.
func TestSecurity4StoryReplyShowsNoMuteOrDecline(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	u := srAdults(t, e, true, "pending", "muted", "declined")
	pending, muted, declined := u[0], u[1], u[2]
	reply := func(author *service.Principal) srReply {
		return e.call(t, sender, "POST", "/api/v1/stories/"+e.story(t, author, "everyone", 0)+"/reply", map[string]any{"body": "love it"})
	}
	if r := reply(pending); r.Status != 201 {
		t.Fatalf("first reply: %d %s", r.Status, r.Raw)
	}
	waiting := e.call(t, sender, "POST", "/api/v1/stories/"+e.story(t, pending, "everyone", 0)+"/reply", map[string]any{"body": "again"})
	e.exec(t, `INSERT INTO message_mute (account_id, muted_id, until) VALUES ($1, $2, now() + interval '30 days')`, muted.AccountID, sender.AccountID)
	mute := reply(muted)

	e.exec(t, `INSERT INTO message_mute (account_id, muted_id, until) VALUES ($1, $2, now() - interval '1 minute')`, declined.AccountID, sender.AccountID)
	conv := e.call(t, sender, "POST", "/api/v1/conversations", map[string]any{"members": []string{declined.AccountID},
		"message": map[string]any{"kind": "text", "body": "hello"}}).json(t)["id"]
	e.exec(t, `UPDATE conversation_member SET state = 'left', left_at = now() - interval '2 days' WHERE conversation_id = $1 AND account_id = $2`, conv, declined.AccountID)
	hidden := reply(declined)

	for name, got := range map[string]srReply{"a mute": mute, "a declined row": hidden} {
		if got.Status != 409 || got.errCode(t) != "request_pending" {
			t.Errorf("%s: %d %s, want 409 request_pending", name, got.Status, got.Raw)
		}
		if string(got.Raw) != string(waiting.Raw) {
			t.Errorf("%s shows itself: %s against %s", name, got.Raw, waiting.Raw)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM message WHERE kind = 'story_reply' AND sender_id = $1`, sender.AccountID); n != 1 {
		t.Fatalf("%d story replies stored, want 1", n)
	}
}

// Story replies hold the one request per stranger, with groups and direct
// messages, under parallel calls.
func TestSecurity4ConcurrentStoryRepliesDirectsAndGroupsLeaveOneRequest(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	friend := srAdults(t, e, false, "friend")[0]
	e.follow(t, friend, sender)
	for round := 0; round < 3; round++ {
		stranger := srAdults(t, e, true, fmt.Sprintf("stranger%d", round))[0]
		story := e.story(t, stranger, "everyone", 0)
		e.call(t, sender, "GET", "/api/v1/inbox/unread", nil) // the session token is read once, before the parallel calls
		var wg sync.WaitGroup
		start := make(chan struct{})
		for i := 0; i < 9; i++ {
			wg.Add(1)
			go func() {
				defer wg.Done()
				<-start
				switch i % 3 {
				case 0:
					e.call(t, sender, "POST", "/api/v1/conversations", map[string]any{"members": []string{stranger.AccountID},
						"message": map[string]any{"kind": "text", "body": "hi"}})
				case 1:
					e.call(t, sender, "POST", "/api/v1/conversations", map[string]any{"members": []string{stranger.AccountID, friend.AccountID},
						"title": fmt.Sprintf("G%d", i), "message": map[string]any{"kind": "text", "body": "hello"}})
				default:
					e.call(t, sender, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "love it"})
				}
			}()
		}
		close(start)
		wg.Wait()
		n := e.scalar(t, `SELECT count(*) FROM conversation_member WHERE account_id = $1 AND added_by = $2 AND state = 'requested'`, stranger.AccountID, sender.AccountID)
		if n != 1 {
			t.Fatalf("round %d: the stranger holds %d requests from one sender, want 1", round, n)
		}
	}
}

// The cooldown after a removal holds for a story reply too.
func TestSecurity4StoryReplyHonoursTheReAddCooldown(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	stranger := srAdults(t, e, true, "stranger")[0]
	friend := srAdults(t, e, false, "friend")[0]
	e.follow(t, friend, sender)
	story := e.story(t, stranger, "everyone", 0)
	group := srStrangerGroup(t, e, sender, "G", stranger, friend).json(t)["id"]
	if r := e.call(t, sender, "DELETE", fmt.Sprintf("/api/v1/conversations/%s/members/%s", group, stranger.AccountID), nil); r.Status != 204 {
		t.Fatalf("remove: %d %s", r.Status, r.Raw)
	}
	got := e.call(t, sender, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "love it"})
	if got.Status != 429 {
		t.Fatalf("a story reply to someone just removed: %d %s, want 429", got.Status, got.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM conversation_member WHERE account_id = $1 AND state = 'requested'`, stranger.AccountID); n != 0 {
		t.Fatalf("the removed stranger holds %d requests", n)
	}
}

// #18 siblings: a report subject is read only where the surface itself shows it.
func TestSecurity4ReportSubjectsFollowEachSurfacesVisibility(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam, viewer := g.person(t, "sam"), g.person(t, "viewer")
	post := g.post(t, ada, "ankara dress", 2)
	comment := g.comment(t, sam, post, "hello from sam", nil)
	stream := g.liveStream(t, ada, "live")
	liveComment := g.liveComment(t, stream, sam, "lovely hem")
	event := g.event(t, ada, "published")
	report := func(kind, id string) int {
		st, _ := g.call(t, viewer, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": "spam"})
		return st
	}
	subjects := map[string]func() int{
		"comment":      func() int { return report("comment", comment) },
		"live comment": func() int { return report("live", "live_comment:"+liveComment) },
		"live":         func() int { return report("live", stream) },
		"event":        func() int { return report("event", event) },
	}
	surfaces := map[string]func() int{
		"comment": func() int { st, _ := g.call(t, viewer, "GET", "/posts/"+post+"/comments", nil); return st },
		"live comment": func() int {
			st, _ := g.call(t, viewer, "GET", "/live/"+stream+"/comments", nil)
			return st
		},
		"live":  func() int { st, _ := g.call(t, viewer, "GET", "/live/"+stream, nil); return st },
		"event": func() int { st, _ := g.call(t, viewer, "GET", "/events/"+event, nil); return st },
	}
	// An unaffected viewer may report each one. The reports are dismissed by a new
	// reporter below, so each subject is reported by a different account.
	check := func(when string, wantHidden bool) {
		t.Helper()
		for name, surface := range surfaces {
			hidden := surface() == 404
			if hidden != wantHidden {
				t.Fatalf("%s: the %s surface answers %v, test setup is wrong", when, name, !hidden)
			}
		}
	}
	check("visible", false)
	viewer = g.person(t, "viewer-visible")
	for name, call := range subjects {
		if st := call(); st != 201 {
			t.Errorf("%s: reporting a visible subject: %d, want 201", name, st)
		}
	}

	// The post's owner is suspended: the comment, the live stream and the event stay hidden everywhere.
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, ada.AccountID)
	viewer = g.person(t, "viewer-suspended")
	check("the owner suspended", true)
	for name, call := range subjects {
		if st := call(); st != 404 {
			t.Errorf("%s: reporting a subject whose surface is hidden by the owner's suspension: %d, want 404", name, st)
		}
	}
	g.exec(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, ada.AccountID)

	// A live comment by a suspended author is not in the room's list, so it is not reportable.
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, sam.AccountID)
	viewer = g.person(t, "viewer-author")
	if st := report("live", "live_comment:"+liveComment); st != 404 {
		t.Errorf("reporting a live comment by a suspended author: %d, want 404", st)
	}
}
