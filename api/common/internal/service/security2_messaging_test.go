package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

// Round 2 of the security review, messaging: every defect through the real
// router and session middleware on the embedded Postgres.

func (c *chat) adults(t *testing.T, names ...string) []*chatUser {
	t.Helper()
	out := make([]*chatUser, len(names))
	for i, n := range names {
		out[i] = c.user(t, n)
		c.adult(t, out[i])
	}
	return out
}

func (c *chat) mustDo(t *testing.T, want int, u *chatUser, method, path string, body any) map[string]any {
	t.Helper()
	status, out := c.do(t, u, method, path, body)
	if status != want {
		t.Fatalf("%s %s: %d %v, want %d", method, path, status, out, want)
	}
	return out
}

// #13: removing a stranger and adding them back does not give the sender a
// fresh free message; only the stranger accepting does.
func TestSecurity2ReAddedStrangerStaysPending(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend")
	stranger, friend := u[0], u[1]
	c.follow(t, friend, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "Fittings",
		"message": map[string]any{"kind": "text", "body": "first"}}), "id")
	say := func() (int, map[string]any) {
		return c.do(t, owner, "POST", "/conversations/"+group+"/messages", map[string]any{"kind": "text", "body": "again"})
	}
	if status, out := say(); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("a second message before the stranger answers: %d %v", status, out)
	}
	for i := 0; i < 3; i++ {
		c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
		c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
		c.mustDo(t, 200, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
		if status, out := say(); status != 409 || errCode(out) != "request_pending" {
			t.Fatalf("round %d: a message after removing and re-adding the stranger: %d %v", i, status, out)
		}
	}
	if n := c.asAccountCount(t, stranger, `SELECT count(*) FROM message WHERE conversation_id = $1 AND kind = 'text'`, group); n != 0 {
		t.Fatalf("the re-added stranger can read %d messages from before", n)
	}
	c.mustDo(t, 200, stranger, "POST", "/conversations/"+group+"/accept", nil)
	if status, out := say(); status != 201 {
		t.Fatalf("after the stranger accepted: %d %v", status, out)
	}
}

// #13: a stranger is not put into one group after another; each is a request,
// the first must be answered, and every group counts toward the hourly cap.
func TestSecurity2StrangerAcrossManyGroups(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend")
	stranger, friend := u[0], u[1]
	c.follow(t, friend, owner)
	mk := func(i int) (int, map[string]any) {
		return c.do(t, owner, "POST", "/conversations", map[string]any{
			"members": []string{stranger.AccountID, friend.AccountID}, "title": fmt.Sprintf("g%d", i),
			"message": map[string]any{"kind": "text", "body": fmt.Sprintf("hello %d", i)}})
	}
	first := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "g0", "message": map[string]any{"kind": "text", "body": "hello 0"}}), "id")
	if status, out := mk(1); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("a second group while the first sits in Requests: %d %v", status, out)
	}
	if n := c.asAccountCount(t, stranger, `SELECT count(*) FROM conversation_member WHERE account_id = $1 AND state = 'requested'`, stranger.AccountID); n != 1 {
		t.Fatalf("the stranger holds %d requests, want 1", n)
	}
	// Answering lets the next group in, and every group counts toward the cap of 10 an hour.
	c.mustDo(t, 200, stranger, "POST", "/conversations/"+first+"/accept", nil)
	got429 := 0
	for i := 1; i <= 11; i++ {
		status, out := mk(i)
		switch status {
		case 201:
			c.mustDo(t, 200, stranger, "POST", "/conversations/"+str(out, "id")+"/accept", nil)
		case 429:
			got429++
		default:
			t.Fatalf("group %d: %d %v", i, status, out)
		}
	}
	if got429 == 0 {
		t.Fatalf("the same stranger was put into 12 groups in an hour")
	}
}

// #13: a group name is a link-free line in Requests, like a message.
func TestSecurity2GroupTitleHidesLinksInRequests(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend")
	stranger, friend := u[0], u[1]
	c.follow(t, friend, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "free money at scam.example.com/pay"}), "id")
	_, inbox := c.do(t, stranger, "GET", "/inbox?folder=requests", nil)
	row := items(t, inbox)[0]
	if title := str(row, "title"); strings.Contains(title, "scam.example.com") {
		t.Errorf("the Requests row shows the link: %q", title)
	}
	_, view := c.do(t, stranger, "GET", "/conversations/"+group, nil)
	if title := str(view, "title"); strings.Contains(title, "scam.example.com") {
		t.Errorf("the request view shows the link: %q", title)
	}
	c.mustDo(t, 200, stranger, "POST", "/conversations/"+group+"/accept", nil)
	_, view = c.do(t, stranger, "GET", "/conversations/"+group, nil)
	if title := str(view, "title"); !strings.Contains(title, "scam.example.com") {
		t.Errorf("an accepted group keeps its name: %q", title)
	}
}

