package service_test

import (
	"fmt"
	"strings"
	"sync"
	"testing"
)

// Round 4 of the security review, messaging: every finding through the real
// router and session middleware on the embedded Postgres.

// groupWith makes a group of the owner, one stranger and one follower, and
// returns its id and the stranger's request state.
func (c *chat) groupWith(t *testing.T, owner, stranger, friend *chatUser, title string) string {
	t.Helper()
	c.follow(t, friend, owner)
	body := map[string]any{"members": []string{stranger.AccountID, friend.AccountID}}
	if title != "" {
		body["title"] = title
	}
	return str(c.mustDo(t, 201, owner, "POST", "/conversations", body), "id")
}

// A stranger who leaves a group they were requested into has declined it:
// the adder is muted, so the one hour re-add cooldown is not the only guard.
func TestSecurity4LeavingARequestIsADecline(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend", "pending")
	stranger, friend, pending := u[0], u[1], u[2]
	group := c.groupWith(t, owner, stranger, friend, "Fittings")
	c.open(t, owner, pending, "hello")

	c.mustDo(t, 204, stranger, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	if n := c.requests(t, stranger); n != 0 {
		t.Fatalf("the stranger still holds %d Requests rows after leaving", n)
	}
	if n := c.asAccountCount(t, stranger, `SELECT count(*) FROM message_mute WHERE account_id = $1 AND muted_id = $2 AND until > now() + interval '29 days'`, stranger.AccountID, owner.AccountID); n != 1 {
		t.Fatalf("leaving a request muted the adder %d times, want 1", n)
	}
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
	status, out := c.do(t, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
	wantStatus, wantOut := c.direct(t, owner, pending, "again")
	if status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("re-adding someone who left their request: %d %v, want 409 request_pending", status, out)
	}
	if wantStatus != status || fmt.Sprint(wantOut) != fmt.Sprint(out) {
		t.Fatalf("the leave shows itself: %d %v against %d %v", status, out, wantStatus, wantOut)
	}
	if n := c.requests(t, stranger); n != 0 {
		t.Fatalf("the stranger was put back into Requests: %d", n)
	}
}

// A display name is text a sender chose: in Requests no link in it is live,
// in the inbox title or in the notification.
func TestSecurity4RequestsHideLinksInDisplayNames(t *testing.T) {
	c := newChat(t)
	sender := c.designer(t, "sender")
	u := c.adults(t, "to", "other", "third")
	c.adult(t, sender)
	to, other, third := u[0], u[1], u[2]
	rename := func(name string) {
		c.sql(t, `UPDATE account SET display_name = $2 WHERE id = $1`, sender.AccountID, name)
		c.sql(t, `UPDATE designer_profile SET display_name = $2 WHERE account_id = $1`, sender.AccountID, name)
	}
	rename("Pay at evil.com/x")

	c.open(t, sender, to, "hello")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	if rows := items(t, inbox); len(rows) != 1 || strings.Contains(fmt.Sprint(rows[0]["title"]), "evil") {
		t.Fatalf("the direct request title shows the link: %v", rows)
	}
	if text := c.scalarText(t, `SELECT text FROM notification WHERE account_id = $1 AND kind = 'message_request'`, to.AccountID); strings.Contains(text, "evil") || !strings.Contains(text, "wants to message you") {
		t.Fatalf("the request notification shows the link: %q", text)
	}

	rename("evil.com/pay")
	c.mustDo(t, 201, sender, "POST", "/conversations", map[string]any{"members": []string{other.AccountID, third.AccountID}})
	_, inbox = c.do(t, other, "GET", "/inbox?folder=requests", nil)
	if rows := items(t, inbox); len(rows) != 1 || strings.Contains(fmt.Sprint(rows[0]["title"]), "evil") {
		t.Fatalf("the group request title shows the link: %v", rows)
	}

	// Once the request is accepted the name reads as it is.
	conv := str(items(t, inbox)[0], "id")
	c.mustDo(t, 200, other, "POST", "/conversations/"+conv+"/accept", nil)
	_, inbox = c.do(t, other, "GET", "/inbox", nil)
	var shown string
	for _, r := range items(t, inbox) {
		if str(r, "id") == conv {
			shown = str(r, "title")
		}
	}
	if !strings.Contains(shown, "evil.com/pay") {
		t.Fatalf("an accepted group shows %q, want the plain name", shown)
	}
}

// RLS and the guard trigger: the owner's raw SQL writes a member row only in
// the shape the service writes it, and cannot undo a cooldown or a decline.
func TestSecurity4OwnerRawSQLCannotForgeOrUndoMemberRows(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend", "victim", "fresh")
	stranger, friend, victim, fresh := u[0], u[1], u[2], u[3]
	group := c.groupWith(t, owner, stranger, friend, "Atelier")
	insert := func(extra string, account *chatUser, addedBy *chatUser, role string) bool {
		n, err := c.asAccountExec(t, owner, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by, request_started_at, muted_until)
			VALUES ($1, $2, $3, 'requested', $4, `+extra+`)`, group, account.AccountID, role, addedBy.AccountID)
		if changed(n, err) {
			c.sql(t, `DELETE FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, account.AccountID)
			return true
		}
		return false
	}
	for name, wrote := range map[string]bool{
		"added_by naming the victim": insert("now(), NULL", fresh, victim, "member"),
		"another account as owner":   insert("now(), NULL", fresh, owner, "owner"),
		"a request begun in 2000":    insert("'2000-01-01', NULL", fresh, owner, "member"),
		"no request start":           insert("NULL, NULL", fresh, owner, "member"),
		"a mute written for them":    insert("now(), now() + interval '30 days'", fresh, owner, "member"),
	} {
		if wrote {
			t.Errorf("the owner wrote a member row with %s", name)
		}
	}
	if !insert("now(), NULL", fresh, owner, "member") {
		t.Error("the owner could not write the plain request the service writes")
	}

	// Removing is the owner's; undoing a removal is the service's, after its checks.
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	if n, err := c.asAccountExec(t, owner, `UPDATE conversation_member SET left_at = NULL WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); changed(n, err) {
		t.Error("the owner cleared left_at on a removed row, the evidence of the cooldown")
	}
	if n, err := c.asAccountExec(t, owner, `UPDATE conversation_member SET state = 'requested', left_at = NULL WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); changed(n, err) {
		t.Error("the owner moved a removed row back to requested")
	}
	if state := c.scalarText(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); state != "removed" {
		t.Fatalf("the removed stranger is %q", state)
	}

	// A declined row stays declined: the mute holds.
	other := c.groupWith(t, owner, victim, friend, "Second")
	c.mustDo(t, 204, victim, "POST", "/conversations/"+other+"/decline", nil)
	if n, err := c.asAccountExec(t, owner, `UPDATE conversation_member SET state = 'requested' WHERE conversation_id = $1 AND account_id = $2`, other, victim.AccountID); changed(n, err) {
		t.Error("the owner moved a muted declined row back to requested")
	}
	if n := c.requests(t, victim); n != 0 {
		t.Fatalf("the person who declined holds %d Requests rows", n)
	}

	// The service still adds people, and puts one back once its rules allow.
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
	c.mustDo(t, 200, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
	if state := c.scalarText(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); state != "requested" {
		t.Fatalf("the stranger put back through the service is %q, want requested", state)
	}
}

