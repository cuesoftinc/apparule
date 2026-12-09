package service_test

import (
	"fmt"
	"strings"
	"testing"
)

// Round 5 of the security review, messaging: every finding through the real
// router and session middleware on the embedded Postgres.

// declineSetup is what the tests of a decline need: a group the owner made with
// a stranger (requested) and a friend who follows the owner.
func (c *chat) declineSetup(t *testing.T, tag string) (owner, stranger, friend *chatUser, group string) {
	t.Helper()
	owner = c.designer(t, "owner"+tag)
	c.adult(t, owner)
	u := c.adults(t, "stranger"+tag, "friend"+tag)
	stranger, friend = u[0], u[1]
	return owner, stranger, friend, c.groupWith(t, owner, stranger, friend, "Fittings")
}

// IMPORTANT 2: a recipient who declined stays on the sender's own reads, as a
// request still waiting: the inbox title and faces, and the member list.
func TestSecurity5DeclinedRecipientStaysOnTheSendersReads(t *testing.T) {
	c := newChat(t)
	sender := c.designer(t, "sender")
	c.adult(t, sender)
	u := c.adults(t, "ada", "bola", "stranger", "friend")
	ada, bola, stranger, friend := u[0], u[1], u[2], u[3]
	adaConv := c.open(t, sender, ada, "hello Ada")
	bolaConv := c.open(t, sender, bola, "hello Bola")
	c.mustDo(t, 204, bola, "POST", "/conversations/"+bolaConv+"/decline", nil)

	_, inbox := c.do(t, sender, "GET", "/inbox", nil)
	rows := map[string]map[string]any{}
	for _, r := range items(t, inbox) {
		rows[str(r, "id")] = r
	}
	for name, want := range map[string]struct {
		conv    string
		display string
	}{"waiting": {adaConv, "ada"}, "declined": {bolaConv, "bola"}} {
		row := rows[want.conv]
		parts, _ := row["participants"].([]any)
		if row == nil || len(parts) != 1 || !strings.Contains(strings.ToLower(str(row, "title")), want.display) {
			t.Errorf("the %s chat shows as %v on the sender's inbox, want %s as its title and its one participant", name, row, want.display)
		}
	}
	for name, want := range map[string]struct {
		conv string
		who  *chatUser
	}{"waiting": {adaConv, ada}, "declined": {bolaConv, bola}} {
		_, conv := c.do(t, sender, "GET", "/conversations/"+want.conv, nil)
		found := ""
		for _, m := range conv["members"].([]any) {
			member := m.(map[string]any)
			if str(member["account"].(map[string]any), "id") == want.who.AccountID {
				found = str(member, "state")
			}
		}
		if found != "requested" {
			t.Errorf("the %s recipient is listed with state %q to the sender, want requested: %v", name, found, conv["members"])
		}
	}

	// A stranger who leaves a group request is the same: still a member, still waiting, never announced.
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	c.follow(t, friend, owner)
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "Fittings"}), "id")
	c.mustDo(t, 204, stranger, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	_, view := c.do(t, owner, "GET", "/conversations/"+group, nil)
	states := map[string]string{}
	for _, m := range view["members"].([]any) {
		member := m.(map[string]any)
		states[str(member["account"].(map[string]any), "id")] = str(member, "state")
	}
	if states[stranger.AccountID] != "requested" || states[friend.AccountID] != "active" {
		t.Errorf("the owner reads the members as %v after the stranger left the request, want the stranger requested", states)
	}
	_, ownerInbox := c.do(t, owner, "GET", "/inbox", nil)
	var row map[string]any
	for _, r := range items(t, ownerInbox) {
		if str(r, "id") == group {
			row = r
		}
	}
	if parts, _ := row["participants"].([]any); len(parts) != 2 {
		t.Errorf("the owner's inbox row shows %d participants, want 2 (the stranger and the friend): %v", len(parts), row)
	}
	_, msgs := c.do(t, owner, "GET", "/conversations/"+group+"/messages", nil)
	for _, m := range items(t, msgs) {
		if strings.Contains(fmt.Sprint(m["body"]), "left") {
			t.Errorf("the group shows %q, which tells the owner of the decline", m["body"])
		}
	}
	// The friend, who did not ask, reads the group without the stranger.
	_, friendView := c.do(t, friend, "GET", "/conversations/"+group, nil)
	if n := len(friendView["members"].([]any)); n != 2 {
		t.Errorf("the friend reads %d members, want 2 (the owner and themselves)", n)
	}
	// Once the stranger is asked again, the row is a plain request.
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
	c.sql(t, `DELETE FROM message_mute WHERE account_id = $1`, stranger.AccountID)
	c.mustDo(t, 200, owner, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
	if n := c.scalarText(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND declined_at IS NOT NULL`, group); n != "0" {
		t.Errorf("a request asked again still holds %s declined rows", n)
	}
}

// IMPORTANT 3: parallel calls on one request answer 404 or 409, never 500, and
// exactly one of them moves the row.
func TestSecurity5ConcurrentAnswersToARequestNeverFail(t *testing.T) {
	c := newChat(t)
	never5xx := func(round int, what string, statuses []int) {
		t.Helper()
		for _, s := range statuses {
			if s >= 500 {
				t.Fatalf("round %d, %s: %v, a lost race must answer 404 or 409", round, what, statuses)
			}
		}
	}
	for round := 0; round < 4; round++ {
		tag := fmt.Sprint(round)
		_, stranger, _, group := c.declineSetup(t, tag)
		statuses := c.race(6, func(i int) int {
			status, _ := c.do(t, stranger, "POST", "/conversations/"+group+"/decline", nil)
			return status
		})
		never5xx(round, "six parallel declines", statuses)
		if n := count(statuses, 204); n != 1 {
			t.Fatalf("round %d: %d of six parallel declines succeeded: %v, want exactly one", round, n, statuses)
		}

		_, stranger2, _, group2 := c.declineSetup(t, "m"+tag)
		statuses = c.race(6, func(i int) int {
			switch i % 3 {
			case 0:
				status, _ := c.do(t, stranger2, "POST", "/conversations/"+group2+"/accept", nil)
				return status
			case 1:
				status, _ := c.do(t, stranger2, "POST", "/conversations/"+group2+"/decline", nil)
				return status
			}
			status, _ := c.do(t, stranger2, "DELETE", "/conversations/"+group2+"/members/"+stranger2.AccountID, nil)
			return status
		})
		never5xx(round, "parallel accept, decline and leave", statuses)
		// An accept may be followed by a leave; nothing else follows an answer.
		accepted, left := count(statuses, 200) == 1, count(statuses, 204)
		want := map[bool]string{true: "active", false: "left"}[accepted && left == 0]
		if count(statuses, 200) > 1 || left > 1 || (!accepted && left != 1) {
			t.Fatalf("round %d: parallel accepts, declines and leaves answered %v, want one decline or leave, after at most one accept", round, statuses)
		}
		if got := c.scalarText(t, `SELECT state FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group2, stranger2.AccountID); got != want {
			t.Fatalf("round %d: the stranger's row is %q after %v, want %q", round, got, statuses, want)
		}

		owner3, stranger3, _, group3 := c.declineSetup(t, "o"+tag)
		statuses = c.race(6, func(i int) int {
			if i%2 == 0 {
				status, _ := c.do(t, owner3, "DELETE", "/conversations/"+group3+"/members/"+stranger3.AccountID, nil)
				return status
			}
			status, _ := c.do(t, stranger3, "POST", "/conversations/"+group3+"/accept", nil)
			return status
		})
		never5xx(round, "an owner's removal against an accept", statuses)
		if n := c.scalarText(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND account_id = $2 AND state IN ('active', 'removed')`, group3, stranger3.AccountID); n != "1" {
			t.Fatalf("round %d: the stranger's row did not end active or removed", round)
		}

		_, stranger4, _, group4 := c.declineSetup(t, "r"+tag)
		statuses = c.race(6, func(i int) int {
			if i%2 == 0 {
				status, _ := c.do(t, stranger4, "POST", "/conversations/"+group4+"/messages", map[string]any{"kind": "text", "body": fmt.Sprint("hi ", i)})
				return status
			}
			status, _ := c.do(t, stranger4, "POST", "/conversations/"+group4+"/decline", nil)
			return status
		})
		never5xx(round, "a reply against a decline", statuses)

		// A member leaving twice at once leaves once.
		_, _, friend5, group5 := c.declineSetup(t, "l"+tag)
		statuses = c.race(4, func(i int) int {
			status, _ := c.do(t, friend5, "DELETE", "/conversations/"+group5+"/members/"+friend5.AccountID, nil)
			return status
		})
		never5xx(round, "parallel leaves", statuses)
		if n := count(statuses, 204); n != 1 {
			t.Fatalf("round %d: %d of four parallel leaves succeeded: %v, want exactly one", round, n, statuses)
		}
	}
}

// IMPORTANT 1, COMMENT 5: a re-add by a new owner honours the mute and the
// cooldown whoever added the row, and the row keeps its first adder.
func TestSecurity5ReAddByANewOwnerHonoursMuteAndCooldown(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend", "pending")
	stranger, friend, pending := u[0], u[1], u[2]
	c.follow(t, friend, owner)
	handOver := func(group string) {
		t.Helper()
		c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+owner.AccountID, nil)
		if role := c.scalarText(t, `SELECT role FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, friend.AccountID); role != "owner" {
			t.Fatalf("the friend is %q after the owner left, want owner", role)
		}
	}
	readd := func(group string) (int, map[string]any) {
		return c.do(t, friend, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{stranger.AccountID}})
	}

	// A mute from the stranger against the first adder holds against the next owner.
	group := str(c.mustDo(t, 201, owner, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend.AccountID}, "title": "Fittings"}), "id")
	c.mustDo(t, 204, stranger, "DELETE", "/conversations/"+group+"/members/"+stranger.AccountID, nil)
	handOver(group)
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID)
	c.open(t, owner, pending, "hello")
	status, out := readd(group)
	wantStatus, wantOut := c.direct(t, owner, pending, "again")
	if status != 409 || errCode(out) != "request_pending" || wantStatus != status || fmt.Sprint(wantOut) != fmt.Sprint(out) {
		t.Fatalf("a new owner re-adding someone who left the first adder's request: %d %v, want 409 request_pending as a request waiting answers (%d %v)", status, out, wantStatus, wantOut)
	}
	if n := c.requests(t, stranger); n != 0 {
		t.Fatalf("the stranger holds %d Requests rows after a refused re-add", n)
	}

	// A removal inside the hour pauses a re-add by anyone who owns the group.
	friend2 := c.adults(t, "friend2")[0]
	c.follow(t, friend2, owner)
	owner2 := c.designer(t, "owner2")
	c.adult(t, owner2)
	c.follow(t, friend2, owner2)
	group2 := str(c.mustDo(t, 201, owner2, "POST", "/conversations", map[string]any{
		"members": []string{stranger.AccountID, friend2.AccountID}, "title": "Atelier"}), "id")
	c.mustDo(t, 204, owner2, "DELETE", "/conversations/"+group2+"/members/"+stranger.AccountID, nil)
	c.mustDo(t, 204, owner2, "DELETE", "/conversations/"+group2+"/members/"+owner2.AccountID, nil)
	status, out = c.do(t, friend2, "POST", "/conversations/"+group2+"/members", map[string]any{"members": []string{stranger.AccountID}})
	if status != 429 {
		t.Fatalf("a new owner re-adding someone the first owner removed a minute ago: %d %v, want 429", status, out)
	}
	if n := c.requests(t, stranger); n != 0 {
		t.Fatalf("the stranger holds %d Requests rows after a refused re-add", n)
	}
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '2 hours' WHERE conversation_id = $1 AND account_id = $2`, group2, stranger.AccountID)
	c.mustDo(t, 200, friend2, "POST", "/conversations/"+group2+"/members", map[string]any{"members": []string{stranger.AccountID}})
	if by := c.scalarText(t, `SELECT added_by::text FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group2, stranger.AccountID); by != owner2.AccountID {
		t.Fatalf("the re-added row names %s as its adder, want the first adder %s", by, owner2.AccountID)
	}
}

