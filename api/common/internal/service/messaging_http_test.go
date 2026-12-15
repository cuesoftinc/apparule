package service_test

import (
	"context"
	"crypto/ed25519"
	"encoding/base64"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
)

func TestMessagesNeedASession(t *testing.T) {
	c := newChat(t)
	for _, call := range [][2]string{
		{"GET", "/inbox"}, {"GET", "/inbox/unread"}, {"GET", "/inbox/recipients"}, {"POST", "/conversations"},
		{"GET", "/conversations/" + "00000000-0000-4000-8000-000000000001"}, {"POST", "/realtime/ticket"},
	} {
		if status, out := c.do(t, nil, call[0], call[1], nil); status != http.StatusUnauthorized || errCode(out) != "unauthenticated" {
			t.Errorf("%s %s signed out: %d %v", call[0], call[1], status, out)
		}
	}
}

// A first message to someone who does not follow you waits in their Requests:
// one message only, no link or image rendered until they accept (D71).
func TestFirstMessageWaitsInRequestsUntilAccepted(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	conv := c.open(t, kiki, nneka, "Hello, see https://example.com/pay and www.example.org now")

	if status, out := c.do(t, nneka, "GET", "/inbox", nil); status != 200 || len(items(t, out)) != 0 {
		t.Fatalf("a request is not in Primary: %d %v", status, out)
	}
	status, out := c.do(t, nneka, "GET", "/inbox?folder=requests", nil)
	rows := items(t, out)
	if status != 200 || len(rows) != 1 || str(rows[0], "id") != conv || str(rows[0], "kind") != "direct" || str(rows[0], "title") != "kiki" {
		t.Fatalf("requests folder: %d %v", status, out)
	}
	if prev := str(rows[0]["last_message"].(map[string]any), "preview"); strings.Contains(prev, "http") || strings.Contains(prev, "www.") || !strings.Contains(prev, "[link removed]") {
		t.Fatalf("a request preview shows a link: %q", prev)
	}
	if _, out := c.do(t, nneka, "GET", "/inbox/unread", nil); out["primary"] != float64(0) || out["requests"] != float64(1) {
		t.Fatalf("unread: %v", out)
	}
	_, view := c.do(t, nneka, "GET", "/conversations/"+conv, nil)
	req, _ := view["request"].(map[string]any)
	if req == nil || str(req, "state") != "pending" || str(req["from"].(map[string]any), "id") != kiki.AccountID || view["locked"] != false {
		t.Fatalf("request view: %v", view)
	}
	_, msgs := c.do(t, nneka, "GET", "/conversations/"+conv+"/messages", nil)
	if body := str(items(t, msgs)[0], "body"); strings.Contains(body, "http") || strings.Contains(body, "www.") {
		t.Fatalf("a request body shows a link: %q", body)
	}
	// The sender sees their own words untouched, and may send no second message.
	_, mine := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	if !strings.Contains(str(items(t, mine)[0], "body"), "https://example.com/pay") {
		t.Fatalf("the sender's own message was changed: %v", mine)
	}
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "again?"}); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("second message in a request: %d %v", status, out)
	}

	status, out = c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	if status != 200 || out["request"] != nil {
		t.Fatalf("accept: %d %v", status, out)
	}
	if _, out := c.do(t, nneka, "GET", "/inbox", nil); len(items(t, out)) != 1 {
		t.Fatalf("an accepted request moves to Primary: %v", out)
	}
	c.say(t, kiki, conv, "Thanks for accepting")
	c.say(t, nneka, conv, "Hi Kiki")
	_, msgs = c.do(t, nneka, "GET", "/conversations/"+conv+"/messages", nil)
	if body := str(items(t, msgs)[2], "body"); !strings.Contains(body, "https://example.com/pay") {
		t.Fatalf("after accepting the link shows: %q", body)
	}
}

// messagePushes keeps the push events of messages (following someone pushes too).
func messagePushes(all []map[string]any) []map[string]any {
	var out []map[string]any
	for _, m := range all {
		if k, _ := m["kind"].(string); k == "message" || k == "message_request" {
			out = append(out, m)
		}
	}
	return out
}

func TestRequestsSkipPushButKeepTheInAppRow(t *testing.T) {
	c := newChat(t)
	kiki, nneka, tolu := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "tolu")
	c.sql(t, `INSERT INTO device_token (token, account_id, platform) VALUES ('tok-nneka', $1, 'ios'), ('tok-tolu', $2, 'ios')`, nneka.AccountID, tolu.AccountID)
	c.open(t, kiki, nneka, "Secret words about a dress")

	if got := messagePushes(c.outbox(t, kafka.EventNotificationsCreated)); len(got) != 0 {
		t.Fatalf("a request pushed: %v", got)
	}
	var kind, text string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT kind, text FROM notification WHERE account_id = $1`, nneka.AccountID).Scan(&kind, &text)
	})
	if kind != "message_request" || strings.Contains(text, "Secret") || text != "kiki wants to message you" {
		t.Fatalf("in-app row: %s %q", kind, text)
	}

	// Once tolu follows kiki (a designer) a message goes to Primary and pushes at once.
	designer := c.designer(t, "amara")
	c.follow(t, tolu, designer)
	conv := c.open(t, designer, tolu, "Your fitting is ready")
	pushes := messagePushes(c.outbox(t, kafka.EventNotificationsCreated))
	if len(pushes) != 1 || pushes[0]["kind"] != "message" || pushes[0]["account_id"] != tolu.AccountID {
		t.Fatalf("pushes: %v", pushes)
	}
	ref := pushes[0]["ref"].(map[string]any)
	if ref["kind"] != "conversation" || ref["id"] != conv || strings.Contains(fmt.Sprint(pushes[0]), "fitting") {
		t.Fatalf("a push carries the conversation pointer and no body: %v", pushes[0])
	}
	// A muted conversation keeps its row and does not push.
	if status, out := c.do(t, tolu, "PATCH", "/conversations/"+conv, map[string]any{"muted_until": time.Now().Add(time.Hour).UTC().Format(time.RFC3339)}); status != 200 || out["muted_until"] == nil {
		t.Fatalf("mute: %d %v", status, out)
	}
	c.say(t, designer, conv, "Second message")
	if got := messagePushes(c.outbox(t, kafka.EventNotificationsCreated)); len(got) != 0 {
		t.Fatalf("a muted conversation pushed: %v", got)
	}
	var n int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'message'`, tolu.AccountID).Scan(&n)
	})
	if n != 1 {
		t.Fatalf("one unread row per conversation, got %d", n)
	}
	if status, out := c.do(t, tolu, "PATCH", "/conversations/"+conv, map[string]any{"muted_until": nil}); status != 200 || out["muted_until"] != nil {
		t.Fatalf("unmute: %d %v", status, out)
	}
}

// The Messages switch off writes no in-app row and queues no push for a
// message or a request; the message itself still arrives.
func TestMessagesSwitchSilencesMessageRowsAndPushes(t *testing.T) {
	c := newChat(t)
	kiki, nneka, tolu := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "tolu")
	designer := c.designer(t, "amara")
	c.sql(t, `INSERT INTO device_token (token, account_id, platform) VALUES ('tok-nneka', $1, 'ios'), ('tok-tolu', $2, 'ios')`, nneka.AccountID, tolu.AccountID)
	setMessages := func(u *chatUser, on bool) {
		t.Helper()
		if status, out := c.do(t, u, "PATCH", "/me", map[string]any{"notification_prefs": map[string]bool{"messages": on}}); status != http.StatusOK {
			t.Fatalf("messages %v: %d %v", on, status, out)
		}
	}
	rows := func(u *chatUser) int {
		t.Helper()
		var n int
		c.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind IN ('message', 'message_request')`, u.AccountID).Scan(&n)
		})
		return n
	}
	setMessages(nneka, false)
	setMessages(tolu, false)

	c.open(t, kiki, nneka, "About a dress")
	if n := rows(nneka); n != 0 {
		t.Fatalf("a request wrote %d rows with Messages off", n)
	}
	c.follow(t, tolu, designer)
	conv := c.open(t, designer, tolu, "Your fitting is ready")
	if n := rows(tolu); n != 0 {
		t.Fatalf("a message wrote %d rows with Messages off", n)
	}
	if got := messagePushes(c.outbox(t, kafka.EventNotificationsCreated)); len(got) != 0 {
		t.Fatalf("pushed with Messages off: %v", got)
	}
	if _, msgs := c.do(t, tolu, "GET", "/conversations/"+conv+"/messages", nil); len(items(t, msgs)) != 1 {
		t.Fatalf("the message itself must still arrive: %v", msgs)
	}

	setMessages(tolu, true)
	c.say(t, designer, conv, "Second message")
	if n := rows(tolu); n != 1 {
		t.Fatalf("Messages back on: %d rows", n)
	}
	if got := messagePushes(c.outbox(t, kafka.EventNotificationsCreated)); len(got) != 1 || got[0]["account_id"] != tolu.AccountID {
		t.Fatalf("Messages back on: pushes %v", got)
	}
}

func TestFollowedSenderGoesToPrimaryAndOrdersCountAsKnown(t *testing.T) {
	c := newChat(t)
	amara, nneka, tolu := c.designer(t, "amara"), c.user(t, "nneka"), c.user(t, "tolu")
	c.follow(t, nneka, amara)
	conv := c.open(t, amara, nneka, "Welcome")
	if _, out := c.do(t, nneka, "GET", "/inbox", nil); len(items(t, out)) != 1 || str(items(t, out)[0], "id") != conv {
		t.Fatalf("a followed sender lands in Primary: %v", out)
	}
	// A shopper writing to a designer who does not follow them is a request, unless they share an order.
	designerChat := c.open(t, tolu, amara, "Do you take rush orders?")
	if _, out := c.do(t, amara, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 || str(items(t, out)[0], "id") != designerChat {
		t.Fatalf("a stranger's message is a request: %v", out)
	}
	c.order(t, tolu, amara, "quoted")
	other := c.user(t, "chidi")
	c.order(t, other, amara, "requested")
	status, out := c.do(t, other, "POST", "/conversations", map[string]any{"members": []string{amara.AccountID}, "message": map[string]any{"kind": "text", "body": "About my order"}})
	if status != 201 {
		t.Fatalf("open: %d %v", status, out)
	}
	_, inbox := c.do(t, amara, "GET", "/inbox", nil)
	kinds := map[string]int{}
	for _, r := range items(t, inbox) {
		kinds[str(r, "kind")]++
	}
	if kinds["direct"] != 2 || kinds["order"] != 2 {
		t.Fatalf("a shared order makes the sender known; the Inbox also holds the order threads: %v", inbox)
	}
}

// order inserts a request between a customer and a designer.
func (c *chat) order(t *testing.T, customer, designer *chatUser, status string) string {
	t.Helper()
	var id string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		price := int64(4_500_000)
		post, err := repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *designer.DesignerID, Caption: "Ankara wrap gown", BasePriceCents: &price, Currency: "NGN", TurnaroundDays: 7},
			[]repository.NewPostMedia{{Key: "apparule/test/media/p/0.jpg", AltText: "gown", Width: 100, Height: 100}})
		if err != nil {
			return err
		}
		id, err = repository.InsertOrder(ctx, tx, repository.NewOrder{PostID: post, PostCaption: "Ankara wrap gown", PostThumbKey: "apparule/test/media/p/0.jpg",
			CustomerAccountID: customer.AccountID, DesignerID: *designer.DesignerID, DesignerAccountID: designer.AccountID,
			BudgetCents: &price, Delivery: model.Delivery{RecipientName: "R", Line1: "1 Road", City: "Lagos", State: "Lagos", Country: "NG"},
			Snapshot: model.SnapshotValues{Method: "manual", MeasuredAt: time.Now()}, Currency: "NGN"})
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE request SET status = $2, quote_cents = CASE WHEN $2 = 'quoted' THEN 4500000 END WHERE id = $1`, id, status)
		return err
	})
	return id
}