// openDirect holds the day's cap on new conversations again: 20 a day, followers or not.
func TestSecurity4DirectMessagesShareTheDailyCap(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	names := make([]string, 22)
	for i := range names {
		names[i] = fmt.Sprintf("f%d", i)
	}
	crowd := c.adults(t, names...)
	opened := 0
	for _, f := range crowd {
		c.follow(t, f, owner)
		status, out := c.direct(t, owner, f, "hi")
		switch status {
		case 201:
			opened++
		case 429:
		default:
			t.Fatalf("direct message: %d %v", status, out)
		}
	}
	if opened != 20 {
		t.Fatalf("%d direct chats opened in a day, want 20", opened)
	}
}

// Every request-creating path keeps the re-add cooldown: a stranger the adder
// had removed, or who left, is not reached again by a direct message, a
// follow-up message to a hidden chat, or a new group inside the hour.
func TestSecurity4CooldownHoldsOnEveryRequestPath(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "removed", "friend", "declined")
	removed, friend, declined := u[0], u[1], u[2]
	group := c.groupWith(t, owner, removed, friend, "Fittings")
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+removed.AccountID, nil)
	if status, out := c.direct(t, owner, removed, "hi again"); status != 429 {
		t.Fatalf("a direct message to someone just removed: %d %v, want 429", status, out)
	}
	if n := c.requests(t, removed); n != 0 {
		t.Fatalf("the removed stranger holds %d Requests rows", n)
	}

	// A declined direct request whose mute has run out: the follow-up inside the hour waits.
	conv := c.open(t, owner, declined, "hello")
	c.mustDo(t, 204, declined, "POST", "/conversations/"+conv+"/decline", nil)
	c.sql(t, `UPDATE message_mute SET until = now() - interval '1 minute' WHERE account_id = $1 AND muted_id = $2`, declined.AccountID, owner.AccountID)
	if status, out := c.do(t, owner, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "me again"}); status != 429 {
		t.Fatalf("a follow-up inside the hour of a decline: %d %v, want 429", status, out)
	}
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, conv, declined.AccountID)
	c.mustDo(t, 201, owner, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "me again"})
	if n := c.requests(t, declined); n != 1 {
		t.Fatalf("the person who declined holds %d Requests rows after the hour, want 1", n)
	}
}

