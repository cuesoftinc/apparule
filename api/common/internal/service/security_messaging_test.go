package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// asAccountExec runs a statement as the account, with row-level security on,
// and returns the rows it changed and its error.
func (c *chat) asAccountExec(t *testing.T, u *chatUser, q string, args ...any) (int64, error) {
	t.Helper()
	var n int64
	err := c.db.AsAccount(context.Background(), u.AccountID, func(tx pgx.Tx) error {
		tag, err := tx.Exec(context.Background(), q, args...)
		n = tag.RowsAffected()
		return err
	})
	return n, err
}

func (c *chat) asAccountCount(t *testing.T, u *chatUser, q string, args ...any) int {
	t.Helper()
	var n int
	if err := c.db.AsAccount(context.Background(), u.AccountID, func(tx pgx.Tx) error {
		return tx.QueryRow(context.Background(), q, args...).Scan(&n)
	}); err != nil {
		t.Fatal(err)
	}
	return n
}

// group makes a group the owner runs with the given members (all follow the owner, so all are active).
func (c *chat) group(t *testing.T, owner *chatUser, title string, members ...*chatUser) string {
	t.Helper()
	ids := make([]string, len(members))
	for i, m := range members {
		ids[i] = m.AccountID
		c.follow(t, m, owner)
	}
	status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": ids, "title": title})
	if status != 201 {
		t.Fatalf("group: %d %v", status, out)
	}
	return str(out, "id")
}

func changed(n int64, err error) bool { return err == nil && n > 0 }

// Finding 1: a member cannot change their own role or state, add people, or
// change another member; only the owner (and the service) can.
func TestSecurityMemberRowsAreTheOwnersToWrite(t *testing.T) {
	c := newChat(t)
	owner, ana, bola, dayo := c.designer(t, "owner"), c.user(t, "ana"), c.user(t, "bola"), c.user(t, "dayo")
	conv := c.group(t, owner, "Atelier", ana, bola)
	c.sql(t, `UPDATE conversation_member SET state = 'removed', left_at = now() WHERE conversation_id = $1 AND account_id = $2`, conv, bola.AccountID)

	if changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET role = 'owner' WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID)) {
		t.Error("a member made themselves owner")
	}
	if changed(c.asAccountExec(t, bola, `UPDATE conversation_member SET state = 'active', left_at = NULL WHERE conversation_id = $1 AND account_id = $2`, conv, bola.AccountID)) {
		t.Error("a removed member rejoined by writing their own row")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET state = 'removed', left_at = now() WHERE conversation_id = $1 AND account_id = $2`, conv, owner.AccountID)) {
		t.Error("a member removed the owner")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET role = 'member' WHERE conversation_id = $1 AND account_id = $2`, conv, owner.AccountID)) {
		t.Error("a member demoted the owner")
	}
	if changed(c.asAccountExec(t, ana, `INSERT INTO conversation_member (conversation_id, account_id) VALUES ($1, $2)`, conv, dayo.AccountID)) {
		t.Error("a member added someone to the group")
	}
	if changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET joined_at = now() - interval '30 days' WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID)) {
		t.Error("a member back-dated their own join")
	}
	// What a member may still do: mute, read, decline or leave.
	if !changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET muted_until = now() + interval '1 hour' WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID)) {
		t.Error("a member could not mute their own row")
	}
	if !changed(c.asAccountExec(t, ana, `UPDATE conversation_member SET state = 'left', left_at = now() WHERE conversation_id = $1 AND account_id = $2`, conv, ana.AccountID)) {
		t.Error("a member could not leave")
	}
	// The owner adds and removes through the service.
	c.follow(t, dayo, owner)
	if status, out := c.do(t, owner, "POST", "/conversations/"+conv+"/members", map[string]any{"members": []string{dayo.AccountID}}); status != 200 {
		t.Fatalf("the owner adds: %d %v", status, out)
	}
}