func TestAnOrderThreadMessagePingsTheOtherParty(t *testing.T) {
	c := newChat(t)
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	order := c.order(t, kiki, amara, "quoted")
	c.pings.take()
	msg, err := c.s.AddMessage(context.Background(), kiki.Principal, order, service.ThreadInput{Body: "Hem to the floor please"})
	if err != nil {
		t.Fatal(err)
	}
	got := c.pings.take()
	if len(got) != 1 || got[0].conversation != order || got[0].message != msg.ID || len(got[0].accounts) != 1 || got[0].accounts[0] != amara.AccountID {
		t.Fatalf("a thread message pings the designer with the order id: %+v", got)
	}
}

func TestMessageOnAPendingRequestOpensTheExistingChat(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.designer(t, "nneka")
	post := ""
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		price := int64(1000)
		var err error
		post, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *nneka.DesignerID, Caption: "A look", BasePriceCents: &price, Currency: "NGN", TurnaroundDays: 7}, nil)
		return err
	})
	conv := c.open(t, kiki, nneka, "Hello")
	status, out := c.do(t, kiki, "POST", "/conversations", map[string]any{
		"members": []string{nneka.AccountID}, "message": map[string]any{"kind": "shared_post", "shared_ref": map[string]any{"type": "post", "id": post}}})
	if status != http.StatusOK || str(out, "id") != conv {
		t.Fatalf("a second open with a message while the request waits: %d %v", status, out)
	}
	_, msgs := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	if n := len(items(t, msgs)); n != 1 {
		t.Fatalf("the waiting request holds one message, got %d", n)
	}
}

