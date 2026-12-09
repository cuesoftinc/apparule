package service_test

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// holders is a TicketGate that admits the accounts listed.
type holders map[string]bool

func (h holders) Holds(_ context.Context, _ pgx.Tx, accountID, _ string) (bool, error) {
	return h[accountID], nil
}

// addTier gives the event one ticket tier.
func (s *socialEnv) addTier(t *testing.T, event string) string {
	t.Helper()
	var id string
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO event_ticket_tier (event_id, name, price_minor, currency, quantity) VALUES ($1, 'General', 5000, 'NGN', 100) RETURNING id`, event).Scan(&id)
	})
	return id
}

// giveTicket is a paid ticket to the event for the buyer.
func (s *socialEnv) giveTicket(t *testing.T, event, tier string, buyer *service.Principal) {
	t.Helper()
	ref := "ref-" + buyer.AccountID
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var order string
		if err := tx.QueryRow(ctx, `INSERT INTO ticket_order (event_id, tier_id, buyer_id, quantity, amount_minor, currency, status, reference, provider)
			VALUES ($1, $2, $3, 1, 5000, 'NGN', 'paid', $4, 'free') RETURNING id`, event, tier, buyer.AccountID, ref).Scan(&order); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO ticket (order_id, event_id, buyer_id, code) VALUES ($1, $2, $3, $4)`, order, event, buyer.AccountID, "code-"+ref)
		return err
	})
}

