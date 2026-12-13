package service_test

import (
	"fmt"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Round 5, the social domains and the story paths of messaging.

func (e *srEnv) requestsOf(t *testing.T, who *service.Principal) []map[string]any {
	t.Helper()
	r := e.call(t, who, "GET", "/api/v1/inbox?folder=requests", nil)
	if r.Status != 200 {
		t.Fatalf("requests: %d %s", r.Status, r.Raw)
	}
	return r.items(t)
}

// IMPORTANT 1: a decline answers as a request still waiting does under the
// day's cap: a direct chat and a story reply answer a pending stranger and one
// who left the sender's group alike, and a new stranger gets the cap.
func TestSecurity5DeclineLooksLikeAWaitingRequestAtTheDailyCap(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	u := srAdults(t, e, true, "pending", "left", "fresh")
	pending, left, fresh := u[0], u[1], u[2]
	friend := srAdults(t, e, false, "friend")[0]
	e.follow(t, friend, sender)
	story := map[string]string{
		pending.AccountID: e.story(t, pending, "everyone", 0),
		left.AccountID:    e.story(t, left, "everyone", 0),
		fresh.AccountID:   e.story(t, fresh, "everyone", 0),
	}
	if r := srStrangerGroup(t, e, sender, "One", pending, friend); r.Status != 201 {
		t.Fatalf("group: %d %s", r.Status, r.Raw)
	}
	group := srStrangerGroup(t, e, sender, "Two", left, friend)
	if group.Status != 201 {
		t.Fatalf("group: %d %s", group.Status, group.Raw)
	}
	if r := e.call(t, left, "DELETE", fmt.Sprintf("/api/v1/conversations/%s/members/%s", group.json(t)["id"], left.AccountID), nil); r.Status != 204 {
		t.Fatalf("leave: %d %s", r.Status, r.Raw)
	}
	// The sender has now started 20 conversations in a day.
	e.exec(t, `INSERT INTO conversation (kind, created_by) SELECT 'group', $1::uuid FROM generate_series(1, 18)`, sender.AccountID)

	direct := func(who *service.Principal) srReply {
		return e.call(t, sender, "POST", "/api/v1/conversations", map[string]any{"members": []string{who.AccountID}})
	}
	reply := func(who *service.Principal) srReply {
		return e.call(t, sender, "POST", "/api/v1/stories/"+story[who.AccountID]+"/reply", map[string]any{"body": "love it"})
	}
	for name, call := range map[string]func(*service.Principal) srReply{"a direct chat": direct, "a story reply": reply} {
		waiting, declined, brandNew := call(pending), call(left), call(fresh)
		if waiting.Status != 409 || waiting.errCode(t) != "request_pending" {
			t.Errorf("%s to someone already waiting, at the cap: %d %s, want 409 request_pending", name, waiting.Status, waiting.Raw)
		}
		if declined.Status != waiting.Status || string(declined.Raw) != string(waiting.Raw) {
			t.Errorf("%s to someone who left shows itself at the cap: %d %s against %d %s", name, declined.Status, declined.Raw, waiting.Status, waiting.Raw)
		}
		if brandNew.Status != 429 {
			t.Errorf("%s to a new stranger at the cap: %d %s, want 429", name, brandNew.Status, brandNew.Raw)
		}
	}
	for _, who := range []*service.Principal{left, fresh} {
		if n := len(e.requestsOf(t, who)); n != 0 {
			t.Errorf("%s holds %d Requests rows after the refused calls", who.Username, n)
		}
	}
}

// IMPORTANT 4: a story's audience follows its author's age band on every
// route: a reply, a report, a share into a chat and its availability there.
func TestSecurity5StoryAudienceHoldsOnEveryRoute(t *testing.T) {
	e := srSetup(t)
	ada := srAdults(t, e, true, "ada")[0]
	u := srAdults(t, e, false, "adult", "follower", "friend")
	adult, follower, friend := u[0], u[1], u[2]
	minor := e.user(t, "minor")
	story := e.story(t, ada, "everyone", 0)
	e.follow(t, follower, ada)
	// The designer posted for everyone as an adult and has since set a younger band.
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, ada.AccountID)

	if got := e.call(t, adult, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 404 {
		t.Fatalf("the surface itself answers %d for a non-follower, the test's premise is wrong", got.Status)
	}
	report := e.call(t, adult, "POST", "/api/v1/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"})
	if report.Status != 404 {
		t.Errorf("reporting a story the surface hides: %d %s, want 404", report.Status, report.Raw)
	}
	if got := e.call(t, minor, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "hello"}); got.Status != 404 {
		t.Errorf("a non-follower replying to a story the surface hides: %d %s, want 404", got.Status, got.Raw)
	}
	if n := len(e.requestsOf(t, ada)); n != 0 {
		t.Errorf("the author holds %d Requests rows from a reply they never showed", n)
	}
	if got := e.call(t, follower, "POST", "/api/v1/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"}); got.Status != 201 {
		t.Errorf("a follower reporting the story they can see: %d %s, want 201", got.Status, got.Raw)
	}

	// Sharing into a chat: a non-follower cannot, a follower can, and the one it is
	// shared with, who cannot open it, reads it as unavailable.
	shareTo := func(from, to *service.Principal) srReply {
		return e.call(t, from, "POST", "/api/v1/conversations", map[string]any{"members": []string{to.AccountID},
			"message": map[string]any{"kind": "shared_story", "shared_ref": map[string]any{"type": "story", "id": story}}})
	}
	if got := shareTo(adult, friend); got.Status != 422 {
		t.Errorf("a non-follower sharing the story: %d %s, want 422", got.Status, got.Raw)
	}
	shared := shareTo(follower, friend)
	if shared.Status != 201 {
		t.Fatalf("a follower sharing the story: %d %s", shared.Status, shared.Raw)
	}
	msgs := e.call(t, friend, "GET", "/api/v1/conversations/"+shared.json(t)["id"].(string)+"/messages", nil)
	ref, _ := msgs.items(t)[0]["shared_ref"].(map[string]any)
	if ref == nil || ref["available"] != false {
		t.Errorf("the story shared with someone who may not see it reads %v, want available false", ref)
	}
}