// Finding 2: someone who left or was removed reads only what was sent before
// they left, writes nothing, and no longer sees the other members.
func TestSecurityLeftMembersKeepOnlyEarlierMessages(t *testing.T) {
	c := newChat(t)
	owner, ana, bola := c.designer(t, "owner"), c.user(t, "ana"), c.user(t, "bola")
	conv := c.group(t, owner, "Atelier", ana, bola)
	c.say(t, owner, conv, "before")
	time.Sleep(20 * time.Millisecond)
	if status, out := c.do(t, owner, "DELETE", "/conversations/"+conv+"/members/"+bola.AccountID, nil); status != 204 {
		t.Fatalf("remove: %d %v", status, out)
	}
	time.Sleep(20 * time.Millisecond)
	c.say(t, owner, conv, "after")

	read := func(where string) int {
		return c.asAccountCount(t, bola, `SELECT count(*) FROM message WHERE conversation_id = $1 `+where, conv)
	}
	if n := read(`AND body = 'before'`); n != 1 {
		t.Errorf("a removed member lost what they saw before: %d", n)
	}
	if n := read(`AND body = 'after'`); n != 0 {
		t.Errorf("a removed member read %d messages sent after", n)
	}
	if n, err := c.asAccountExec(t, bola, `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'sneaky')`, conv, bola.AccountID); n > 0 || err == nil {
		t.Errorf("a removed member wrote a message (%d, %v)", n, err)
	}
	if n := c.asAccountCount(t, bola, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1`, conv); n != 1 {
		t.Errorf("a removed member sees %d member rows, want only their own", n)
	}
}

// Finding 14: a removed or departed member sees a locked shell, not the current
// name or the people in the group.
func TestSecurityLeftMembersSeeNoCurrentTitleOrMembers(t *testing.T) {
	c := newChat(t)
	owner, ana, bola := c.designer(t, "owner"), c.user(t, "ana"), c.user(t, "bola")
	conv := c.group(t, owner, "Atelier", ana, bola)
	if status, out := c.do(t, owner, "DELETE", "/conversations/"+conv+"/members/"+bola.AccountID, nil); status != 204 {
		t.Fatalf("remove: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "PATCH", "/conversations/"+conv, map[string]any{"title": "Secret plans"}); status != 200 {
		t.Fatalf("rename: %d %v", status, out)
	}
	status, view := c.do(t, bola, "GET", "/conversations/"+conv, nil)
	if status != 200 || view["locked"] != true {
		t.Fatalf("view: %d %v", status, view)
	}
	if view["title"] == "Secret plans" || view["title"] == "Atelier" {
		t.Errorf("a removed member reads the group name: %v", view["title"])
	}
	for _, m := range view["members"].([]any) {
		if id := str(m.(map[string]any)["account"].(map[string]any), "id"); id != bola.AccountID {
			t.Errorf("a removed member sees another member: %v", m)
		}
	}
}

// Finding 13: a group asks the same questions as a direct message: mutes, the
// hourly cap on strangers, one message until accepted, and the same text to strangers.
func TestSecurityGroupsObeyStrangerRules(t *testing.T) {
	c := newChat(t)
	adder := c.designer(t, "adder")
	c.adult(t, adder)
	mkStranger := func(name string) *chatUser {
		u := c.user(t, name)
		c.adult(t, u)
		return u
	}
	// A declined request mutes the adder; a group must not bring the decliner back.
	declined, friend := mkStranger("declined"), mkStranger("friend")
	c.follow(t, friend, adder)
	conv := c.open(t, adder, declined, "hello")
	if status, out := c.do(t, declined, "POST", "/conversations/"+conv+"/decline", nil); status != 204 {
		t.Fatalf("decline: %d %v", status, out)
	}
	status, out := c.do(t, adder, "POST", "/conversations", map[string]any{"members": []string{declined.AccountID, friend.AccountID}, "title": "Back door"})
	if status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("a group with someone who muted the adder: %d %v", status, out)
	}
	// One message until accepted, for the person in Requests.
	stranger := mkStranger("stranger")
	status, out = c.do(t, adder, "POST", "/conversations", map[string]any{"members": []string{stranger.AccountID, friend.AccountID}, "title": "Fittings",
		"message": map[string]any{"kind": "text", "body": "first"}})
	if status != 201 {
		t.Fatalf("group with a stranger: %d %v", status, out)
	}
	group := str(out, "id")
	if status, out := c.do(t, adder, "POST", "/conversations/"+group+"/messages", map[string]any{"kind": "text", "body": "second"}); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("a second message while the stranger has not accepted: %d %v", status, out)
	}
	if status, out := c.do(t, friend, "POST", "/conversations/"+group+"/messages", map[string]any{"kind": "text", "body": "hi from a friend"}); status != 201 {
		t.Fatalf("a member the stranger has no request with still talks: %d %v", status, out)
	}
	if status, out := c.do(t, stranger, "POST", "/conversations/"+group+"/accept", nil); status != 200 {
		t.Fatalf("accept: %d %v", status, out)
	}
	if status, out := c.do(t, adder, "POST", "/conversations/"+group+"/messages", map[string]any{"kind": "text", "body": "third"}); status != 201 {
		t.Fatalf("after the stranger accepted: %d %v", status, out)
	}
	// The same text to people in Requests counts across groups.
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		n, err := repository.SameBodyToStrangers(ctx, tx, adder.AccountID, "first", time.Hour)
		if err != nil || n != 0 { // the stranger accepted: no longer in Requests
			t.Errorf("same body count after acceptance: %d %v", n, err)
		}
		return err
	})
	other := mkStranger("other")
	if status, out := c.do(t, adder, "POST", "/conversations", map[string]any{"members": []string{other.AccountID, friend.AccountID}, "title": "More",
		"message": map[string]any{"kind": "text", "body": "buy now"}}); status != 201 {
		t.Fatalf("second group: %d %v", status, out)
	}
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		n, err := repository.SameBodyToStrangers(ctx, tx, adder.AccountID, "buy now", time.Hour)
		if err != nil || n != 1 {
			t.Errorf("a text sent into a group with a person in Requests counts as sent to a stranger: %d %v", n, err)
		}
		return err
	})
	// The hourly cap on strangers counts every person put into Requests by a group.
	crowd := make([]string, 0, 11)
	for i := 0; i < 11; i++ {
		crowd = append(crowd, mkStranger(fmt.Sprintf("crowd%d", i)).AccountID)
	}
	status, out = c.do(t, adder, "POST", "/conversations", map[string]any{"members": crowd, "title": "Everyone"})
	if status != 429 {
		t.Fatalf("a group of 11 strangers: %d %v", status, out)
	}
}

// Finding 15: a link in a request is hidden whatever its shape.
func TestSecurityRequestsHideEveryKindOfLink(t *testing.T) {
	c := newChat(t)
	sender, to := c.user(t, "sender"), c.user(t, "to")
	c.adult(t, sender, to)
	body := "pay at pay.example.com or mailto:a@b.co, ftp://files.example.org/x, wa.me/2348000000, bit.ly/xyz and visit www.shop.ng/looks"
	conv := c.open(t, sender, to, body)
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	got := str(items(t, msgs)[0], "body")
	for _, leaked := range []string{"example.com", "mailto", "a@b.co", "ftp://", "wa.me", "bit.ly", "www.shop.ng"} {
		if strings.Contains(got, leaked) {
			t.Errorf("the request still shows %q: %s", leaked, got)
		}
	}
	if !strings.Contains(got, "[link removed]") {
		t.Errorf("no link was replaced: %s", got)
	}
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	prev := str(items(t, inbox)[0]["last_message"].(map[string]any), "preview")
	for _, leaked := range []string{"example.com", "wa.me", "bit.ly"} {
		if strings.Contains(prev, leaked) {
			t.Errorf("the Requests preview still shows %q: %s", leaked, prev)
		}
	}
}