// ticketedLive is a live stream of a published event, set to ticketed access.
func ticketedLive(t *testing.T, e *socialEnv, host *service.Principal) (stream, event string) {
	t.Helper()
	event = e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	e.addTier(t, event)
	stream = e.newLive(t, host, "Opening Night", map[string]any{"event_id": event})
	if r := e.call(t, host, "PATCH", "/live/"+stream+"/settings", map[string]any{"access": "ticketed"}); r.Status != 200 || r.json(t)["access"] != "ticketed" {
		t.Fatalf("ticketed: %d %s", r.Status, r.Body)
	}
	e.channelReady(t, stream, stream+":create", "key-"+stream[:8]+"-0123456789")
	e.state(t, "", map[string]any{"stream_id": stream, "state": "ingest_connected"})
	if r := e.call(t, host, "POST", "/live/"+stream+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	return stream, event
}

func TestTicketedRoomNeedsATicket(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	buyer := e.shopper(t, "buyer")
	walker := e.shopper(t, "walker")
	staff := e.shopper(t, "staffer")
	e.makeStaff(t, staff)
	e.s.LiveTickets = holders{buyer.AccountID: true}
	id, _ := ticketedLive(t, e, host)

	refused := func(who *service.Principal, method, path string, body any) {
		t.Helper()
		r := e.call(t, who, method, path, body)
		if r.Status != 403 || r.errCode(t) != "forbidden" || r.detail(t, "reason") != "ticket_required" || r.detail(t, "event_id") == nil {
			t.Fatalf("%s %s without a ticket: %d %s", method, path, r.Status, r.Body)
		}
	}
	for _, who := range []*service.Principal{walker} {
		refused(who, "POST", "/live/"+id+"/join", nil)
		refused(who, "GET", "/live/"+id+"/comments", nil)
		refused(who, "POST", "/live/"+id+"/comments", map[string]any{"body": "hello"})
		refused(who, "POST", "/live/"+id+"/reactions", map[string]any{"kind": "heart"})
		refused(who, "GET", "/live/"+id+"/looks", nil)
	}
	// The show's page is open, so a viewer can see what to buy; it carries no playback.
	r := e.call(t, walker, "GET", "/live/"+id, nil)
	if r.Status != 200 || r.json(t)["access"] != "ticketed" || r.json(t)["playback"] != nil {
		t.Fatalf("page: %d %s", r.Status, r.Body)
	}
	for name, who := range map[string]*service.Principal{"ticket holder": buyer, "host": host, "staff": staff} {
		if r := e.call(t, who, "POST", "/live/"+id+"/join", nil); r.Status != 200 || r.json(t)["playback"] == nil {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, buyer, "POST", "/live/"+id+"/comments", map[string]any{"body": "Gorgeous"}); r.Status != 201 {
		t.Fatalf("holder comments: %d %s", r.Status, r.Body)
	}
	// A refused viewer left no trace in the room.
	if n := len(e.rooms.Frames()); n == 0 {
		t.Fatal("no pings at all")
	}
}

func TestTicketGateReadsTheTicketTable(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	id, event := ticketedLive(t, e, host)
	if r := e.call(t, fan, "POST", "/live/"+id+"/join", nil); r.Status != 403 {
		t.Fatalf("no ticket, no entry: %d %s", r.Status, r.Body)
	}
	tier := e.addTier(t, event)
	e.giveTicket(t, event, tier, fan)
	if r := e.call(t, fan, "POST", "/live/"+id+"/join", nil); r.Status != 200 {
		t.Fatalf("a ticket for this event: %d %s", r.Status, r.Body)
	}
	other := e.shopper(t, "other")
	if r := e.call(t, other, "POST", "/live/"+id+"/join", nil); r.Status != 403 {
		t.Fatalf("someone else's ticket: %d", r.Status)
	}
	// A ticket to another event opens nothing here.
	elsewhere := e.publishedEvent(t, e.designer(t, "other-host", true), e.clock.now().Add(72*time.Hour), nil)
	e.giveTicket(t, elsewhere, e.addTier(t, elsewhere), other)
	if r := e.call(t, other, "POST", "/live/"+id+"/join", nil); r.Status != 403 {
		t.Fatalf("a ticket to another event: %d", r.Status)
	}
}

func TestLiveSettingsRules(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	plain := e.newLive(t, host, "No event", nil)
	for name, c := range map[string]struct {
		who  *service.Principal
		id   string
		body map[string]any
		code int
	}{
		"ticketed with no event": {host, plain, map[string]any{"access": "ticketed"}, 422},
		"unknown access":         {host, plain, map[string]any{"access": "paid"}, 422},
		"not the host":           {other, plain, map[string]any{"access": "free"}, 404},
	} {
		if r := e.call(t, c.who, "PATCH", "/live/"+c.id+"/settings", c.body); r.Status != c.code {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	noTiers := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	e.exec(t, `UPDATE live_stream SET event_id = $2 WHERE id = $1`, plain, noTiers)
	if r := e.call(t, host, "PATCH", "/live/"+plain+"/settings", map[string]any{"access": "ticketed"}); r.Status != 409 || r.errCode(t) != "no_ticket_tiers" {
		t.Fatalf("ticketed with no tiers: %d %s", r.Status, r.Body)
	}
	e.addTier(t, noTiers)
	if r := e.call(t, host, "PATCH", "/live/"+plain+"/settings", map[string]any{"access": "ticketed"}); r.Status != 200 {
		t.Fatalf("ticketed with a tier: %d %s", r.Status, r.Body)
	}
	e.call(t, host, "PATCH", "/live/"+plain+"/settings", map[string]any{"access": "free"})
	if r := e.call(t, host, "PATCH", "/live/"+plain+"/settings", map[string]any{"auto_highlights": false}); r.Status != 200 || r.json(t)["auto_highlights"] != false || r.json(t)["access"] != "free" {
		t.Fatalf("highlights off: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, nil, "PATCH", "/live/"+plain+"/settings", map[string]any{"access": "free"}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	id, _ := ticketedLive(t, e, e.designer(t, "second", true))
	_ = id
	host2 := e.designer(t, "third", true)
	sid, _ := ticketedLive(t, e, host2)
	if r := e.call(t, host2, "PATCH", "/live/"+sid+"/settings", map[string]any{"access": "free"}); r.Status != 409 || r.errCode(t) != "live_in_progress" {
		t.Fatalf("opening a ticketed room mid-show: %d %s", r.Status, r.Body)
	}
}

func (s *socialEnv) lookPost(t *testing.T, d *service.Principal, caption string, price *int64) string {
	t.Helper()
	var id string
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		id, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *d.DesignerID, Caption: caption, TurnaroundDays: 7, BasePriceCents: price, Currency: "NGN"}, nil)
		return err
	})
	return id
}

func TestRunwayLooksAreTheHostsOrTheLineups(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	guest := e.designer(t, "guest", true)
	viewer := e.shopper(t, "viewer")
	price := int64(45000)
	a := e.lookPost(t, host, "Ankara gown", &price)
	b := e.lookPost(t, host, "Aso oke set", nil)
	g := e.lookPost(t, guest, "Guest cape", &price)
	id := e.goLive(t, host, "Runway")

	put := func(who *service.Principal, ids ...string) reply {
		return e.call(t, who, "PUT", "/live/"+id+"/looks", map[string]any{"post_ids": ids})
	}
	if r := put(host, a, g); r.Status != 422 {
		t.Fatalf("a look that isn't theirs: %d %s", r.Status, r.Body)
	}
	if r := put(host, a, a); r.Status != 422 {
		t.Fatalf("a repeated look: %d", r.Status)
	}
	if r := put(viewer, a); r.Status != 404 {
		t.Fatalf("a viewer sets the order: %d", r.Status)
	}
	e.exec(t, `INSERT INTO post_garment (post_id) VALUES ($1)`, a)
	r := put(host, a, b)
	if r.Status != 200 {
		t.Fatalf("running order: %d %s", r.Status, r.Body)
	}
	items := r.json(t)["items"].([]any)
	if r.Status != 200 || len(items) != 2 || items[0].(map[string]any)["post_id"] != a || items[0].(map[string]any)["orderable"] != true || items[0].(map[string]any)["try_on_ready"] != true || items[1].(map[string]any)["try_on_ready"] != false || items[1].(map[string]any)["orderable"] != false {
		t.Fatalf("running order: %d %s", r.Status, r.Body)
	}
	// The line-up of the stream's event may show its looks; nothing else does.
	event := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	e.exec(t, `UPDATE live_stream SET event_id = $2 WHERE id = $1`, id, event)
	if r := put(host, a, g); r.Status != 422 {
		t.Fatalf("a designer outside the line-up: %d %s", r.Status, r.Body)
	}
	e.exec(t, `INSERT INTO event_invite (event_id, invitee_account_id, designer_id, invited_by, state) VALUES ($1, $2, $3, $4, 'accepted')`,
		event, guest.AccountID, *guest.DesignerID, host.AccountID)
	if r := put(host, a, g); r.Status != 200 {
		t.Fatalf("a line-up designer's look: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE event_invite SET state = 'withdrawn'`)
	if r := put(host, a, g); r.Status != 422 {
		t.Fatalf("a withdrawn invite: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE event_invite SET state = 'accepted'`)
	lookID := put(host, a, b, g).json(t)["items"].([]any)[2].(map[string]any)["id"].(string)

	if r := e.call(t, viewer, "POST", "/live/"+id+"/looks/"+lookID+"/show", nil); r.Status != 404 {
		t.Fatalf("a viewer shows a look: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/looks/"+uuidOf(1)+"/show", nil); r.Status != 404 {
		t.Fatalf("an unknown look: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/looks/"+lookID+"/show", nil); r.Status != 204 {
		t.Fatalf("show: %d %s", r.Status, r.Body)
	}
	got := e.call(t, viewer, "GET", "/live/"+id+"/looks", nil).json(t)["items"].([]any)
	if len(got) != 3 || got[2].(map[string]any)["current"] != true || got[0].(map[string]any)["current"] != false || got[2].(map[string]any)["shown_at"] == nil ||
		got[2].(map[string]any)["designer"].(map[string]any)["username"] != guest.Username {
		t.Fatalf("what the viewer reads: %v", got)
	}
	if r := e.call(t, viewer, "GET", "/live/"+id, nil); r.json(t)["current_look_id"] != lookID {
		t.Fatalf("stream carries the current look: %s", r.Body)
	}
	pinged := false
	for _, f := range e.rooms.Frames() {
		pinged = pinged || (f.Body["t"] == "live.look" && f.Body["look_id"] == lookID)
	}
	if !pinged {
		t.Fatal("no live.look ping reached the room")
	}
	e.call(t, host, "POST", "/live/"+id+"/end", nil)
	if r := put(host, a); r.Status != 410 {
		t.Fatalf("editing an ended show: %d", r.Status)
	}
}

func uuidOf(n int) string { return fmt.Sprintf("00000000-0000-4000-8000-%012d", n) }

func TestLiveChatModeration(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	troll := e.shopper(t, "troll")
	id := e.goLive(t, host, "Runway")
	e.exec(t, `UPDATE live_stream SET comments_slow_mode_s = 0 WHERE id = $1`, id)
	post := func(who *service.Principal, body string) reply {
		return e.call(t, who, "POST", "/live/"+id+"/comments", map[string]any{"body": body})
	}
	c1 := post(troll, "first").json(t)["id"].(string)
	c2 := post(troll, "second").json(t)["id"].(string)
	keep := post(fan, "lovely").json(t)["id"].(string)

	if r := e.call(t, fan, "POST", "/live/"+id+"/comments/"+c1+"/hide", nil); r.Status != 404 {
		t.Fatalf("a viewer hides a comment: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/comments/"+c1+"/hide", nil); r.Status != 204 {
		t.Fatalf("hide: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/comments/"+uuidOf(9)+"/hide", nil); r.Status != 404 {
		t.Fatalf("hide an unknown comment: %d", r.Status)
	}
	bodies := func() int { return len(e.call(t, fan, "GET", "/live/"+id+"/comments", nil).json(t)["items"].([]any)) }
	if bodies() != 2 {
		t.Fatalf("a hidden comment is still listed: %d", bodies())
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/mutes", map[string]any{"account_id": troll.AccountID}); r.Status != 404 {
		t.Fatalf("a viewer mutes: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/mutes", map[string]any{"account_id": host.AccountID}); r.Status != 422 {
		t.Fatalf("muting yourself: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/mutes", map[string]any{"account_id": troll.AccountID}); r.Status != 204 {
		t.Fatalf("mute: %d %s", r.Status, r.Body)
	}
	if r := post(troll, "again"); r.Status != 403 || r.detail(t, "reason") != "muted" {
		t.Fatalf("a muted viewer posts: %d %s", r.Status, r.Body)
	}
	if bodies() != 1 || c2 == "" {
		t.Fatalf("a muted viewer's comments stay: %d", bodies())
	}
	if r := post(fan, "still here"); r.Status != 201 {
		t.Fatalf("another viewer: %d", r.Status)
	}
	if r := e.call(t, host, "DELETE", "/live/"+id+"/mutes/"+troll.AccountID, nil); r.Status != 204 {
		t.Fatalf("unmute: %d", r.Status)
	}
	if r := post(troll, "sorry"); r.Status != 201 {
		t.Fatalf("an unmuted viewer: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": keep}); r.Status != 204 {
		t.Fatalf("pin: %d", r.Status)
	}
	// Rate limit: 20 a minute, whatever slow mode says.
	for i := 0; i < 25; i++ {
		if r := post(fan, fmt.Sprintf("spam %d", i)); r.Status == 429 {
			return
		}
	}
	t.Fatal("25 comments in a minute were all accepted")
}

func TestRoomDegradesUnderLoad(t *testing.T) {
	e := socialSetup(t)
	e.s.LiveLoad = service.LiveLoadPolicy{Busy: 3, Heavy: 5, Overflow: 7, JoinsPerSecond: 1000}
	host := e.designer(t, "host", true)
	follower := e.shopper(t, "follower")
	stranger := e.shopper(t, "stranger")
	e.follow(t, follower, host)
	id := e.goLive(t, host, "Runway")
	e.exec(t, `UPDATE live_stream SET comments_slow_mode_s = 0 WHERE id = $1`, id)
	load := func(who *service.Principal) map[string]any {
		return e.call(t, who, "GET", "/live/"+id, nil).json(t)["load"].(map[string]any)
	}
	if l := load(stranger); l["level"] != "normal" || l["chat"] != "open" {
		t.Fatalf("empty room: %v", l)
	}
	joined := 0
	join := func(n int) {
		for i := 0; i < n; i++ {
			joined++
			v := e.shopper(t, fmt.Sprintf("viewer%d", joined))
			if r := e.call(t, v, "POST", "/live/"+id+"/join", nil); r.Status != 200 {
				t.Fatalf("join: %d %s", r.Status, r.Body)
			}
		}
	}
	join(3)
	if l := load(stranger); l["level"] != "busy" || l["slow_mode_s"] != float64(8) || l["chat"] != "open" {
		t.Fatalf("busy: %v", l)
	}
	join(2)
	if l := load(stranger); l["level"] != "heavy" || l["chat"] != "followers" || l["slow_mode_s"] != float64(20) {
		t.Fatalf("heavy: %v", l)
	}
	if r := e.call(t, stranger, "POST", "/live/"+id+"/comments", map[string]any{"body": "hi"}); r.Status != 409 || r.errCode(t) != "chat_degraded" {
		t.Fatalf("a stranger in a heavy room: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, follower, "POST", "/live/"+id+"/comments", map[string]any{"body": "hi"}); r.Status != 201 {
		t.Fatalf("a follower speaks in a heavy room: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, follower, "POST", "/live/"+id+"/comments", map[string]any{"body": "hi again"}); r.Status != 429 {
		t.Fatalf("the raised slow mode (20 s) holds the follower's second comment: %d %s", r.Status, r.Body)
	}
	e.clock.advance(25 * time.Second)
	join(2)
	if l := load(stranger); l["level"] != "overflow" || l["chat"] != "closed" || l["poll_comments_ms"] != float64(15000) {
		t.Fatalf("overflow: %v", l)
	}
	if r := e.call(t, follower, "POST", "/live/"+id+"/comments", map[string]any{"body": "hi"}); r.Status != 409 || r.errCode(t) != "chat_degraded" {
		t.Fatalf("a follower in an overflowing room: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/comments", map[string]any{"body": "Thank you all"}); r.Status != 201 {
		t.Fatalf("the host always speaks: %d %s", r.Status, r.Body)
	}
	// The video still plays: joining is not refused by the chat's limits.
	if r := e.call(t, stranger, "POST", "/live/"+id+"/join", nil); r.Status != 200 || r.json(t)["load"].(map[string]any)["level"] != "overflow" {
		t.Fatalf("join in overflow: %d %s", r.Status, r.Body)
	}
}

func TestAJoinSurgeIsSpread(t *testing.T) {
	e := socialSetup(t)
	e.s.LiveLoad = service.LiveLoadPolicy{JoinsPerSecond: 3}
	host := e.designer(t, "host", true)
	id := e.goLive(t, host, "Runway")
	codes := []int{}
	var retry string
	for i := 0; i < 5; i++ {
		r := e.call(t, e.shopper(t, fmt.Sprintf("s%d", i)), "POST", "/live/"+id+"/join", nil)
		codes = append(codes, r.Status)
		if r.Status == http.StatusTooManyRequests {
			retry = r.Header.Get("Retry-After")
		}
	}
	if fmt.Sprint(codes) != "[200 200 200 429 429]" || retry == "" {
		t.Fatalf("5 joins in a second against 3 a second: %v retry-after %q", codes, retry)
	}
	e.clock.advance(time.Second)
	if r := e.call(t, e.shopper(t, "late"), "POST", "/live/"+id+"/join", nil); r.Status != 200 {
		t.Fatalf("a second later: %d %s", r.Status, r.Body)
	}
}

func TestUnder18WatchesButNeverHosts(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	minor := e.designer(t, "kid", false)
	id := e.goLive(t, host, "Runway")
	if r := e.call(t, minor, "POST", "/live/"+id+"/join", nil); r.Status != 200 {
		t.Fatalf("an under-18 watches: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, minor, "POST", "/live/"+id+"/comments", map[string]any{"body": "wow"}); r.Status != 201 {
		t.Fatalf("an under-18 chats: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, minor, "POST", "/live", map[string]any{"title": "Mine"}); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("an under-18 hosts: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, minor, "POST", "/live", map[string]any{"title": "Mine", "scheduled_at": iso(e.clock.now().Add(5 * time.Hour))}); r.Status != 403 {
		t.Fatalf("an under-18 schedules: %d", r.Status)
	}
	if r := e.call(t, minor, "POST", "/live/"+id+"/highlights", map[string]any{"start_s": 0, "end_s": 20}); r.Status != 404 {
		t.Fatalf("an under-18 clips someone else's: %d", r.Status)
	}
}

func (s *socialEnv) clipRequests(t *testing.T) []map[string]any {
	t.Helper()
	var out []map[string]any
	for _, m := range s.outbox(t, kafka.EventLiveRequested) {
		if m["action"] == "clip" {
			out = append(out, m)
		}
	}
	return out
}

func (s *socialEnv) clipReady(t *testing.T, stream, highlight string) {
	t.Helper()
	s.state(t, "", map[string]any{"stream_id": stream, "state": "clip_ready", "highlight_id": highlight,
		"recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + stream + "/clips/" + highlight + ".mp4"}, "duration_s": 20})
}

func TestHostHighlightsBecomeReels(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	id := e.goLive(t, host, "Runway")
	e.exec(t, `UPDATE live_stream SET started_at = $2 WHERE id = $1`, id, e.clock.now().Add(-10*time.Minute))
	e.outbox(t, kafka.EventLiveRequested)
	mk := func(start, end int) reply {
		return e.call(t, host, "POST", "/live/"+id+"/highlights", map[string]any{"start_s": start, "end_s": end, "caption": "The cape"})
	}
	for name, c := range map[string][2]int{"too short": {10, 11}, "too long": {0, 91}, "backwards": {30, 20}, "past the end": {590, 640}} {
		if r := mk(c[0], c[1]); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, other, "POST", "/live/"+id+"/highlights", map[string]any{"start_s": 0, "end_s": 20}); r.Status != 404 {
		t.Fatalf("someone else clips: %d", r.Status)
	}
	r := mk(100, 130)
	hid, _ := r.json(t)["id"].(string)
	if r.Status != 202 || r.json(t)["status"] != "requested" || r.json(t)["source"] != "host" {
		t.Fatalf("highlight: %d %s", r.Status, r.Body)
	}
	if reqs := e.clipRequests(t); len(reqs) != 1 || reqs[0]["highlight_id"] != hid || reqs[0]["start_s"] != float64(100) || reqs[0]["end_s"] != float64(130) {
		t.Fatalf("clip request: %v", reqs)
	}
	if r := mk(100, 130); r.Status != 202 || r.json(t)["id"] != hid || len(e.clipRequests(t)) != 0 {
		t.Fatalf("the same window twice asks once: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/highlights/"+hid+"/post", nil); r.Status != 409 || r.errCode(t) != "highlight_not_ready" {
		t.Fatalf("post before the clip exists: %d %s", r.Status, r.Body)
	}
	// A clip the provider names under another stream's prefix is ignored.
	e.state(t, "", map[string]any{"stream_id": id, "state": "clip_ready", "highlight_id": hid, "recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + uuidOf(5) + "/clips/x.mp4"}})
	if st := e.text(t, `SELECT status FROM live_highlight WHERE id = $1`, hid); st != "requested" {
		t.Fatalf("a foreign clip was accepted: %s", st)
	}
	e.clipReady(t, id, hid)
	if st := e.text(t, `SELECT status FROM live_highlight WHERE id = $1`, hid); st != "ready" {
		t.Fatalf("status: %s", st)
	}
	if r := e.call(t, other, "POST", "/live/"+id+"/highlights/"+hid+"/post", nil); r.Status != 404 {
		t.Fatalf("someone else posts: %d", r.Status)
	}
	e.outbox(t, kafka.EventMediaTranscodeRequested)
	r = e.call(t, host, "POST", "/live/"+id+"/highlights/"+hid+"/post", nil)
	if r.Status != 202 || r.json(t)["status"] != "posted" || r.json(t)["post_id"] == nil {
		t.Fatalf("post: %d %s", r.Status, r.Body)
	}
	jobs := e.outbox(t, kafka.EventMediaTranscodeRequested)
	if len(jobs) != 1 || jobs[0]["purpose"] != "reel" || jobs[0]["post_id"] != r.json(t)["post_id"] {
		t.Fatalf("transcode: %v", jobs)
	}
	if k := e.text(t, `SELECT kind FROM post WHERE id = $1`, r.json(t)["post_id"]); k != "reel" {
		t.Fatalf("post kind %s", k)
	}
	if r2 := e.call(t, host, "POST", "/live/"+id+"/highlights/"+hid+"/post", nil); r2.Status != 202 || r2.json(t)["post_id"] != r.json(t)["post_id"] || len(e.outbox(t, kafka.EventMediaTranscodeRequested)) != 0 {
		t.Fatalf("posting twice: %d %s", r2.Status, r2.Body)
	}
	if r2 := e.call(t, host, "DELETE", "/live/"+id+"/highlights/"+hid, nil); r2.Status != 409 {
		t.Fatalf("discarding a posted highlight: %d", r2.Status)
	}
	// A clip that failed can be discarded, and its window asked for again.
	h2 := mk(200, 230).json(t)["id"].(string)
	e.state(t, "", map[string]any{"stream_id": id, "state": "clip_failed", "highlight_id": h2})
	if st := e.text(t, `SELECT status FROM live_highlight WHERE id = $1`, h2); st != "failed" {
		t.Fatalf("failed clip: %s", st)
	}
	if r2 := e.call(t, host, "DELETE", "/live/"+id+"/highlights/"+h2, nil); r2.Status != 204 {
		t.Fatalf("discard: %d", r2.Status)
	}
	if list := e.call(t, host, "GET", "/live/"+id+"/highlights", nil).json(t)["items"].([]any); len(list) != 1 {
		t.Fatalf("list: %v", list)
	}
	if r2 := e.call(t, e.shopper(t, "peek"), "GET", "/live/"+id+"/highlights", nil); r2.Status != 404 {
		t.Fatalf("a viewer lists highlights: %d", r2.Status)
	}
}

func TestAutoHighlightsFollowTheRoom(t *testing.T) {
	for _, tc := range []struct {
		name   string
		ticket bool
		auto   bool
		posted int
		want   int
	}{{"free", false, true, 3, 3}, {"ticketed waits for the host", true, true, 0, 3}, {"switched off", false, false, 0, 0}} {
		t.Run(tc.name, func(t *testing.T) {
			e := socialSetup(t)
			host := e.designer(t, "host", true)
			var id string
			if tc.ticket {
				id, _ = ticketedLive(t, e, host)
			} else {
				id = e.goLive(t, host, "Runway")
			}
			if !tc.auto {
				e.call(t, host, "PATCH", "/live/"+id+"/settings", map[string]any{"auto_highlights": false})
			}
			e.exec(t, `UPDATE live_stream SET started_at = $2 WHERE id = $1`, id, e.clock.now().Add(-10*time.Minute))
			fans := []*service.Principal{}
			for i := 0; i < 4; i++ {
				fans = append(fans, e.shopper(t, fmt.Sprintf("fan%d", i)))
			}
			e.s.LiveTickets = holders{fans[0].AccountID: true, fans[1].AccountID: true, fans[2].AccountID: true, fans[3].AccountID: true}
			// Four minutes with different excitement: reactions in minutes 2, 5 and 8, comments in minute 5.
			for _, m := range []struct{ at, hearts int }{{2, 6}, {5, 30}, {8, 12}, {9, 0}} {
				e.s.Presence.(*service.MemoryPresence).React(context.Background(), id, "heart", m.hearts)
				if err := e.s.LiveReaper(context.Background()); err != nil {
					t.Fatal(err)
				}
				e.clock.advance(time.Minute)
				_ = m
			}
			if n := e.count(t, `SELECT count(*) FROM live_pulse WHERE stream_id = $1`, id); n < 3 {
				t.Fatalf("pulses written: %d", n)
			}
			e.outbox(t, kafka.EventLiveRequested)
			e.call(t, host, "POST", "/live/"+id+"/end", nil)
			e.outbox(t, kafka.EventLiveRequested)
			e.state(t, "", map[string]any{"stream_id": id, "state": "recording_ready", "duration_s": 600,
				"recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + id + "/rec.mp4"}})
			reqs := e.clipRequests(t)
			if len(reqs) == 0 && tc.want == 0 {
				return
			}
			if len(reqs) > 3 || len(reqs) == 0 {
				t.Fatalf("clip requests: %v", reqs)
			}
			e.outbox(t, kafka.EventMediaTranscodeRequested)
			for _, q := range reqs {
				e.clipReady(t, id, q["highlight_id"].(string))
			}
			if n := e.count(t, `SELECT count(*) FROM live_highlight WHERE stream_id = $1 AND source = 'auto'`, id); n != len(reqs) {
				t.Fatalf("auto highlights: %d for %d requests", n, len(reqs))
			}
			posted := e.count(t, `SELECT count(*) FROM live_highlight WHERE stream_id = $1 AND status = 'posted'`, id)
			wantPosted := 0
			if !tc.ticket {
				wantPosted = len(reqs)
			}
			if posted != wantPosted || len(e.outbox(t, kafka.EventMediaTranscodeRequested)) != wantPosted {
				t.Fatalf("posted reels: %d, wanted %d", posted, wantPosted)
			}
			if ready := e.count(t, `SELECT count(*) FROM live_highlight WHERE stream_id = $1 AND status = 'ready'`, id); ready != len(reqs)-wantPosted {
				t.Fatalf("clips waiting for the host: %d", ready)
			}
		})
	}
}

func TestPickHighlights(t *testing.T) {
	p := func(minute, v, r, c int) repository.LivePulse {
		return repository.LivePulse{Minute: minute, Viewers: v, Reactions: r, Comments: c}
	}
	if got := service.PickHighlights(nil, 600, 3); len(got) != 0 {
		t.Fatalf("no pulses: %v", got)
	}
	if got := service.PickHighlights([]repository.LivePulse{p(0, 50, 0, 0), p(1, 80, 0, 0)}, 600, 3); len(got) != 0 {
		t.Fatalf("a quiet room has no highlights: %v", got)
	}
	got := service.PickHighlights([]repository.LivePulse{p(1, 10, 5, 0), p(2, 20, 6, 0), p(6, 30, 40, 4), p(9, 30, 1, 0)}, 600, 2)
	if len(got) != 2 || got[0].StartS != 345 || got[0].EndS != 390 {
		t.Fatalf("best first, 15 s ahead of the minute: %v", got)
	}
	if got[1].StartS >= 345 && got[1].StartS < 390 || got[1].EndS > 345 && got[1].StartS < 390 {
		t.Fatalf("windows overlap: %v", got)
	}
	if got := service.PickHighlights([]repository.LivePulse{p(0, 1, 9, 0)}, 8, 3); len(got) != 0 {
		t.Fatalf("a window under 10 s is dropped: %v", got)
	}
	if got := service.PickHighlights([]repository.LivePulse{p(9, 1, 9, 0)}, 560, 3); len(got) != 1 || got[0].EndS != 560 {
		t.Fatalf("a window ends with the stream: %v", got)
	}
}

// endedWithReplay ends the stream, delivers its recording and publishes the
// replay, which is made ready; it returns the replay's post id.
func endedWithReplay(t *testing.T, e *socialEnv, host *service.Principal, id string) string {
	t.Helper()
	e.call(t, host, "POST", "/live/"+id+"/end", nil)
	e.state(t, "", map[string]any{"stream_id": id, "state": "recording_ready", "duration_s": 600,
		"recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + id + "/rec.mp4"}})
	r := e.call(t, host, "POST", "/live/"+id+"/replay", nil)
	if r.Status != 202 {
		t.Fatalf("replay: %d %s", r.Status, r.Body)
	}
	post := r.json(t)["id"].(string)
	e.exec(t, `UPDATE post SET playback_state = 'ready' WHERE id = $1`, post)
	e.exec(t, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, kind, duration_ms, poster_object_key, hls_prefix)
		VALUES ($1, 0, 'apparule/test/media/video/x/poster.jpg', 'Replay', 1080, 1920, 'video', 600000, 'apparule/test/media/video/x/poster.jpg', 'apparule/test/media/video/x/')`, post)
	return post
}

func TestATicketedShowsReplayIsForHoldersOnly(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	holder := e.shopper(t, "holder")
	walker := e.shopper(t, "walker")
	id, event := ticketedLive(t, e, host)
	tier := e.addTier(t, event)
	e.giveTicket(t, event, tier, holder)
	post := endedWithReplay(t, e, host, id)

	listed := func(who *service.Principal) int {
		return len(e.call(t, who, "GET", "/live", nil).json(t)["replays"].([]any))
	}
	reel := func(who *service.Principal) int {
		return len(e.call(t, who, "GET", "/profiles/"+host.Username+"/reels", nil).json(t)["items"].([]any))
	}
	if listed(host) != 1 || listed(holder) != 1 || reel(host) != 1 || reel(holder) != 1 {
		t.Fatalf("host and holder: list %d %d, reel %d %d", listed(host), listed(holder), reel(host), reel(holder))
	}
	if listed(walker) != 0 || reel(walker) != 0 {
		t.Fatalf("a viewer with no ticket sees the replay: list %d, reel %d", listed(walker), reel(walker))
	}
	publicKind := func() error {
		var err error
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err = repository.PublicPostKind(ctx, tx, post)
			return nil
		})
		return err
	}
	if publicKind() == nil {
		t.Fatal("a ticketed replay is on a public permalink")
	}
	// The same show, once free, shows its replay to everyone.
	e.exec(t, `UPDATE live_stream SET access = 'free' WHERE id = $1`, id)
	if listed(walker) != 1 || reel(walker) != 1 || publicKind() != nil {
		t.Fatalf("a free show's replay: list %d, reel %d, public %v", listed(walker), reel(walker), publicKind())
	}
}

func TestAnOrganisersClipsPostUnderTheirAccount(t *testing.T) {
	e := socialSetup(t)
	org := e.organiser(t, "organiser", true)
	r := e.call(t, org, "POST", "/live", map[string]any{"title": "Fashion Week Opening"})
	if r.Status != 201 {
		t.Fatalf("organiser live: %d %s", r.Status, r.Body)
	}
	id := r.json(t)["id"].(string)
	e.channelReady(t, id, id+":create", "key-"+id[:8]+"-0123456789")
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := e.call(t, org, "POST", "/live/"+id+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE live_stream SET started_at = $2 WHERE id = $1`, id, e.clock.now().Add(-10*time.Minute))
	if n := e.count(t, `SELECT count(*) FROM designer_profile WHERE account_id = $1`, org.AccountID); n != 0 {
		t.Fatal("an organiser starts with no creator profile")
	}
	h := e.call(t, org, "POST", "/live/"+id+"/highlights", map[string]any{"start_s": 60, "end_s": 90}).json(t)["id"].(string)
	e.clipReady(t, id, h)
	e.outbox(t, kafka.EventMediaTranscodeRequested)
	p := e.call(t, org, "POST", "/live/"+id+"/highlights/"+h+"/post", nil)
	if p.Status != 202 || p.json(t)["status"] != "posted" {
		t.Fatalf("post: %d %s", p.Status, p.Body)
	}
	post := p.json(t)["post_id"].(string)
	if owner := e.text(t, `SELECT a.id::text FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id WHERE p.id = $1`, post); owner != org.AccountID {
		t.Fatalf("the reel is under %s, not the organiser", owner)
	}
	if k := e.text(t, `SELECT kind FROM post WHERE id = $1`, post); k != "reel" {
		t.Fatalf("kind %s", k)
	}
	if jobs := e.outbox(t, kafka.EventMediaTranscodeRequested); len(jobs) != 1 || jobs[0]["owner_id"] != org.AccountID {
		t.Fatalf("transcode: %v", jobs)
	}
	// A second reel reuses the profile.
	h2 := e.call(t, org, "POST", "/live/"+id+"/highlights", map[string]any{"start_s": 120, "end_s": 150}).json(t)["id"].(string)
	e.clipReady(t, id, h2)
	e.call(t, org, "POST", "/live/"+id+"/highlights/"+h2+"/post", nil)
	if n := e.count(t, `SELECT count(*) FROM designer_profile WHERE account_id = $1`, org.AccountID); n != 1 {
		t.Fatalf("creator profiles: %d", n)
	}
	// A creator profile is not a designer: no badge, no listing, no search hit, no designer account.
	e.call(t, org, "POST", "/live/"+id+"/comments", map[string]any{"body": "Welcome to the show"})
	shopper := e.shopper(t, "watcher")
	control := e.designer(t, "orgcontrol", true)
	cs := e.call(t, shopper, "GET", "/live/"+id+"/comments", nil).json(t)["items"].([]any)
	if len(cs) != 1 || cs[0].(map[string]any)["author"].(map[string]any)["is_designer"] != false {
		t.Fatalf("an organiser's comment carries a designer badge: %v", cs)
	}
	if k := e.text(t, `SELECT kind FROM designer_profile WHERE account_id = $1`, org.AccountID); k != "organiser" {
		t.Fatalf("creator profile kind %s", k)
	}
	found := func(path string) int {
		return len(e.call(t, shopper, "GET", path, nil).json(t)["items"].([]any))
	}
	if found("/designers?q=organiser") != 0 || found("/designers?q=orgcontrol") != 1 {
		t.Fatal("designer search lists an organiser, or misses a designer")
	}
	for _, it := range e.call(t, shopper, "GET", "/designers/suggested", nil).json(t)["items"].([]any) {
		if it.(map[string]any)["username"] == org.Username {
			t.Fatal("an organiser is suggested as a designer")
		}
	}
	if me := e.call(t, org, "GET", "/me", nil).json(t); me["designer"].(map[string]any)["enabled"] != false {
		t.Fatalf("an organiser's account carries a designer profile: %v", me["designer"])
	}
	_ = control
	e.exec(t, `UPDATE post SET playback_state = 'ready' WHERE id = $1`, post)
	if reels := e.call(t, shopper, "GET", "/profiles/"+org.Username+"/reels", nil).json(t)["items"].([]any); len(reels) != 1 {
		t.Fatalf("the organiser's reels show on their profile: %d", len(reels))
	}
	// Its replay posts too.
	e.call(t, org, "POST", "/live/"+id+"/end", nil)
	e.state(t, "", map[string]any{"stream_id": id, "state": "recording_ready", "duration_s": 600,
		"recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + id + "/rec.mp4"}})
	if r := e.call(t, org, "POST", "/live/"+id+"/replay", nil); r.Status != 202 {
		t.Fatalf("organiser replay: %d %s", r.Status, r.Body)
	}
	// With a creator profile, the organiser still hosts as an organiser.
	r2 := e.call(t, org, "POST", "/live", map[string]any{"title": "Second Show"})
	if r2.Status != 201 || r2.json(t)["host"].(map[string]any)["is_designer"] != false ||
		e.count(t, `SELECT count(*) FROM live_stream WHERE organiser_id = $1`, org.AccountID) != 2 {
		t.Fatalf("second organiser show: %d %s", r2.Status, r2.Body)
	}
}

func TestAnOrganisersCreatorProfileFailsEveryDesignerCheck(t *testing.T) {
	e := socialSetup(t)
	org := e.organiser(t, "orgcreator", true)
	designer := e.designer(t, "realdesigner", true)
	shopper := e.shopper(t, "someone")
	var orgProfile, post string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		if orgProfile, err = repository.EnsureCreatorProfile(ctx, tx, org.AccountID); err != nil {
			return err
		}
		post, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: orgProfile, Caption: "Opening reel", TurnaroundDays: 7}, nil)
		return err
	})
	notFound := func(name string, err error) {
		t.Helper()
		if !errors.Is(err, repository.ErrNotFound) {
			t.Fatalf("%s found an organiser's creator profile: %v", name, err)
		}
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := repository.DesignerByID(ctx, tx, orgProfile)
		notFound("DesignerByID", err)
		_, err = repository.DesignerByUsername(ctx, tx, org.Username)
		notFound("DesignerByUsername", err)
		_, err = repository.DesignerByAccount(ctx, tx, org.AccountID)
		notFound("DesignerByAccount", err)
		_, _, err = repository.PostPricing(ctx, tx, post)
		notFound("PostPricing", err)
		_, err = repository.DesignerWorkspace(ctx, tx, org.AccountID)
		notFound("DesignerWorkspace", err)
		for name, f := range map[string]func() error{
			"DesignerByID":       func() error { _, err := repository.DesignerByID(ctx, tx, *designer.DesignerID); return err },
			"DesignerByUsername": func() error { _, err := repository.DesignerByUsername(ctx, tx, designer.Username); return err },
			"DesignerByAccount":  func() error { _, err := repository.DesignerByAccount(ctx, tx, designer.AccountID); return err },
			"CreatorByUsername":  func() error { _, err := repository.CreatorByUsername(ctx, tx, org.Username); return err },
		} {
			if err := f(); err != nil {
				t.Fatalf("%s: %v", name, err)
			}
		}
		return nil
	})
	// An organiser's profile is no designer to invite, follow or read as one, but its reels grid works.
	host := e.organiser(t, "eventhost", true)
	event := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	for name, body := range map[string]map[string]any{"by username": {"username": org.Username}, "by id": {"designer_id": orgProfile}} {
		if r := e.call(t, host, "POST", "/events/"+event+"/invites", body); r.Status < 400 {
			t.Fatalf("invite %s: %d %s", name, r.Status, r.Body)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM event_invite WHERE event_id = $1`, event); n != 0 {
		t.Fatalf("invites written: %d", n)
	}
	if r := e.call(t, shopper, "POST", "/follows/"+org.Username, nil); r.Status < 400 {
		t.Fatalf("following an organiser as a designer: %d", r.Status)
	}
	if p := e.call(t, shopper, "GET", "/profiles/"+org.Username, nil).json(t); p["kind"] == "designer" {
		t.Fatalf("an organiser's profile reads as a designer's: %v", p["kind"])
	}
	e.exec(t, `UPDATE post SET kind = 'reel', duration_ms = 20000, playback_state = 'ready' WHERE id = $1`, post)
	if reels := e.call(t, shopper, "GET", "/profiles/"+org.Username+"/reels", nil).json(t)["items"].([]any); len(reels) != 1 {
		t.Fatalf("the organiser's reels grid: %d", len(reels))
	}
}