// COMMENT 6: every default-ignorable code point is invisible to the link fold.
func TestSecurity5RequestsHideLinksDottedWithDefaultIgnorableCodePoints(t *testing.T) {
	c := newChat(t)
	sender, to := c.user(t, "sender"), c.user(t, "to")
	c.adult(t, sender, to)
	variants := []rune{0x17B4, 0x17B5, 0x180B, 0x180C, 0x180D, 0x180F, 0xE0100, 0xE01EF, 0x115F, 0x3164}
	var words []string
	for _, r := range variants {
		words = append(words, "see evil."+string(r)+"com/login now")
	}
	conv := c.open(t, sender, to, strings.Join(words, " and "))
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	got := str(items(t, msgs)[0], "body")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	prev := str(items(t, inbox)[0]["last_message"].(map[string]any), "preview")
	if strings.Contains(got, "evil") || strings.Contains(got, "login") || strings.Count(got, "[link removed]") != len(variants) {
		t.Errorf("the request message still shows a link: %q", got)
	}
	if strings.Contains(prev, "evil") || strings.Contains(prev, "login") {
		t.Errorf("the request preview still shows a link: %q", prev)
	}
}

// COMMENT 7: a name and a username are text the sender chose; no field a
// request viewer sees carries a link.
func TestSecurity5RequestsHideLinksInNamesAndUsernames(t *testing.T) {
	c := newChat(t)
	sender := c.designer(t, "sender")
	u := c.adults(t, "to", "other", "third")
	c.adult(t, sender)
	to, other, third := u[0], u[1], u[2]
	c.sql(t, `UPDATE account SET display_name = 'Pay at evil.com/x', username = 'pay.evil.com' WHERE id = $1`, sender.AccountID)
	c.sql(t, `UPDATE designer_profile SET display_name = 'Pay at evil.com/x' WHERE account_id = $1`, sender.AccountID)
	clean := func(where string, v any) {
		t.Helper()
		if text := fmt.Sprint(v); strings.Contains(text, "evil") {
			t.Errorf("%s shows the link: %s", where, text)
		}
	}

	conv := c.open(t, sender, to, "hello")
	_, inbox := c.do(t, to, "GET", "/inbox?folder=requests", nil)
	row := items(t, inbox)[0]
	clean("the inbox participants", row["participants"])
	clean("the inbox title", row["title"])
	_, view := c.do(t, to, "GET", "/conversations/"+conv, nil)
	clean("the conversation's members", view["members"])
	clean("the conversation's requester", view["request"])
	_, msgs := c.do(t, to, "GET", "/conversations/"+conv+"/messages", nil)
	clean("a message's sender", items(t, msgs)[0]["sender"])
	_, notes := c.do(t, to, "GET", "/notifications", nil)
	if len(items(t, notes)) == 0 {
		t.Fatal("the request left no notification")
	}
	for _, n := range items(t, notes) {
		clean("a notification's actor", n["actor"])
		clean("a notification's text", n["text"])
	}

	// A group request is the same for each of its members.
	group := str(c.mustDo(t, 201, sender, "POST", "/conversations", map[string]any{"members": []string{other.AccountID, third.AccountID}, "title": "Fittings"}), "id")
	_, view = c.do(t, other, "GET", "/conversations/"+group, nil)
	clean("a group's members", view["members"])
	_, msgs = c.do(t, other, "GET", "/conversations/"+group+"/messages", nil)
	for _, m := range items(t, msgs) {
		clean("a group message's sender", m["sender"])
	}

	// Once accepted the name reads as it is.
	c.mustDo(t, 200, other, "POST", "/conversations/"+group+"/accept", nil)
	_, view = c.do(t, other, "GET", "/conversations/"+group, nil)
	if !strings.Contains(fmt.Sprint(view["members"]), "evil.com") {
		t.Errorf("an accepted group shows %v, want the plain names", view["members"])
	}
}

