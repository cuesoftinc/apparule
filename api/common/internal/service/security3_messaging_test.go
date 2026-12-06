package service_test

import (
	"fmt"
	"strings"
	"testing"
)

// Round 3 of the security review, messaging: every finding through the real
// router and session middleware on the embedded Postgres.

func (c *chat) requests(t *testing.T, u *chatUser) int {
	t.Helper()
	status, out := c.do(t, u, "GET", "/inbox?folder=requests", nil)
	if status != 200 {
		t.Fatalf("requests: %d %v", status, out)
	}
	return len(items(t, out))
}

func (c *chat) direct(t *testing.T, from, to *chatUser, text string) (int, map[string]any) {
	t.Helper()
	return c.do(t, from, "POST", "/conversations", map[string]any{
		"members": []string{to.AccountID}, "message": map[string]any{"kind": "text", "body": text}})
}

func (c *chat) strangerGroup(t *testing.T, owner *chatUser, title string, members ...*chatUser) (int, map[string]any) {
	t.Helper()
	ids := make([]string, len(members))
	for i, m := range members {
		ids[i] = m.AccountID
	}
	return c.do(t, owner, "POST", "/conversations", map[string]any{
		"members": ids, "title": title, "message": map[string]any{"kind": "text", "body": "hello " + title}})
}

// #13: a stranger already in the sender's group request is not given a second
// Requests row by a direct message.
func TestSecurity3DirectMessageHonoursAnOpenRequest(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend")
	stranger, friend := u[0], u[1]
	c.follow(t, friend, owner)
	c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "G",
		"message": map[string]any{"kind": "text", "body": "first"}})
	status, out := c.direct(t, owner, stranger, "direct too")
	if status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("a direct message to someone already in a request of the sender's: %d %v, want 409 request_pending", status, out)
	}
	if n := c.requests(t, stranger); n != 1 {
		t.Fatalf("the stranger holds %d Requests rows from one sender, want 1", n)
	}
}

// #13: declining mutes the sender for direct messages as it does for groups,
// and a mute answers exactly as a request still waiting does.
func TestSecurity3DirectMessageHonoursAMute(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "declined", "friend", "pending")
	declined, friend, pending := u[0], u[1], u[2]
	c.follow(t, friend, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{declined.AccountID, friend.AccountID}, "title": "G"}), "id")
	c.mustDo(t, 204, declined, "POST", "/conversations/"+group+"/decline", nil)
	c.open(t, owner, pending, "hello")

	muted, mutedOut := c.direct(t, owner, declined, "let me in")
	waiting, waitingOut := c.direct(t, owner, pending, "let me in")
	if muted != 409 || errCode(mutedOut) != "request_pending" {
		t.Fatalf("a direct message to someone who declined the sender: %d %v, want 409 request_pending", muted, mutedOut)
	}
	if muted != waiting || fmt.Sprint(mutedOut) != fmt.Sprint(waitingOut) {
		t.Fatalf("the mute shows itself: %d %v against %d %v", muted, mutedOut, waiting, waitingOut)
	}
	if n := c.requests(t, declined); n != 0 {
		t.Fatalf("the person who declined holds %d new Requests rows", n)
	}
}

// #13: removing a stranger and adding them back, or into a new group, is held
// to one go an hour for each sender and stranger.
func TestSecurity3ReAddOfAStrangerHasACooldown(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend")
	stranger, friend := u[0], u[1]
	c.follow(t, friend, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "Fittings"}), "id")
	c.pings.take()
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	for i := 0; i < 20; i++ {
		status, out := c.do(t, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
		if status != 429 {
			t.Fatalf("re-add %d straight after removal: %d %v, want 429", i, status, out)
		}
	}
	if status, out := c.strangerGroup(t, owner, "Fresh start", stranger, friend); status != 429 {
		t.Fatalf("a new group with the stranger just removed: %d %v, want 429", status, out)
	}
	for _, p := range c.pings.take() {
		for _, a := range p.accounts {
			if a == stranger.AccountID && p.conversation != group {
				t.Fatalf("the stranger was pinged for another conversation: %+v", p)
			}
		}
	}
	// The hour passes: one re-add is allowed, then the cooldown starts again.
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
	c.mustDo(t, 200, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	if status, out := c.do(t, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}}); status != 429 {
		t.Fatalf("a second re-add inside the hour: %d %v, want 429", status, out)
	}
}