// #13: a mute must not show itself; the adder gets what a request still waiting gets.
func TestSecurity2MuteIsPrivateInGroups(t *testing.T) {
	c := newChat(t)
	adder := c.designer(t, "adder")
	c.adult(t, adder)
	u := c.adults(t, "declined", "friend", "pending", "buddy")
	declined, friend, pending, buddy := u[0], u[1], u[2], u[3]
	c.follow(t, friend, adder)
	conv := c.open(t, adder, declined, "hello")
	c.mustDo(t, 204, declined, "POST", "/conversations/"+conv+"/decline", nil)
	waiting := c.open(t, adder, pending, "hello")

	_, viaDirect := c.do(t, adder, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "again"})
	_, viaPending := c.do(t, adder, "POST", "/conversations/"+waiting+"/messages", map[string]any{"kind": "text", "body": "again"})
	if errCode(viaDirect) != "request_pending" || errCode(viaPending) != "request_pending" {
		t.Fatalf("direct answers differ: %v %v", viaDirect, viaPending)
	}
	for name, run := range map[string]func() (int, map[string]any){
		"a new group": func() (int, map[string]any) {
			return c.do(t, adder, "POST", "/conversations", map[string]any{"members": []string{declined.AccountID, friend.AccountID}, "title": "Back door"})
		},
	} {
		status, out := run()
		if status != 409 || errCode(out) != "request_pending" {
			t.Errorf("%s with someone who muted the adder: %d %v, want 409 request_pending", name, status, out)
		}
	}
	group := c.group(t, adder, "Atelier", friend, buddy)
	status, out := c.do(t, adder, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{declined.AccountID}})
	if status != 409 || errCode(out) != "request_pending" {
		t.Errorf("adding someone who muted the adder: %d %v, want 409 request_pending", status, out)
	}
}

// #13: declining a group request mutes whoever added you, not whoever made the group.
func TestSecurity2GroupDeclineMutesTheAdder(t *testing.T) {
	c := newChat(t)
	creator := c.designer(t, "creator")
	c.adult(t, creator)
	u := c.adults(t, "second", "stranger", "third")
	second, stranger, third := u[0], u[1], u[2]
	conv := c.group(t, creator, "Atelier", second, third)
	// The creator leaves; the group passes to the second member, a designer.
	c.mustDo(t, 204, creator, "DELETE", "/conversations/"+conv+"/members/"+creator.AccountID, nil)
	// Whichever of the two the group passed to is the one that adds the stranger.
	second = map[string]*chatUser{second.AccountID: second, third.AccountID: third}[strings.TrimSpace(c.scalarText(t,
		`SELECT account_id::text FROM conversation_member WHERE conversation_id = $1 AND role = 'owner'`, conv))]
	c.mustDo(t, 200, second, "POST", "/conversations/"+conv+"/members", map[string]any{"members": []string{stranger.AccountID}})
	c.mustDo(t, 200, stranger, "GET", "/conversations/"+conv, nil)
	c.mustDo(t, 204, stranger, "POST", "/conversations/"+conv+"/decline", nil)
	var mutedSecond, mutedCreator int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM message_mute WHERE account_id = $1 AND muted_id = $2`, stranger.AccountID, second.AccountID).Scan(&mutedSecond); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT count(*) FROM message_mute WHERE account_id = $1 AND muted_id = $2`, stranger.AccountID, creator.AccountID).Scan(&mutedCreator)
	})
	if mutedSecond != 1 || mutedCreator != 0 {
		t.Fatalf("the decline muted the adder %d times and the creator %d times, want 1 and 0", mutedSecond, mutedCreator)
	}
}

func (c *chat) scalarText(t *testing.T, q string, args ...any) string {
	t.Helper()
	var out string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, q, args...).Scan(&out) })
	return out
}

// #2: someone who was removed may still erase their own earlier message, and
// only that; the answer is a 204, never a 500.
func TestSecurity2RemovedMemberErasesOwnEarlierMessage(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	u := c.adults(t, "ana", "bola")
	ana, bola := u[0], u[1]
	conv := c.group(t, owner, "Atelier", ana, bola)
	mine := str(c.say(t, bola, conv, "mine"), "id")
	theirs := str(c.say(t, owner, conv, "theirs"), "id")
	time.Sleep(20 * time.Millisecond)
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+conv+"/members/"+bola.AccountID, nil)

	if status, out := c.do(t, bola, "DELETE", "/conversations/"+conv+"/messages/"+theirs, nil); status != 404 {
		t.Fatalf("a removed member erased someone else's message: %d %v", status, out)
	}
	if status, out := c.do(t, bola, "DELETE", "/conversations/"+conv+"/messages/"+mine, nil); status != 204 {
		t.Fatalf("a removed member erasing their own earlier message: %d %v", status, out)
	}
	if body := c.scalarText(t, `SELECT coalesce(body, '') || '|' || (deleted_at IS NOT NULL)::text FROM message WHERE id = $1`, mine); body != "|true" {
		t.Fatalf("the message is %q, want a tombstone", body)
	}
	if body := c.scalarText(t, `SELECT body FROM message WHERE id = $1`, theirs); body != "theirs" {
		t.Fatalf("someone else's message became %q", body)
	}
	// A current member still erases through the same route.
	if status, out := c.do(t, ana, "DELETE", "/conversations/"+conv+"/messages/"+str(c.say(t, ana, conv, "ana says"), "id"), nil); status != 204 {
		t.Fatalf("a current member erasing their message: %d %v", status, out)
	}
}