// COMMENT 8: row-level security and the member guard consult mutes, blocks and
// the age rule, and an owner never changes who added a member.
func TestSecurity5OwnerRawSQLHonoursMutesBlocksAndAdders(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	c.adult(t, owner)
	u := c.adults(t, "stranger", "friend", "muted", "blockedme", "iblocked", "fresh")
	stranger, friend, muted, blockedMe, iBlocked, fresh := u[0], u[1], u[2], u[3], u[4], u[5]
	minor := c.user(t, "minor")
	c.follow(t, friend, owner)
	group := c.groupWith(t, owner, stranger, friend, "Atelier")
	c.sql(t, `INSERT INTO message_mute (account_id, muted_id, until) VALUES ($1, $2, now() + interval '30 days')`, muted.AccountID, owner.AccountID)
	c.sql(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2), ($3, $4)`, blockedMe.AccountID, owner.AccountID, owner.AccountID, iBlocked.AccountID)
	insert := func(target *chatUser) bool {
		n, err := c.asAccountExec(t, owner, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by, request_started_at)
			VALUES ($1, $2, 'member', 'requested', $3, now())`, group, target.AccountID, owner.AccountID)
		if changed(n, err) {
			c.sql(t, `DELETE FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, target.AccountID)
			return true
		}
		return false
	}
	for name, who := range map[string]*chatUser{
		"an account that muted the owner":     muted,
		"an account that blocked the owner":   blockedMe,
		"an account the owner blocked":        iBlocked,
		"a minor, who takes no group request": minor,
	} {
		if insert(who) {
			t.Errorf("the owner wrote a first request for %s", name)
		}
	}
	if !insert(fresh) {
		t.Error("the owner could not write the plain first request the service writes")
	}

	// The owner never changes who added a member, even to themselves.
	c.mustDo(t, 204, owner, "DELETE", "/conversations/"+group+"/members/"+owner.AccountID, nil)
	if n, err := c.asAccountExec(t, friend, `UPDATE conversation_member SET added_by = $3 WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID, friend.AccountID); changed(n, err) {
		t.Error("the new owner took over a member row's adder")
	}
	if n, err := c.asAccountExec(t, friend, `UPDATE conversation_member SET added_by = $3 WHERE conversation_id = $1 AND account_id = $2`, group, friend.AccountID, friend.AccountID); changed(n, err) {
		t.Error("the new owner changed the adder of their own row")
	}
	if by := c.scalarText(t, `SELECT added_by::text FROM conversation_member WHERE conversation_id = $1 AND account_id = $2`, group, stranger.AccountID); by != owner.AccountID {
		t.Errorf("the stranger's row names %s as its adder, want %s", by, owner.AccountID)
	}
}