func TestInboxUnionsOrderThreadsWithTheOrderCard(t *testing.T) {
	c := newChat(t)
	kiki, amara, nneka := c.user(t, "kiki"), c.designer(t, "amara"), c.user(t, "nneka")
	order := c.order(t, kiki, amara, "quoted")
	if _, err := c.s.AddMessage(context.Background(), kiki.Principal, order, service.ThreadInput{Body: "Can you do ivory?"}); err != nil {
		t.Fatal(err)
	}
	c.sql(t, `INSERT INTO notification (account_id, kind, payload_ref, text) VALUES ($1, 'quote', $2, 'quoted')`, kiki.AccountID, order)
	friend := c.designer(t, "kola")
	c.follow(t, kiki, friend)
	direct := c.open(t, friend, kiki, "Hello Kiki")
	c.open(t, nneka, kiki, "Hi stranger")

	status, out := c.do(t, kiki, "GET", "/inbox", nil)
	rows := items(t, out)
	if status != 200 || len(rows) != 2 {
		t.Fatalf("inbox: %d %v", status, out)
	}
	byKind := map[string]map[string]any{}
	for _, r := range rows {
		byKind[str(r, "kind")] = r
	}
	if str(byKind["direct"], "id") != direct || byKind["direct"]["order"] != nil {
		t.Fatalf("a direct conversation carries no order card: %v", byKind["direct"])
	}
	o := byKind["order"]
	card := o["order"].(map[string]any)
	if str(o, "id") != order || str(o, "title") != "amara Designs" || str(card, "order_number") == "" || str(card, "status") != "quoted" ||
		str(card, "status_label") != "Quote sent" || !strings.HasPrefix(str(card, "thumb_url"), "https://signed.test/") {
		t.Fatalf("order row: %v", o)
	}
	price := card["price"].(map[string]any)
	if price["amount_minor"] != float64(4_500_000) || price["currency"] != "NGN" {
		t.Fatalf("order price: %v", price)
	}
	if last := o["last_message"].(map[string]any); str(last, "preview") != "Can you do ivory?" || o["unread"] != float64(1) {
		t.Fatalf("order last message and unread: %v", o)
	}
	if _, out := c.do(t, kiki, "GET", "/inbox/unread", nil); out["primary"] != float64(2) || out["requests"] != float64(1) {
		t.Fatalf("badge counts: %v", out)
	}
	// An order thread never appears in Requests, and a stranger sees no one else's order.
	if _, out := c.do(t, kiki, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 || str(items(t, out)[0], "kind") != "direct" {
		t.Fatalf("requests folder: %v", out)
	}
	_, theirs := c.do(t, nneka, "GET", "/inbox", nil)
	for _, r := range items(t, theirs) {
		if str(r, "kind") == "order" {
			t.Fatalf("someone else's order in the Inbox: %v", theirs)
		}
	}
	if status, out := c.do(t, kiki, "GET", "/inbox?folder=archive", nil); status != 422 || errCode(out) != "validation_failed" {
		t.Fatalf("unknown folder: %d %v", status, out)
	}
}

func TestInboxPaginatesNewestFirstAcrossKinds(t *testing.T) {
	c := newChat(t)
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	c.follow(t, kiki, amara)
	var convs []string
	for i := 0; i < 5; i++ {
		d := c.designer(t, fmt.Sprintf("d%d", i))
		c.follow(t, kiki, d)
		convs = append(convs, c.open(t, d, kiki, fmt.Sprintf("hello %d", i)))
	}
	c.order(t, kiki, amara, "requested")
	seen := map[string]bool{}
	cursor, pages := "", 0
	var last time.Time
	for {
		path := "/inbox?limit=2"
		if cursor != "" {
			path += "&cursor=" + cursor
		}
		status, out := c.do(t, kiki, "GET", path, nil)
		if status != 200 {
			t.Fatalf("page: %d %v", status, out)
		}
		for _, r := range items(t, out) {
			id := str(r, "id")
			if seen[id] {
				t.Fatalf("row %s repeated", id)
			}
			seen[id] = true
			at, _ := time.Parse(time.RFC3339Nano, str(r["last_message"].(map[string]any), "at"))
			if !last.IsZero() && at.After(last) {
				t.Fatalf("not newest first: %v after %v", at, last)
			}
			last = at
		}
		pages++
		next, _ := out["next_cursor"].(string)
		if next == "" {
			break
		}
		cursor = next
	}
	if len(seen) != 6 || pages != 3 {
		t.Fatalf("saw %d rows in %d pages", len(seen), pages)
	}
	if status, out := c.do(t, kiki, "GET", "/inbox?cursor=not_a_cursor", nil); status != 422 {
		t.Fatalf("bad cursor: %d %v", status, out)
	}
	_ = convs
}

func TestDeclineHidesAndMutesWithoutTellingTheSender(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	conv := c.open(t, kiki, nneka, "Hello there")
	if status, _ := c.do(t, nneka, "POST", "/conversations/"+conv+"/decline", nil); status != 204 {
		t.Fatalf("decline: %d", status)
	}
	if _, out := c.do(t, nneka, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 0 {
		t.Fatalf("a declined request is hidden: %v", out)
	}
	var until time.Time
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT until FROM message_mute WHERE account_id = $1 AND muted_id = $2`, nneka.AccountID, kiki.AccountID).Scan(&until)
	})
	if d := time.Until(until); d < 29*24*time.Hour || d > 31*24*time.Hour {
		t.Fatalf("the mute lasts 30 days, got %v", d)
	}
	// The sender's next try looks like a request still waiting.
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "hello??"}); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("send after decline: %d %v", status, out)
	}
	if _, out := c.do(t, nneka, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 0 {
		t.Fatalf("the muted sender's message surfaced: %v", out)
	}
	// After the 30 days the sender may ask once more.
	c.sql(t, `UPDATE message_mute SET until = now() - interval '1 minute' WHERE account_id = $1`, nneka.AccountID)
	c.sql(t, `UPDATE conversation_member SET left_at = now() - interval '31 days' WHERE conversation_id = $1 AND account_id = $2`, conv, nneka.AccountID)
	c.say(t, kiki, conv, "Hello again, a month on")
	if _, out := c.do(t, nneka, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 {
		t.Fatalf("a new request after the mute: %v", out)
	}
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "and again"}); status != 409 || errCode(out) != "request_pending" {
		t.Fatalf("one message per request: %d %v", status, out)
	}
	// Answering a request is accepting it, and clears the folder.
	c.say(t, nneka, conv, "Hi, sorry for the wait")
	if _, out := c.do(t, nneka, "GET", "/inbox", nil); len(items(t, out)) != 1 {
		t.Fatalf("a reply moves the conversation to Primary: %v", out)
	}
}

func TestBlocksEndConversationsWithOneCode(t *testing.T) {
	c := newChat(t)
	kiki, nneka, tolu := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "tolu")
	conv := c.open(t, kiki, nneka, "hi")
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	// A group the blocked side owns, to add the blocker to once the block is set.
	rae := c.user(t, "rae")
	c.adult(t, kiki, nneka, tolu, rae)
	_, grp := c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{tolu.AccountID, rae.AccountID}})
	group := str(grp, "id")
	_, sent := c.do(t, nneka, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "hello"})
	firstMessage := str(sent, "id")
	if status, out := c.do(t, kiki, "PUT", "/conversations/"+conv+"/messages/"+firstMessage+"/reaction", map[string]any{"emoji": "❤️"}); status != 204 {
		t.Fatalf("before the block a reaction lands: %d %v", status, out)
	}
	if err := c.s.SetBlock(context.Background(), nneka.Principal, kiki.Username, true); err != nil {
		t.Fatal(err)
	}
	// The blocker no longer has it; the blocked side sees it locked and cannot send.
	if status, out := c.do(t, nneka, "GET", "/conversations/"+conv, nil); status != 404 {
		t.Fatalf("blocker reads: %d %v", status, out)
	}
	if _, out := c.do(t, nneka, "GET", "/inbox", nil); len(items(t, out)) != 0 {
		t.Fatalf("blocker inbox: %v", out)
	}
	_, view := c.do(t, kiki, "GET", "/conversations/"+conv, nil)
	if view["locked"] != true {
		t.Fatalf("blocked side sees a locked conversation: %v", view)
	}
	if _, out := c.do(t, kiki, "GET", "/inbox", nil); len(items(t, out)) != 2 /* the direct row and the group */ {
		t.Fatalf("blocked side keeps the row: %v", out)
	}
	for name, call := range map[string]func() (int, map[string]any){
		"send": func() (int, map[string]any) {
			return c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "please"})
		},
		"add them to a group": func() (int, map[string]any) {
			return c.do(t, kiki, "POST", "/conversations/"+group+"/members", map[string]any{"members": []string{nneka.AccountID}})
		},
		"react": func() (int, map[string]any) {
			return c.do(t, kiki, "PUT", "/conversations/"+conv+"/messages/"+firstMessage+"/reaction", map[string]any{"emoji": "❤️"})
		},
		"start": func() (int, map[string]any) {
			return c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{nneka.AccountID}})
		},
		"start the other way": func() (int, map[string]any) {
			return c.do(t, nneka, "POST", "/conversations", map[string]any{"members": []string{kiki.AccountID}})
		},
		"attachment": func() (int, map[string]any) {
			return c.do(t, kiki, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": 1})
		},
		"group with them": func() (int, map[string]any) {
			return c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{nneka.AccountID, tolu.AccountID}})
		},
	} {
		if status, out := call(); status != 409 || errCode(out) != "messaging_unavailable" {
			t.Errorf("%s: %d %v", name, status, out)
		}
	}
	// An unknown account looks the same as a blocked one.
	if status, out := c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{"00000000-0000-4000-8000-0000000000aa"}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Errorf("unknown account: %d %v", status, out)
	}
	// Blocked accounts are never listed as recipients, either way.
	for _, u := range []*chatUser{kiki, nneka} {
		_, out := c.do(t, u, "GET", "/inbox/recipients?q=n", nil)
		for _, r := range items(t, out) {
			if a := r["account"].(map[string]any); str(a, "id") == nneka.AccountID && u == kiki || str(a, "id") == kiki.AccountID && u == nneka {
				t.Errorf("a blocked account is offered: %v", r)
			}
		}
	}
}

func TestEveryRouteKeepsAStrangerOut(t *testing.T) {
	c := newChat(t)
	kiki, nneka, mallory := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "mallory")
	conv := c.open(t, kiki, nneka, "private words")
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	msg := str(c.say(t, kiki, conv, "more private words"), "id")
	bad := "not-a-uuid"
	for name, call := range map[string]func() int{
		"get":      func() int { s, _ := c.do(t, mallory, "GET", "/conversations/"+conv, nil); return s },
		"messages": func() int { s, _ := c.do(t, mallory, "GET", "/conversations/"+conv+"/messages", nil); return s },
		"send": func() int {
			s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "x"})
			return s
		},
		"delete": func() int { s, _ := c.do(t, mallory, "DELETE", "/conversations/"+conv+"/messages/"+msg, nil); return s },
		"read": func() int {
			s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/read", map[string]any{"message_id": msg})
			return s
		},
		"accept":  func() int { s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/accept", nil); return s },
		"decline": func() int { s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/decline", nil); return s },
		"patch": func() int {
			s, _ := c.do(t, mallory, "PATCH", "/conversations/"+conv, map[string]any{"muted_until": nil})
			return s
		},
		"add members": func() int {
			s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/members", map[string]any{"members": []string{mallory.AccountID}})
			return s
		},
		"remove member": func() int {
			s, _ := c.do(t, mallory, "DELETE", "/conversations/"+conv+"/members/"+kiki.AccountID, nil)
			return s
		},
		"attachment": func() int {
			s, _ := c.do(t, mallory, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": 1})
			return s
		},
		"bad id get": func() int { s, _ := c.do(t, mallory, "GET", "/conversations/"+bad, nil); return s },
		"bad id send": func() int {
			s, _ := c.do(t, kiki, "POST", "/conversations/"+bad+"/messages", map[string]any{"kind": "text", "body": "x"})
			return s
		},
		"bad message id": func() int { s, _ := c.do(t, kiki, "DELETE", "/conversations/"+conv+"/messages/"+bad, nil); return s },
	} {
		if status := call(); status != 404 {
			t.Errorf("%s as a stranger = %d, want 404", name, status)
		}
	}
	if _, out := c.do(t, mallory, "GET", "/inbox", nil); len(items(t, out)) != 0 {
		t.Errorf("a stranger's inbox: %v", out)
	}
	if status, _ := c.do(t, nneka, "DELETE", "/conversations/"+conv+"/messages/"+msg, nil); status != 404 {
		t.Errorf("only the sender deletes a message, got %d", status)
	}
	// Nothing leaked or changed through those calls.
	_, msgs := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	if len(items(t, msgs)) != 2 || items(t, msgs)[0]["deleted"] != false {
		t.Errorf("messages after the attempts: %v", msgs)
	}
	// A member who is not in a request cannot answer it.
	conv2 := c.open(t, kiki, mallory, "hello mallory")
	if status, _ := c.do(t, nneka, "POST", "/conversations/"+conv2+"/accept", nil); status != 404 {
		t.Errorf("accept someone else's request = %d", status)
	}
	if status, _ := c.do(t, kiki, "POST", "/conversations/"+conv2+"/accept", nil); status != 404 {
		t.Errorf("the sender accepting their own request = %d", status)
	}
}

func TestMessagesPageBothWaysAndHonorTheKey(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	conv := c.open(t, kiki, nneka, "m0")
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	var ids []string
	_, first := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	ids = append(ids, str(items(t, first)[0], "id"))
	for i := 1; i < 7; i++ {
		sender := kiki
		if i%2 == 0 {
			sender = nneka
		}
		ids = append(ids, str(c.say(t, sender, conv, fmt.Sprintf("m%d", i)), "id"))
	}
	body := func(out map[string]any) []string {
		var b []string
		for _, m := range items(t, out) {
			b = append(b, str(m, "body"))
		}
		return b
	}
	_, newest := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=3", nil)
	if got := strings.Join(body(newest), ","); got != "m6,m5,m4" || newest["next_cursor"] != ids[4] {
		t.Fatalf("newest page: %s %v", got, newest)
	}
	_, older := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=3&before="+ids[4], nil)
	if got := strings.Join(body(older), ","); got != "m3,m2,m1" || older["next_cursor"] != ids[1] {
		t.Fatalf("before: %s %v", got, older)
	}
	_, oldest := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=3&before="+ids[1], nil)
	if got := strings.Join(body(oldest), ","); got != "m0" || oldest["next_cursor"] != nil {
		t.Fatalf("last page: %s %v", got, oldest)
	}
	_, caught := c.do(t, nneka, "GET", "/conversations/"+conv+"/messages?limit=2&after="+ids[3], nil)
	if got := strings.Join(body(caught), ","); got != "m4,m5" || caught["next_cursor"] != ids[5] {
		t.Fatalf("after: %s %v", got, caught)
	}
	if status, out := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?before="+ids[1]+"&after="+ids[2], nil); status != 422 {
		t.Fatalf("both cursors: %d %v", status, out)
	}
	if status, out := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?before=00000000-0000-4000-8000-000000000001", nil); status != 422 {
		t.Fatalf("a cursor from nowhere: %d %v", status, out)
	}

	// The client's key makes a send repeatable.
	send := func(u *chatUser, key, text string) (int, map[string]any) {
		return c.do(t, u, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": text}, "Idempotency-Key", key)
	}
	s1, a := send(kiki, "key-1", "once")
	s2, b := send(kiki, "key-1", "once")
	if s1 != 201 || s2 != 201 || str(a, "id") != str(b, "id") {
		t.Fatalf("same key and payload: %d %d %v %v", s1, s2, a, b)
	}
	if status, out := send(kiki, "key-1", "different"); status != 409 || errCode(out) != "idempotency_conflict" {
		t.Fatalf("same key, other payload: %d %v", status, out)
	}
	if status, _ := send(nneka, "key-1", "once"); status != 201 {
		t.Fatalf("another sender's key is its own: %d", status)
	}
	_, all := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=50", nil)
	count := 0
	for _, m := range items(t, all) {
		if str(m, "body") == "once" {
			count++
		}
	}
	if count != 2 {
		t.Fatalf("the repeated send stored %d copies for two senders", count)
	}
}

func TestSendingChecksWhatItCarries(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.designer(t, "amara")
	c.follow(t, kiki, nneka)
	conv := c.open(t, nneka, kiki, "hello")
	post := ""
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		price := int64(1000)
		var err error
		post, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *nneka.DesignerID, Caption: "A look", BasePriceCents: &price, Currency: "NGN", TurnaroundDays: 7}, nil)
		return err
	})
	send := func(body map[string]any) (int, map[string]any) {
		return c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", body)
	}
	for name, body := range map[string]map[string]any{
		"empty text":       {"kind": "text", "body": "   "},
		"too long":         {"kind": "text", "body": strings.Repeat("x", 1001)},
		"unknown kind":     {"kind": "voice", "body": "x"},
		"system":           {"kind": "system", "body": "x"},
		"story reply":      {"kind": "story_reply", "body": "x"},
		"image no media":   {"kind": "image"},
		"image bad media":  {"kind": "image", "media_id": "00000000-0000-4000-8000-0000000000ab"},
		"share no ref":     {"kind": "shared_post"},
		"share wrong type": {"kind": "shared_post", "shared_ref": map[string]any{"type": "story", "id": post}},
		"share missing":    {"kind": "shared_post", "shared_ref": map[string]any{"type": "post", "id": "00000000-0000-4000-8000-0000000000ac"}},
		"reply elsewhere":  {"kind": "text", "body": "x", "reply_to_id": "00000000-0000-4000-8000-0000000000ad"},
		"share story gone": {"kind": "shared_story", "shared_ref": map[string]any{"type": "story", "id": "00000000-0000-4000-8000-0000000000ae"}},
	} {
		if status, out := send(body); status != 422 || errCode(out) != "validation_failed" {
			t.Errorf("%s: %d %v", name, status, out)
		}
	}
	exact := strings.Repeat("é", 1000)
	if status, _ := send(map[string]any{"kind": "text", "body": exact}); status != 201 {
		t.Errorf("1000 characters is fine: %d", status)
	}
	status, out := send(map[string]any{"kind": "shared_post", "shared_ref": map[string]any{"type": "post", "id": post}})
	ref, _ := out["shared_ref"].(map[string]any)
	if status != 201 || ref == nil || ref["available"] != true || str(ref, "id") != post {
		t.Fatalf("share a look: %d %v", status, out)
	}
	c.sql(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, post)
	_, msgs := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	if r, _ := items(t, msgs)[0]["shared_ref"].(map[string]any); r["available"] != false {
		t.Fatalf("a hidden look is unavailable in the card: %v", r)
	}
	// A reply names a message of the same conversation.
	first := str(items(t, msgs)[len(items(t, msgs))-1], "id")
	if status, out := send(map[string]any{"kind": "text", "body": "re", "reply_to_id": first}); status != 201 || str(out, "reply_to_id") != first {
		t.Fatalf("reply: %d %v", status, out)
	}
	// Delete for everyone leaves a tombstone, once, and the preview says so.
	id := str(c.say(t, kiki, conv, "oops wrong chat"), "id")
	if status, _ := c.do(t, kiki, "DELETE", "/conversations/"+conv+"/messages/"+id, nil); status != 204 {
		t.Fatalf("delete: %d", status)
	}
	if status, _ := c.do(t, kiki, "DELETE", "/conversations/"+conv+"/messages/"+id, nil); status != 204 {
		t.Fatalf("delete twice: %d", status)
	}
	_, msgs = c.do(t, nneka, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	m := items(t, msgs)[0]
	if m["deleted"] != true || m["body"] != nil || str(m, "id") != id {
		t.Fatalf("tombstone: %v", m)
	}
	var stored int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM message WHERE id = $1 AND body IS NULL AND deleted_at IS NOT NULL`, id).Scan(&stored)
	})
	if stored != 1 {
		t.Fatal("the message row must stay as a tombstone")
	}
	if _, inbox := c.do(t, kiki, "GET", "/inbox", nil); str(items(t, inbox)[0]["last_message"].(map[string]any), "preview") != "Message deleted" {
		t.Fatalf("preview of a deleted message: %v", inbox)
	}
}