// #13: strangers reached by group and by direct message share one cap of 10 an hour.
func TestSecurity3DirectAndGroupStrangersShareOneHourlyCap(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	names := make([]string, 12)
	for i := range names {
		names[i] = fmt.Sprintf("s%d", i)
	}
	crowd := c.adults(t, names...)
	if status, out := c.strangerGroup(t, owner, "Six", crowd[:6]...); status != 201 {
		t.Fatalf("a group of 6 strangers: %d %v", status, out)
	}
	opened := 0
	for _, s := range crowd[6:] {
		status, out := c.direct(t, owner, s, "hi")
		if status == 201 {
			opened++
			continue
		}
		if status != 429 {
			t.Fatalf("direct message: %d %v", status, out)
		}
	}
	if opened != 4 {
		t.Fatalf("%d direct chats opened after 6 group strangers, want 4 (one cap of 10 an hour)", opened)
	}
}

// #15: a decomposed host (a base letter and a combining mark) is hidden like
// its composed form, in a message and in the preview.
func TestSecurity3RequestsHideDecomposedHosts(t *testing.T) {
	c := newChat(t)
	sender, to := c.user(t, "sender"), c.user(t, "to")
	c.adult(t, sender, to)
	body := strings.Join([]string{
		"examplé.com/pay", "shoṕ.com", "é.com/x", "exámple.com", "example.xn--p1ai/z", "пример.рф/z",
		"café.example.org",
	}, " and ")
	conv := c.open(t, sender, to, "Pay at "+body)
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	got := str(items(t, msgs)[0], "body")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	prev := str(items(t, inbox)[0]["last_message"].(map[string]any), "preview")
	for where, text := range map[string]string{"message": got, "preview": prev} {
		for _, leaked := range []string{"exampl", "shop", "xa", "p1ai", "xn--", "пример", "cafe", "́", ".com", ".org"} {
			if strings.Contains(text, leaked) {
				t.Errorf("the request %s still shows %q: %s", where, leaked, text)
			}
		}
		if where == "message" && strings.Count(text, "[link removed]") != 7 {
			t.Errorf("the request %s replaced %d links, want 7: %s", where, strings.Count(text, "[link removed]"), text)
		}
		if !strings.Contains(text, "[link removed]") {
			t.Errorf("the request %s replaced no link: %s", where, text)
		}
	}
}

// RLS: the group owner cannot write another account into a conversation as
// active, or move a requested member to active, by raw SQL: the request is theirs to accept.
func TestSecurity3OwnerCannotSkipTheRequestStepByRawSQL(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "ana", "stranger", "other")
	ana, stranger, other := u[0], u[1], u[2]
	c.follow(t, ana, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{ana.AccountID, stranger.AccountID}, "title": "Atelier"}), "id")

	if n, err := c.asAccountExec(t, owner, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by) VALUES ($1, $2, 'member', 'active', $3)`, group, other.AccountID, owner.AccountID); changed(n, err) {
		t.Error("the owner wrote another account into the group as active")
	}
	if n, err := c.asAccountExec(t, owner, `UPDATE conversation_member SET state = 'active' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); changed(n, err) {
		t.Error("the owner moved a requested member to active")
	}
	if n, err := c.asAccountExec(t, owner, `UPDATE conversation_member SET state = 'requested' WHERE conversation_id = $1 AND account_id = $2`, group, ana.AccountID); changed(n, err) {
		t.Error("the owner moved an active member back to requested")
	}
	if state := c.scalarText(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); state != "requested" {
		t.Fatalf("the stranger is %q, want requested", state)
	}
	// What stays allowed: through the service the owner adds a follower active and a stranger requested, and removes.
	c.follow(t, other, owner)
	c.mustDo(t, 200, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{other.AccountID}})
	if state := c.scalarText(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, other.AccountID); state != "active" {
		t.Fatalf("a follower added through the service is %q, want active", state)
	}
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+other.AccountID, nil)
}