// #15: a link in a request is hidden whatever script, dot or invisible
// character dresses it: addresses, IDN and lookalike hosts, zero-width
// characters, ideographic dots and underscores, in a message and the preview.
func TestSecurity2RequestsHideDisguisedLinks(t *testing.T) {
	c := newChat(t)
	sender, to := c.user(t, "sender"), c.user(t, "to")
	c.adult(t, sender, to)
	body := strings.Join([]string{
		"192.168.0.1:8080/login", "例え.com/pay", "аррӏе.com/login", "ｅｘａｍｐｌｅ.com", "example​.com/x",
		"example。com/x", "evil_example.com", "[2001:db8::1]:8080/pay",
	}, " and ")
	conv := c.open(t, sender, to, "Pay at "+body)
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	got := str(items(t, msgs)[0], "body")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	prev := str(items(t, inbox)[0]["last_message"].(map[string]any), "preview")
	for where, text := range map[string]string{"message": got, "preview": prev} {
		for _, leaked := range []string{"192.168", "例え", "аррӏе", "ｅｘａｍｐｌｅ", "example", "evil_", "2001:db8"} {
			if strings.Contains(text, leaked) {
				t.Errorf("the request %s still shows %q: %s", where, leaked, text)
			}
		}
		if !strings.Contains(text, "[link removed]") {
			t.Errorf("the request %s replaced no link: %s", where, text)
		}
	}
}

// RLS: a group member's raw SQL changes only what is theirs: not the sender of
// another's message, not the group's name, last message or read markers, and a
// join or a leave is recorded as of now.
func TestSecurity2MemberRawWritesStayInsideTheirRows(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	u := c.adults(t, "ana", "bola")
	ana, bola := u[0], u[1]
	conv := c.group(t, owner, "Atelier", ana, bola)
	ownersLine := str(c.say(t, owner, conv, "from the owner"), "id")
	c.say(t, ana, conv, "from ana")

	if changed(c.asAccountExec(t, ana, `UPDATE message SET sender_id = $2 WHERE conversation_id = $1 AND sender_id = $3`, conv, ana.AccountID, owner.AccountID)) {
		t.Error("a member took over the owner's messages")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE message SET deleted_at = now(), body = NULL WHERE id = $1`, ownersLine)) {
		t.Error("a member erased the owner's message")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation SET title = 'Mine now' WHERE id = $1`, conv)) {
		t.Error("a member renamed the group")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation SET last_message_id = NULL, last_message_at = NULL WHERE id = $1`, conv)) {
		t.Error("a member cleared the group's last message")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation SET kind = 'direct' WHERE id = $1`, conv)) {
		t.Error("a member changed the kind of the conversation")
	}
	if changed(c.asAccountExec(t, owner, `UPDATE conversation_member SET last_read_message_id = $3 WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID, ownersLine)) {
		t.Error("the owner moved a member's read marker")
	}
	if changed(c.asAccountExec(t, owner, `UPDATE conversation_member SET joined_at = now() - interval '30 days' WHERE conversation_id = $1 AND account_id = $2`, conv, bola.AccountID)) {
		t.Error("the owner back-dated a member's join")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET request_started_at = now() WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID)) {
		t.Error("a member wrote their own request start")
	}
	// What stays allowed: the owner renames through the service, a member reads and sends.
	c.mustDo(t, 200, owner, "PATCH", "/conversations/"+conv, map[string]any{"title": "Atelier 2"})
	c.say(t, bola, conv, "still works")
	if n := c.asAccountCount(t, ana, `SELECT count(*) FROM message WHERE conversation_id = $1`, conv); n < 4 {
		t.Errorf("a member reads %d messages, want the whole conversation", n)
	}
	if n := c.asAccountCount(t, bola, `SELECT count(*) FROM message WHERE conversation_id = $1 AND created_at < (SELECT joined_at FROM conversation_member WHERE conversation_id = $1 AND account_id = $2)`, conv, bola.AccountID); n != 0 {
		t.Errorf("a member reads %d messages from before they joined", n)
	}
}