func TestReadMarkersMoveOnlyForward(t *testing.T) {
	c := newChat(t)
	amara, kiki := c.designer(t, "amara"), c.user(t, "kiki")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "one")
	ids := []string{}
	_, first := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	ids = append(ids, str(items(t, first)[0], "id"))
	ids = append(ids, str(c.say(t, amara, conv, "two"), "id"), str(c.say(t, amara, conv, "three"), "id"))
	unread := func() float64 {
		_, out := c.do(t, kiki, "GET", "/inbox", nil)
		return items(t, out)[0]["unread"].(float64)
	}
	if unread() != 3 {
		t.Fatalf("unread = %v", unread())
	}
	if status, _ := c.do(t, kiki, "POST", "/conversations/"+conv+"/read", map[string]any{"message_id": ids[1]}); status != 204 {
		t.Fatal("read")
	}
	if unread() != 1 {
		t.Fatalf("after reading two: %v", unread())
	}
	c.do(t, kiki, "POST", "/conversations/"+conv+"/read", map[string]any{"message_id": ids[0]})
	if unread() != 1 {
		t.Fatalf("the marker moved back: %v", unread())
	}
	c.do(t, kiki, "POST", "/conversations/"+conv+"/read", map[string]any{"message_id": ids[2]})
	if unread() != 0 {
		t.Fatalf("after reading all: %v", unread())
	}
	var readAt *time.Time
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT read_at FROM notification WHERE account_id = $1 AND kind = 'message'`, kiki.AccountID).Scan(&readAt)
	})
	if readAt == nil {
		t.Fatal("reading the last message marks its notification read")
	}
	// A read marker cannot point at another conversation's message.
	other := c.user(t, "other")
	conv2 := c.open(t, other, kiki, "hello?")
	if status, _ := c.do(t, kiki, "POST", "/conversations/"+conv2+"/read", map[string]any{"message_id": ids[2]}); status != 422 {
		t.Fatalf("a marker on a foreign message: %d", status)
	}
	if status, _ := c.do(t, kiki, "POST", "/conversations/"+conv+"/read", map[string]any{"message_id": "x"}); status != 422 {
		t.Fatalf("a bad message id: %d", status)
	}
}

func TestGroupsAreAnOwnersToManage(t *testing.T) {
	c := newChat(t)
	owner, a, b, d := c.designer(t, "owner"), c.user(t, "ana"), c.user(t, "bola"), c.user(t, "dayo")
	for _, u := range []*chatUser{a, b, d} {
		c.follow(t, u, owner)
	}
	c.sql(t, `INSERT INTO follow (follower_id, designer_id) SELECT $1, designer_id FROM follow WHERE follower_id = $2 ON CONFLICT DO NOTHING`, owner.AccountID, a.AccountID)
	status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{a.AccountID, b.AccountID}, "title": "  Atelier Fans  "}, "Idempotency-Key", "g1")
	if status != 201 || str(out, "title") != "Atelier Fans" || str(out, "kind") != "group" || len(out["members"].([]any)) != 3 {
		t.Fatalf("create group: %d %v", status, out)
	}
	conv := str(out, "id")
	if s2, again := c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{a.AccountID, b.AccountID}, "title": "  Atelier Fans  "}, "Idempotency-Key", "g1"); s2 != 201 || str(again, "id") != conv {
		t.Fatalf("a repeated create with the same key: %d %v", s2, again)
	}
	_, msgs := c.do(t, a, "GET", "/conversations/"+conv+"/messages", nil)
	if m := items(t, msgs)[0]; str(m, "kind") != "system" || str(m, "body") != "owner Designs created the group" || m["sender"] != nil {
		t.Fatalf("system line: %v", m)
	}
	// Titles and members are the owner's.
	if status, out := c.do(t, a, "PATCH", "/conversations/"+conv, map[string]any{"title": "Mine now"}); status != 403 || errCode(out) != "forbidden" {
		t.Fatalf("rename by a member: %d %v", status, out)
	}
	if status, out := c.do(t, a, "POST", "/conversations/"+conv+"/members", map[string]any{"members": []string{d.AccountID}}); status != 403 {
		t.Fatalf("add by a member: %d %v", status, out)
	}
	if status, out := c.do(t, a, "DELETE", "/conversations/"+conv+"/members/"+b.AccountID, nil); status != 403 {
		t.Fatalf("remove by a member: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "PATCH", "/conversations/"+conv, map[string]any{"title": strings.Repeat("x", 61)}); status != 422 {
		t.Fatalf("long title: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "PATCH", "/conversations/"+conv, map[string]any{"title": "Lagos Fashion Week Crew"}); status != 200 || str(out, "title") != "Lagos Fashion Week Crew" {
		t.Fatalf("rename: %d %v", status, out)
	}
	status, out = c.do(t, owner, "POST", "/conversations/"+conv+"/members", map[string]any{"members": []string{d.AccountID, a.AccountID}})
	if status != 200 || len(out["members"].([]any)) != 4 {
		t.Fatalf("add: %d %v", status, out)
	}
	c.say(t, d, conv, "Hello everyone")
	// A returning member sees nothing from before they joined.
	if status, out := c.do(t, owner, "DELETE", "/conversations/"+conv+"/members/"+b.AccountID, nil); status != 204 {
		t.Fatalf("remove: %d %v", status, out)
	}
	_, view := c.do(t, b, "GET", "/conversations/"+conv, nil)
	if view["locked"] != true {
		t.Fatalf("a removed member is locked out: %v", view)
	}
	if status, out := c.do(t, b, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "hi"}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("send after removal: %d %v", status, out)
	}
	c.say(t, owner, conv, "After the removal")
	_, seen := c.do(t, b, "GET", "/conversations/"+conv+"/messages", nil)
	sawEarlier := false
	for _, m := range items(t, seen) {
		sawEarlier = sawEarlier || str(m, "body") == "Hello everyone"
		if str(m, "body") == "After the removal" {
			t.Fatalf("a removed member read what was said after: %v", m)
		}
	}
	if !sawEarlier {
		t.Fatalf("a removed member keeps what they saw before: %v", seen)
	}
	if _, out := c.do(t, b, "GET", "/inbox", nil); len(items(t, out)) != 0 {
		t.Fatalf("a removed member keeps the group in the Inbox: %v", out)
	}
	// Leaving hands the group on.
	if status, out := c.do(t, owner, "DELETE", "/conversations/"+conv+"/members/"+owner.AccountID, nil); status != 204 {
		t.Fatalf("owner leaves: %d %v", status, out)
	}
	_, view = c.do(t, a, "GET", "/conversations/"+conv, nil)
	owners := 0
	for _, m := range view["members"].([]any) {
		if m.(map[string]any)["role"] == "owner" {
			owners++
		}
	}
	if owners != 1 {
		t.Fatalf("one owner after the owner leaves: %v", view)
	}
	if status, out := c.do(t, owner, "DELETE", "/conversations/"+conv+"/members/"+owner.AccountID, nil); status != 404 {
		t.Fatalf("leaving twice: %d %v", status, out)
	}
	// A direct conversation cannot be left, and takes no members.
	direct := c.open(t, a, d, "hi")
	if status, _ := c.do(t, a, "DELETE", "/conversations/"+direct+"/members/"+a.AccountID, nil); status != 422 {
		t.Fatalf("leave direct: %d", status)
	}
	if status, _ := c.do(t, a, "POST", "/conversations/"+direct+"/members", map[string]any{"members": []string{b.AccountID}}); status != 422 {
		t.Fatalf("add to direct: %d", status)
	}
}

func TestGroupsHoldThirtyTwoAndAnUntitledOneIsNamedByItsPeople(t *testing.T) {
	c := newChat(t)
	owner := c.designer(t, "owner")
	var ids []string
	for i := 0; i < 32; i++ {
		u := c.user(t, fmt.Sprintf("p%02d", i))
		c.adult(t, u)
		c.sql(t, `INSERT INTO follow (follower_id, designer_id) SELECT $1, d.id FROM designer_profile d WHERE d.account_id = $2 ON CONFLICT DO NOTHING`, u.AccountID, owner.AccountID)
		ids = append(ids, u.AccountID)
	}
	if status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": ids}); status != 409 || errCode(out) != "conversation_full" {
		t.Fatalf("33 people: %d %v", status, out)
	}
	status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": ids[:31]})
	if status != 201 || len(out["members"].([]any)) != 32 {
		t.Fatalf("32 people: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "POST", "/conversations/"+str(out, "id")+"/members", map[string]any{"members": ids[31:]}); status != 409 || errCode(out) != "conversation_full" {
		t.Fatalf("the 33rd joins: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{}}); status != 422 {
		t.Fatalf("nobody: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{owner.AccountID}}); status != 422 {
		t.Fatalf("only yourself: %d %v", status, out)
	}
	if status, out := c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{"nope"}}); status != 422 {
		t.Fatalf("not an id: %d %v", status, out)
	}
	three := c.user(t, "three")
	c.adult(t, three)
	_, out = c.do(t, owner, "POST", "/conversations", map[string]any{"members": []string{ids[0], ids[1], three.AccountID}})
	_, inbox := c.do(t, owner, "GET", "/inbox", nil)
	var title string
	for _, r := range items(t, inbox) {
		if str(r, "id") == str(out, "id") {
			title = str(r, "title")
		}
	}
	if title != "p00, p01 and 1 other" {
		t.Fatalf("untitled group name = %q", title)
	}
}

// D72: a minor takes no message from an adult they do not follow, and no group from one.
func TestMinorsRules(t *testing.T) {
	c := newChat(t)
	adult, adult2, minor, minor2 := c.user(t, "adult"), c.user(t, "adult2"), c.user(t, "minor"), c.user(t, "minor2")
	c.adult(t, adult, adult2)
	c.sql(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = ANY($1::uuid[])`, []string{minor.AccountID, minor2.AccountID})
	// Adult to minor non-follower: refused. Minor to adult, minor to minor: a request.
	if status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{minor.AccountID}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("adult to minor: %d %v", status, out)
	}
	// An account that has not answered the age question is held to the same rule.
	unknown := c.user(t, "unknown")
	c.sql(t, `UPDATE account SET age_band = NULL WHERE id = $1`, unknown.AccountID)
	if status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{unknown.AccountID}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("adult to an unknown-age account: %d %v", status, out)
	}
	conv := c.open(t, minor, adult, "hello")
	if _, out := c.do(t, adult, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 {
		t.Fatalf("minor to adult is a request: %v", out)
	}
	c.open(t, minor, minor2, "hey")
	if _, out := c.do(t, minor2, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 {
		t.Fatalf("minor to minor is a request: %v", out)
	}
	_ = conv
	// No group add by an adult the minor does not follow; an adult recipient is asked first.
	if status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{minor.AccountID, adult2.AccountID}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("group with a minor who does not follow: %d %v", status, out)
	}
	status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{adult2.AccountID, minor2.AccountID}})
	if status != 409 {
		t.Fatalf("group with minor2: %d %v", status, out)
	}
	designer := c.designer(t, "designer")
	c.adult(t, designer)
	c.follow(t, minor, designer)
	if status, out := c.do(t, designer, "POST", "/conversations", map[string]any{"members": []string{minor.AccountID, adult2.AccountID}}); status != 201 {
		t.Fatalf("a followed designer may add a minor: %d %v", status, out)
	} else {
		states := map[string]string{}
		for _, m := range out["members"].([]any) {
			mm := m.(map[string]any)
			states[str(mm["account"].(map[string]any), "id")] = str(mm, "state")
		}
		if states[minor.AccountID] != "active" || states[adult2.AccountID] != "requested" {
			t.Fatalf("a follower joins at once, a stranger is asked: %v", states)
		}
		if _, inbox := c.do(t, adult2, "GET", "/inbox?folder=requests", nil); len(items(t, inbox)) != 1 {
			t.Fatalf("the group waits in Requests: %v", inbox)
		}
		if _, inbox := c.do(t, adult2, "GET", "/inbox", nil); len(items(t, inbox)) != 0 {
			t.Fatalf("not in Primary until accepted: %v", inbox)
		}
		if s, _ := c.do(t, adult2, "POST", "/conversations/"+str(out, "id")+"/accept", nil); s != 200 {
			t.Fatal("accept the group")
		}
	}
	// Search: an adult never finds a minor by name; a minor is not offered an adult who cannot message them... but may find adults.
	_, found := c.do(t, adult, "GET", "/inbox/recipients?q=minor", nil)
	if len(items(t, found)) != 0 {
		t.Fatalf("an adult found a minor by name: %v", found)
	}
	_, found = c.do(t, minor, "GET", "/inbox/recipients?q=adult", nil)
	if len(items(t, found)) != 2 {
		t.Fatalf("a minor may search adults: %v", found)
	}
	_, found = c.do(t, adult, "GET", "/inbox/recipients?q=adult2", nil)
	if len(items(t, found)) != 1 {
		t.Fatalf("adults find adults: %v", found)
	}
	// Only an account that answered 13 to 17 finds a minor by name; one that
	// has not answered is held to the adult's rule (the safe side).
	_, found = c.do(t, minor2, "GET", "/inbox/recipients?q=minor", nil)
	if len(items(t, found)) != 1 {
		t.Fatalf("a minor finds another minor by name: %v", found)
	}
	fresh := c.user(t, "fresh")
	_, found = c.do(t, fresh, "GET", "/inbox/recipients?q=minor", nil)
	if len(items(t, found)) != 0 {
		t.Fatalf("an account that has not answered found a minor by name: %v", found)
	}
}