// race runs n calls at once and returns their statuses.
func (c *chat) race(n int, call func(i int) int) []int {
	out := make([]int, n)
	var wg sync.WaitGroup
	start := make(chan struct{})
	for i := 0; i < n; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			out[i] = call(i)
		}()
	}
	close(start)
	wg.Wait()
	return out
}

func count(statuses []int, want int) (n int) {
	for _, s := range statuses {
		if s == want {
			n++
		}
	}
	return n
}

// The hourly cap on strangers and the day's cap hold under parallel requests.
func TestSecurity4ConcurrentDirectMessagesKeepTheStrangerCap(t *testing.T) {
	c := newChat(t)
	for round := 0; round < 3; round++ {
		owner := c.designer(t, fmt.Sprintf("owner%d", round))
		c.adult(t, owner)
		names := make([]string, 30)
		for i := range names {
			names[i] = fmt.Sprintf("r%ds%d", round, i)
		}
		crowd := c.adults(t, names...)
		statuses := c.race(len(crowd), func(i int) int {
			status, _ := c.direct(t, owner, crowd[i], "hi")
			return status
		})
		if n := count(statuses, 201); n != 10 {
			t.Fatalf("round %d: %d of 30 parallel direct messages to strangers opened, want exactly 10 (the cap): %v", round, n, statuses)
		}
		if n := count(statuses, 201) + count(statuses, 429); n != len(statuses) {
			t.Fatalf("round %d: unexpected statuses %v", round, statuses)
		}
	}
}

// One request per stranger holds under parallel direct messages and groups.
func TestSecurity4ConcurrentRequestsToOneStrangerLeaveOne(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	friend := c.adults(t, "friend")[0]
	c.follow(t, friend, owner)
	for round := 0; round < 3; round++ {
		stranger := c.adults(t, fmt.Sprintf("stranger%d", round))[0]
		c.race(6, func(i int) int {
			if i%2 == 0 {
				status, _ := c.direct(t, owner, stranger, "hi")
				return status
			}
			status, _ := c.do(t, owner, "POST", "/conversations", map[string]any{
				"members": []string{stranger.AccountID, friend.AccountID}, "title": fmt.Sprintf("G%d", i),
				"message": map[string]any{"kind": "text", "body": "hello"}})
			return status
		})
		n := c.asAccountCount(t, stranger, `SELECT count(*) FROM conversation_member WHERE account_id = $1 AND added_by = $2 AND state = 'requested'`, stranger.AccountID, owner.AccountID)
		if n != 1 {
			t.Fatalf("round %d: the stranger holds %d requests from one sender, want 1", round, n)
		}
	}
}

// One message to a request, held under parallel first sends into it.
func TestSecurity4ConcurrentSendsToARequestStoreOne(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	stranger := c.adults(t, "stranger")[0]
	conv := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{"members": []string{stranger.AccountID}}), "id")
	statuses := c.race(8, func(i int) int {
		status, _ := c.do(t, owner, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": fmt.Sprintf("more %d", i)})
		return status
	})
	if n := count(statuses, 201); n != 1 {
		t.Fatalf("%d parallel messages to an unanswered request were stored: %v, want 1", n, statuses)
	}
	if n := c.scalarText(t, `SELECT count(*)::text FROM message WHERE conversation_id = $1 AND sender_id = $2`, conv, owner.AccountID); n != "1" {
		t.Fatalf("the request holds %s messages from its sender, want 1", n)
	}
}

// The dot set is mapped on the NFKC output: U+FE12 composes to an ideographic full stop.
func TestSecurity4RequestsHideLinksDottedWithPresentationForms(t *testing.T) {
	c := newChat(t)
	sender, to := c.user(t, "sender"), c.user(t, "to")
	c.adult(t, sender, to)
	conv := c.open(t, sender, to, "Pay at shop︒com/login now")
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	got := str(items(t, msgs)[0], "body")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	prev := str(items(t, inbox)[0]["last_message"].(map[string]any), "preview")
	for where, text := range map[string]string{"message": got, "preview": prev} {
		if strings.Contains(text, "com") || strings.Contains(text, "login") || !strings.Contains(text, "[link removed]") {
			t.Errorf("the request %s still shows the link: %q", where, text)
		}
	}
}