// IMPORTANT 1 and COMMENT 9: once a hidden request's mute has lapsed, a story
// reply reopens it as a message does, to Requests or, for a follower, to
// Primary; until then it answers as a request waiting.
func TestSecurity5StoryReplyReopensADeclinedRequestWhenTheMuteLapses(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	u := srAdults(t, e, true, "ada", "bola")
	ada, bola := u[0], u[1]
	for name, who := range map[string]*service.Principal{"a stranger": ada, "a follower of the sender": bola} {
		story := e.story(t, who, "everyone", 0)
		reply := func() srReply {
			return e.call(t, sender, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "love it"})
		}
		if r := reply(); r.Status != 201 {
			t.Fatalf("%s: the first reply: %d %s", name, r.Status, r.Raw)
		}
		conv := e.requestsOf(t, who)[0]["id"].(string)
		if r := e.call(t, who, "POST", "/api/v1/conversations/"+conv+"/decline", nil); r.Status != 204 {
			t.Fatalf("%s: decline: %d %s", name, r.Status, r.Raw)
		}
		waiting := reply()
		if waiting.Status != 409 || waiting.errCode(t) != "request_pending" {
			t.Fatalf("%s: a reply under a live mute: %d %s, want 409 request_pending", name, waiting.Status, waiting.Raw)
		}
		e.exec(t, `UPDATE message_mute SET until = now() - interval '1 minute' WHERE account_id = $1 AND muted_id = $2`, who.AccountID, sender.AccountID)
		e.exec(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, conv, who.AccountID)
		if who == bola {
			e.follow(t, bola, sender) // the recipient now follows the sender
		}
		if r := reply(); r.Status != 201 {
			t.Fatalf("%s: a reply once the mute lapsed: %d %s, want 201", name, r.Status, r.Raw)
		}
		state := map[bool]string{false: "requested", true: "active"}[who == bola]
		var got string
		e.scan(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, &got, conv, who.AccountID)
		if got != state {
			t.Errorf("%s: the recipient's row is %q after the reopening reply, want %q", name, got, state)
		}
		if n := e.scalar(t, `SELECT count(*) FROM message_mute WHERE account_id = $1 AND muted_id = $2`, who.AccountID, sender.AccountID); n != 0 {
			t.Errorf("%s: the lapsed mute is still held", name)
		}
		if n := e.scalar(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND declined_at IS NOT NULL`, conv); n != 0 {
			t.Errorf("%s: the reopened chat still holds a declined row", name)
		}
	}
}