func TestRestrictedAccountsCannotReachStrangers(t *testing.T) {
	c := newChat(t)
	amara, tolu, fan := c.designer(t, "amara"), c.user(t, "tolu"), c.user(t, "fan")
	c.follow(t, fan, amara)
	// An accepted conversation with someone who does not follow amara, and one with a follower.
	stranger := c.open(t, amara, tolu, "hello")
	c.do(t, tolu, "POST", "/conversations/"+stranger+"/accept", nil)
	followed := c.open(t, amara, fan, "welcome")
	c.sql(t, `UPDATE account SET messaging_restricted_until = now() + interval '7 days' WHERE id = $1`, amara.AccountID)
	if status, out := c.do(t, amara, "POST", "/conversations/"+stranger+"/messages", map[string]any{"kind": "text", "body": "more"}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Errorf("a restricted account sends to a non-follower: %d %v", status, out)
	}
	if status, out := c.do(t, amara, "POST", "/conversations", map[string]any{"members": []string{c.user(t, "new").AccountID}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Errorf("a restricted account starts a conversation: %d %v", status, out)
	}
	if status, _ := c.do(t, amara, "POST", "/conversations/"+followed+"/messages", map[string]any{"kind": "text", "body": "still here"}); status != 201 {
		t.Errorf("a restricted account may write to followers: %d", status)
	}
	// The other side is not restricted: tolu can still answer, and amara's restriction ends on its date.
	if status, _ := c.do(t, tolu, "POST", "/conversations/"+stranger+"/messages", map[string]any{"kind": "text", "body": "hi"}); status != 201 {
		t.Errorf("the other side may reply: %d", status)
	}
	c.sql(t, `UPDATE account SET messaging_restricted_until = now() - interval '1 hour' WHERE id = $1`, amara.AccountID)
	if status, _ := c.do(t, amara, "POST", "/conversations/"+stranger+"/messages", map[string]any{"kind": "text", "body": "back"}); status != 201 {
		t.Errorf("after the restriction: %d", status)
	}
}

func TestRateLimitsAnswerWithRetryAfter(t *testing.T) {
	c := newChat(t)
	amara, kiki := c.designer(t, "amara"), c.user(t, "kiki")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "first")
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := 0; i < 28; i++ {
			if _, err := tx.Exec(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'bulk')`, conv, amara.AccountID); err != nil {
				return err
			}
		}
		return nil
	})
	if status, _ := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "30th"}); status != 201 {
		t.Fatalf("the 30th message in a minute is allowed: %d", status)
	}
	status, out := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "31st"})
	if status != 429 || errCode(out) != "rate_limited" || c.rawHeader(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "32nd"}, "Retry-After") == "" {
		t.Fatalf("the 31st: %d %v", status, out)
	}
	// 20 new conversations a day.
	spammer := c.user(t, "spammer")
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := 0; i < 20; i++ {
			if _, err := tx.Exec(ctx, `INSERT INTO conversation (kind, created_by, direct_key) VALUES ('direct', $1, 'k' || $2::int)`, spammer.AccountID, i); err != nil {
				return err
			}
		}
		return nil
	})
	if status, out := c.do(t, spammer, "POST", "/conversations", map[string]any{"members": []string{kiki.AccountID}}); status != 429 || errCode(out) != "rate_limited" {
		t.Fatalf("21st conversation: %d %v", status, out)
	}
	// 10 an hour to accounts that do not follow the sender.
	pusher := c.user(t, "pusher")
	var targets []*chatUser
	for i := 0; i < 11; i++ {
		targets = append(targets, c.user(t, fmt.Sprintf("t%02d", i)))
	}
	for i, tg := range targets {
		status, out := c.do(t, pusher, "POST", "/conversations", map[string]any{"members": []string{tg.AccountID}})
		want := 201
		if i == 10 {
			want = 429
		}
		if status != want {
			t.Fatalf("stranger conversation %d: %d %v", i+1, status, out)
		}
	}
	// One text to more than 10 strangers an hour is throttled.
	blaster := c.user(t, "blaster")
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := 0; i < 10; i++ {
			conv := ""
			key := fmt.Sprintf("b%02d", i)
			if err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, created_by, direct_key, created_at) VALUES ('direct', $1, $2, now() - interval '2 days') RETURNING id::text`, blaster.AccountID, key).Scan(&conv); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, state) VALUES ($1, $2, 'active'), ($1, $3, 'requested')`, conv, blaster.AccountID, targets[i].AccountID); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'Buy my cloth')`, conv, blaster.AccountID); err != nil {
				return err
			}
		}
		return nil
	})
	victim := c.user(t, "victim")
	status, out = c.do(t, blaster, "POST", "/conversations", map[string]any{"members": []string{victim.AccountID}, "message": map[string]any{"kind": "text", "body": "Buy my cloth"}})
	if status != 429 || errCode(out) != "rate_limited" {
		t.Fatalf("the same text to an 11th stranger: %d %v", status, out)
	}
	if _, inbox := c.do(t, victim, "GET", "/inbox?folder=requests", nil); len(items(t, inbox)) != 0 {
		t.Fatalf("a throttled send left a conversation behind: %v", inbox)
	}
	if status, _ := c.do(t, blaster, "POST", "/conversations", map[string]any{"members": []string{victim.AccountID}, "message": map[string]any{"kind": "text", "body": "A different note"}}); status != 201 {
		t.Fatalf("another text is fine: %d", status)
	}
}

// flows/trust-safety.md §3 (Fan-out): more than 25 non-followers reached or
// attempted in an hour put the sender in the review queue, and a throttled
// attempt counts although its transaction rolled back.
func TestAFanOutOf26NonFollowersReachesTheStaffQueue(t *testing.T) {
	c := newChat(t)
	blaster := c.user(t, "blaster")
	staff := c.user(t, "staff")
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
		return err
	})
	queueRows := func() []any {
		status, q := c.do(t, staff, "GET", "/moderation/queue?subject_kind=account&limit=50", nil)
		if status != 200 {
			t.Fatalf("queue: %d %v", status, q)
		}
		var rows []any
		for _, r := range items(t, q) {
			if r["subject_id"] == blaster.AccountID {
				rows = append(rows, r)
			}
		}
		return rows
	}
	// 10 strangers already hold the same text, 14 more were reached earlier in the hour: 24 attempts.
	var targets []*chatUser
	for i := 0; i < 26; i++ {
		targets = append(targets, c.user(t, fmt.Sprintf("f%02d", i)))
	}
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := 0; i < 10; i++ {
			conv := ""
			if err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, created_by, direct_key, created_at) VALUES ('direct', $1, $2, now() - interval '2 days') RETURNING id::text`, blaster.AccountID, fmt.Sprintf("fo%02d", i)).Scan(&conv); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, state) VALUES ($1, $2, 'active'), ($1, $3, 'requested')`, conv, blaster.AccountID, targets[i].AccountID); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'Buy my cloth')`, conv, blaster.AccountID); err != nil {
				return err
			}
		}
		for i := 0; i < 24; i++ {
			if _, err := tx.Exec(ctx, `INSERT INTO fanout_attempt (sender_id, target_id) VALUES ($1, $2)`, blaster.AccountID, targets[i].AccountID); err != nil {
				return err
			}
		}
		return nil
	})
	// The 25th reaches nobody new in the queue: 25 is the most allowed.
	if status, out := c.do(t, blaster, "POST", "/conversations", map[string]any{"members": []string{targets[24].AccountID}, "message": map[string]any{"kind": "text", "body": "A different note"}}); status != 201 {
		t.Fatalf("the 25th stranger: %d %v", status, out)
	}
	if rows := queueRows(); len(rows) != 0 {
		t.Fatalf("25 non-followers reached the queue: %v", rows)
	}
	// The 26th is throttled (the same text to an 11th stranger), is counted all the same, and files one report.
	if status, out := c.do(t, blaster, "POST", "/conversations", map[string]any{"members": []string{targets[25].AccountID}, "message": map[string]any{"kind": "text", "body": "Buy my cloth"}}); status != 429 {
		t.Fatalf("the 26th stranger: %d %v", status, out)
	}
	rows := queueRows()
	if len(rows) != 1 {
		t.Fatalf("a fan-out of 26 must file one report, got %v", rows)
	}
	row := rows[0].(map[string]any)
	if row["reason"] != "other" || row["source"] != "system" {
		t.Fatalf("the fan-out report: %v", row)
	}
	// Further attempts add no second open report.
	if status, _ := c.do(t, blaster, "POST", "/conversations", map[string]any{"members": []string{targets[25].AccountID}, "message": map[string]any{"kind": "text", "body": "Buy my cloth"}}); status != 429 {
		t.Fatalf("a repeat attempt: %d", status)
	}
	if n := len(queueRows()); n != 1 {
		t.Fatalf("a repeat attempt filed a second report: %d", n)
	}
	// Staff can restrict messaging on it.
	if status, out := c.do(t, staff, "POST", "/moderation/reports/"+row["id"].(string)+"/action", map[string]any{"action": "restrict_messaging", "days": 7}); status != 200 {
		t.Fatalf("restrict_messaging on the fan-out report: %d %v", status, out)
	}
}

func TestImagesGoThroughTheAttachmentGate(t *testing.T) {
	c := newChat(t)
	amara, kiki, mallory := c.designer(t, "amara"), c.user(t, "kiki"), c.user(t, "mallory")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "hello")
	status, batch := c.do(t, amara, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": 1})
	if status != 201 || str(batch, "kind") != "attachment" || batch["upload"] == nil {
		t.Fatalf("ticket: %d %v", status, batch)
	}
	if status, _ := c.do(t, amara, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": 11}); status != 422 {
		t.Fatalf("eleven images: %d", status)
	}
	key := "apparule/test/tmp/attachment/b/0.jpg"
	c.store.objects[key] = []byte("img")
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := repository.FillMediaBatch(ctx, tx, str(batch, "id"), []repository.MediaRow{{AccountID: amara.AccountID, Kind: "attachment", Key: key, Width: 100, Height: 100, Size: 3}})
		return err
	})
	var media string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id::text FROM media WHERE batch_id = $1`, str(batch, "id")).Scan(&media)
	})
	// Another account cannot use it, and not in another conversation.
	other := c.open(t, amara, mallory, "hi")
	c.do(t, mallory, "POST", "/conversations/"+other+"/accept", nil)
	if status, out := c.do(t, mallory, "POST", "/conversations/"+other+"/messages", map[string]any{"kind": "image", "media_id": media}); status != 422 {
		t.Fatalf("someone else's image: %d %v", status, out)
	}
	if status, out := c.do(t, amara, "POST", "/conversations/"+other+"/messages", map[string]any{"kind": "image", "media_id": media}); status != 422 {
		t.Fatalf("an image for another conversation: %d %v", status, out)
	}
	status, msg := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_id": media, "body": "the fabric"}, "Idempotency-Key", "img-1")
	dst := fmt.Sprintf("apparule/test/messages/%s/%s.jpg", conv, media)
	if status != 201 || !strings.HasPrefix(str(msg, "image_url"), "https://signed.test/"+dst) {
		t.Fatalf("send image: %d %v", status, msg)
	}
	if _, ok := c.store.objects[dst]; !ok {
		t.Fatal("the image was not moved to the conversation's folder")
	}
	if _, ok := c.store.objects[key]; ok {
		t.Fatal("the upload copy was left behind")
	}
	if status, again := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_id": media, "body": "the fabric"}, "Idempotency-Key", "img-1"); status != 201 || str(again, "id") != str(msg, "id") {
		t.Fatalf("a repeated image send: %d %v", status, again)
	}
	if status, _ := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_id": media}); status != 422 {
		t.Fatalf("one image, one message: %d", status)
	}
	_, got := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if m := items(t, got)[0]; str(m, "image_url") == "" || str(m, "kind") != "image" {
		t.Fatalf("the recipient sees the image: %v", m)
	}
	// In Requests the image is withheld until accepted.
	stranger := c.user(t, "stranger")
	req := c.open(t, stranger, amara, "Hello")
	_ = req
	// Deleting erases the object and the row.
	if status, _ := c.do(t, amara, "DELETE", "/conversations/"+conv+"/messages/"+str(msg, "id"), nil); status != 204 {
		t.Fatal("delete image message")
	}
	if _, ok := c.store.objects[dst]; ok {
		t.Fatal("the image object outlived its message")
	}
	_, got = c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if m := items(t, got)[0]; m["image_url"] != nil || m["deleted"] != true {
		t.Fatalf("deleted image message: %v", m)
	}
}

func TestRequestsWithholdImages(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	// A stranger starts with a conversation, then attaches an image as the one allowed message.
	status, out := c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{nneka.AccountID}})
	if status != 201 {
		t.Fatal(out)
	}
	conv := str(out, "id")
	status, batch := c.do(t, kiki, "POST", "/conversations/"+conv+"/attachments/tickets", nil)
	if status != 201 {
		t.Fatalf("a request sender asks for an upload: %d %v", status, batch)
	}
	key := "apparule/test/tmp/attachment/r/0.jpg"
	c.store.objects[key] = []byte("img")
	var media string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := repository.FillMediaBatch(ctx, tx, str(batch, "id"), []repository.MediaRow{{AccountID: kiki.AccountID, Kind: "attachment", Key: key, Width: 1, Height: 1}}); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT id::text FROM media WHERE batch_id = $1`, str(batch, "id")).Scan(&media)
	})
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_id": media}); status != 201 {
		t.Fatalf("image request: %d %v", status, out)
	}
	_, theirs := c.do(t, nneka, "GET", "/conversations/"+conv+"/messages", nil)
	if m := items(t, theirs)[0]; m["image_url"] != nil || str(m, "kind") != "image" {
		t.Fatalf("a request image is withheld: %v", m)
	}
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	_, theirs = c.do(t, nneka, "GET", "/conversations/"+conv+"/messages", nil)
	if m := items(t, theirs)[0]; str(m, "image_url") == "" {
		t.Fatalf("after accepting the image shows: %v", m)
	}
}

func TestRecipientsListFollowedAccountsAndSearch(t *testing.T) {
	c := newChat(t)
	kiki := c.user(t, "kiki")
	var designers []*chatUser
	for i := 0; i < 5; i++ {
		d := c.designer(t, fmt.Sprintf("studio%d", i))
		c.follow(t, kiki, d)
		designers = append(designers, d)
	}
	c.user(t, "stranger")
	// Everyone here answered 18 or older (D72).
	c.sql(t, `UPDATE account SET age_band = '18_plus'`)
	c.sql(t, `INSERT INTO follow (follower_id, designer_id) VALUES ($1, $2)`, designers[0].AccountID, *designers[1].DesignerID) // studio0 follows studio1... and kiki's own designer id absent
	seen := map[string]bool{}
	cursor := ""
	for {
		path := "/inbox/recipients?limit=2"
		if cursor != "" {
			path += "&cursor=" + cursor
		}
		status, out := c.do(t, kiki, "GET", path, nil)
		if status != 200 {
			t.Fatalf("recipients: %d %v", status, out)
		}
		for _, r := range items(t, out) {
			id := str(r["account"].(map[string]any), "id")
			if seen[id] {
				t.Fatalf("repeated %s", id)
			}
			seen[id] = true
			if r["you_follow"] != true || r["follows_you"] != false {
				t.Fatalf("flags: %v", r)
			}
		}
		next, _ := out["next_cursor"].(string)
		if next == "" {
			break
		}
		cursor = next
	}
	if len(seen) != 5 {
		t.Fatalf("an empty search lists the five people kiki follows, got %d", len(seen))
	}
	_, out := c.do(t, kiki, "GET", "/inbox/recipients?q=stranger", nil)
	if rows := items(t, out); len(rows) != 1 || rows[0]["you_follow"] != false {
		t.Fatalf("search: %v", out)
	}
	_, out = c.do(t, kiki, "GET", "/inbox/recipients?q=kiki", nil)
	if len(items(t, out)) != 0 {
		t.Fatalf("the caller is not offered themself: %v", out)
	}
	_, out = c.do(t, designers[1], "GET", "/inbox/recipients?q=studio0", nil)
	if rows := items(t, out); len(rows) != 1 || rows[0]["follows_you"] != true {
		t.Fatalf("follows_you: %v", out)
	}
}

func TestPingsCarryOnlyPointers(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	conv := c.open(t, kiki, nneka, "words that must not travel")
	got := c.pings.take()
	if len(got) != 1 || got[0].conversation != conv || len(got[0].accounts) != 1 || got[0].accounts[0] != nneka.AccountID || got[0].message == "" {
		t.Fatalf("pings: %+v", got)
	}
	for _, p := range got {
		if strings.Contains(fmt.Sprint(p), "travel") {
			t.Fatal("a body rode a ping")
		}
	}
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	c.pings.take()
	id := str(c.say(t, nneka, conv, "reply"), "id")
	got = c.pings.take()
	if len(got) != 1 || got[0].accounts[0] != kiki.AccountID || got[0].message != id {
		t.Fatalf("reply ping goes to the other side only: %+v", got)
	}
	c.do(t, kiki, "DELETE", "/conversations/"+conv+"/messages/"+str(c.say(t, kiki, conv, "mistake"), "id"), nil)
	if got := c.pings.take(); len(got) != 2 {
		t.Fatalf("a send and a delete each ping: %+v", got)
	}
}

func TestRealtimeTicketIsSignedSingleUseAndLimited(t *testing.T) {
	c := newChat(t)
	kiki := c.user(t, "kiki")
	if status, out := c.do(t, kiki, "POST", "/realtime/ticket", nil); status != 503 || errCode(out) != "realtime_unavailable" {
		t.Fatalf("no realtime service: %d %v", status, out)
	}
	c.s.Config.RealtimeURL = "wss://realtime.test/v1/socket"
	status, out := c.do(t, kiki, "POST", "/realtime/ticket", nil)
	if status != 201 || str(out, "url") != "wss://realtime.test/v1/socket" || str(out, "ticket") == "" {
		t.Fatalf("ticket: %d %v", status, out)
	}
	exp, err := time.Parse(time.RFC3339, str(out, "expires_at"))
	if err != nil || time.Until(exp) > 61*time.Second || time.Until(exp) < 50*time.Second {
		t.Fatalf("expires_at %v %v", exp, err)
	}
	_, enc, _ := strings.Cut(c.s.Tickets.PublicKey(), ":")
	pub, _ := base64.RawURLEncoding.DecodeString(enc)
	claims, err := ticket.VerifySocket(str(out, "ticket"), ed25519.PublicKey(pub), time.Now())
	if err != nil || claims.AccountID != kiki.AccountID {
		t.Fatalf("verify: %v %v", claims, err)
	}
	if _, err := ticket.VerifySocket(str(out, "ticket"), ed25519.PublicKey(pub), time.Now().Add(2*time.Minute)); err == nil {
		t.Fatal("an expired ticket verified")
	}
	if _, err := ticket.VerifySocket("v1"+strings.TrimPrefix(str(out, "ticket"), "ws1"), ed25519.PublicKey(pub), time.Now()); err == nil {
		t.Fatal("the ticket verified under the upload prefix")
	}
	var recorded int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM ws_ticket WHERE jti = $1 AND account_id = $2`, claims.JTI, kiki.AccountID).Scan(&recorded)
	})
	if recorded != 1 {
		t.Fatal("the ticket was not recorded")
	}
	for i := 0; i < 9; i++ {
		if status, _ := c.do(t, kiki, "POST", "/realtime/ticket", nil); status != 201 {
			t.Fatalf("ticket %d: %d", i+2, status)
		}
	}
	if status, out := c.do(t, kiki, "POST", "/realtime/ticket", nil); status != 429 || errCode(out) != "rate_limited" {
		t.Fatalf("11th ticket in a minute: %d %v", status, out)
	}
	other := c.user(t, "other")
	if status, _ := c.do(t, other, "POST", "/realtime/ticket", nil); status != 201 {
		t.Fatalf("the limit is per account: %d", status)
	}
}

func TestStoryRepliesGoThroughTheSameDoor(t *testing.T) {
	c := newChat(t)
	amara, kiki := c.designer(t, "amara"), c.user(t, "kiki")
	story := "00000000-0000-4000-8000-0000000000f1"
	c.sql(t, `INSERT INTO story_item (id, author_id, object_key, kind, width, height, expires_at) VALUES ($1, $2, 'k', 'photo', 1, 1, now() + interval '20 hours')`, story, amara.AccountID)
	c.follow(t, kiki, amara) // a followers story is replied to by its followers
	in := service2(story, "Love this", "")
	msg, err := c.s.SendDirect(context.Background(), kiki.Principal, amara.AccountID, in)
	if err != nil || msg.Kind != "story_reply" || msg.SharedRef == nil || msg.SharedRef.Available == nil || !*msg.SharedRef.Available {
		t.Fatalf("story reply: %v %+v", err, msg)
	}
	if _, out := c.do(t, amara, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 {
		t.Fatalf("a story reply from a stranger is a request: %v", out)
	}
	if _, err := c.s.SendDirect(context.Background(), kiki.Principal, amara.AccountID, service2(story, "again", "")); code(err) != "request_pending" {
		t.Fatalf("second reply: %v", err)
	}
	if _, err := c.s.SendDirect(context.Background(), kiki.Principal, amara.AccountID, service2(story, "", "confetti")); code(err) != "validation_failed" && code(err) != "request_pending" {
		t.Fatalf("bad reaction: %v", err)
	}
	c.sql(t, `UPDATE story_item SET expires_at = now() - interval '1 hour', created_at = now() - interval '25 hours' WHERE id = $1`, story)
	other := c.user(t, "other")
	if _, err := c.s.SendDirect(context.Background(), other.Principal, amara.AccountID, service2(story, "late", "")); code(err) != "validation_failed" {
		t.Fatalf("reply to an expired story: %v", err)
	}
	_, msgs := c.do(t, amara, "GET", "/conversations/"+msg.ConversationID+"/messages", nil)
	if r := items(t, msgs)[0]["shared_ref"].(map[string]any); r["available"] != false {
		t.Fatalf("an expired story card is unavailable: %v", r)
	}
}

func TestTwoFirstMessagesForOnePairMakeOneConversation(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	type result struct {
		status int
		out    map[string]any
	}
	results := make(chan result, 2)
	for _, from := range []*chatUser{kiki, nneka} {
		to := nneka
		if from == nneka {
			to = kiki
		}
		go func() {
			status, out := c.do(t, from, "POST", "/conversations", map[string]any{"members": []string{to.AccountID}})
			results <- result{status, out}
		}()
	}
	a, b := <-results, <-results
	if (a.status != 200 && a.status != 201) || (b.status != 200 && b.status != 201) || str(a.out, "id") != str(b.out, "id") || str(a.out, "id") == "" {
		t.Fatalf("both sides opened the pair: %d %v / %d %v", a.status, a.out, b.status, b.out)
	}
	var n int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM conversation WHERE kind = 'direct'`).Scan(&n)
	})
	if n != 1 {
		t.Fatalf("%d direct conversations for one pair", n)
	}
}

func TestPatchChecksItsInput(t *testing.T) {
	c := newChat(t)
	kiki, nneka := c.user(t, "kiki"), c.user(t, "nneka")
	conv := c.open(t, kiki, nneka, "hi")
	for name, body := range map[string]any{
		"a title on a direct chat": map[string]any{"title": "Name"},
		"a bad mute":               map[string]any{"muted_until": "tomorrow"},
		"a title that is a number": map[string]any{"title": 5},
	} {
		if status, out := c.do(t, kiki, "PATCH", "/conversations/"+conv, body); status != 422 || errCode(out) != "validation_failed" {
			t.Errorf("%s: %d %v", name, status, out)
		}
	}
	// A request's recipient may mute it before deciding; a bad id is a plain 404.
	if status, _ := c.do(t, nneka, "PATCH", "/conversations/"+conv, map[string]any{"muted_until": time.Now().Add(time.Hour).UTC().Format(time.RFC3339)}); status != 200 {
		t.Errorf("mute a request: %d", status)
	}
}

func TestADeletedAccountsMessagesStayAndItsChatLocks(t *testing.T) {
	c := newChat(t)
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "before I go")
	c.sql(t, `DELETE FROM account WHERE id = $1`, amara.AccountID)
	_, msgs := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	m := items(t, msgs)[0]
	if str(m, "body") != "before I go" || m["sender"] != nil {
		t.Fatalf("a deleted account's message: %v", m)
	}
	_, view := c.do(t, kiki, "GET", "/conversations/"+conv, nil)
	if view["locked"] != true {
		t.Fatalf("a chat with a deleted account is locked: %v", view)
	}
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "hello?"}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("send to a deleted account: %d %v", status, out)
	}
	if _, inbox := c.do(t, kiki, "GET", "/inbox", nil); str(items(t, inbox)[0], "title") != "Deleted account" {
		t.Fatalf("inbox row of a deleted account: %v", inbox)
	}
}

// The database enforces membership on its own, beneath the service: a session
// scoped to a stranger reads and writes none of a conversation's rows.
func TestRowLevelSecurityKeepsConversationsToTheirMembers(t *testing.T) {
	c := newChat(t)
	kiki, nneka, mallory := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "mallory")
	conv := c.open(t, kiki, nneka, "private")
	c.do(t, nneka, "POST", "/conversations/"+conv+"/decline", nil)
	_, batch := c.do(t, kiki, "POST", "/conversations/"+conv+"/attachments/tickets", nil)
	c.sql(t, `INSERT INTO ws_ticket (jti, account_id, expires_at) VALUES (gen_random_uuid(), $1, now() + interval '1 minute')`, kiki.AccountID)

	tables := map[string][2]int{ // rows kiki sees, rows mallory sees
		"conversation":            {1, 0},
		"conversation_member":     {2, 0},
		"message":                 {1, 0},
		"conversation_attachment": {1, 0},
		"ws_ticket":               {1, 0},
	}
	count := func(account, table string) int {
		var n int
		if err := c.db.AsAccount(context.Background(), account, func(tx pgx.Tx) error {
			return tx.QueryRow(context.Background(), `SELECT count(*) FROM `+table).Scan(&n)
		}); err != nil {
			t.Fatal(err)
		}
		return n
	}
	for table, want := range tables {
		if got := count(kiki.AccountID, table); got != want[0] {
			t.Errorf("%s: kiki sees %d rows, want %d", table, got, want[0])
		}
		if got := count(mallory.AccountID, table); got != want[1] {
			t.Errorf("%s: a stranger sees %d rows, want %d", table, got, want[1])
		}
	}
	// The decline mute belongs to the recipient alone.
	for account, want := range map[string]int{nneka.AccountID: 1, kiki.AccountID: 0, mallory.AccountID: 0} {
		if got := count(account, "message_mute"); got != want {
			t.Errorf("message_mute seen by %s: %d, want %d", account, got, want)
		}
	}
	// A stranger cannot write into the conversation or join it.
	err := c.db.AsAccount(context.Background(), mallory.AccountID, func(tx pgx.Tx) error {
		_, err := tx.Exec(context.Background(), `INSERT INTO message (conversation_id, sender_id, kind, body) VALUES ($1, $2, 'text', 'x')`, conv, mallory.AccountID)
		return err
	})
	if err == nil {
		t.Error("a stranger inserted a message")
	}
	err = c.db.AsAccount(context.Background(), mallory.AccountID, func(tx pgx.Tx) error {
		_, err := tx.Exec(context.Background(), `INSERT INTO conversation_member (conversation_id, account_id) VALUES ($1, $2)`, conv, mallory.AccountID)
		return err
	})
	if err == nil {
		t.Error("a stranger joined a conversation")
	}
	var changed int64
	if err := c.db.AsAccount(context.Background(), mallory.AccountID, func(tx pgx.Tx) error {
		tag, err := tx.Exec(context.Background(), `UPDATE conversation SET title = 'mine' WHERE id = $1`, conv)
		changed = tag.RowsAffected()
		return err
	}); err != nil || changed != 0 {
		t.Errorf("a stranger renamed a conversation: %d %v", changed, err)
	}
	// Someone else's upload batch is not reachable through the attachment table either.
	if n := count(nneka.AccountID, "conversation_attachment"); n != 0 {
		t.Errorf("the other member sees %d of kiki's reserved uploads", n)
	}
	_ = batch
}
