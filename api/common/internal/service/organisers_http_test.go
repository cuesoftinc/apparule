package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"fmt"
	"net/http"
	"path"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// teen is a 13 to 17 account whose parent approved it.
func (s *socialEnv) teen(t *testing.T, p *service.Principal) {
	t.Helper()
	s.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, p.AccountID)
}

func (s *socialEnv) setRole(t *testing.T, p *service.Principal, role string) reply {
	t.Helper()
	return s.call(t, p, "PUT", "/me/roles/"+role, nil)
}

// organiser is an account of the given band that holds the organiser role.
func (s *socialEnv) organiser(t *testing.T, name string, adult bool) *service.Principal {
	t.Helper()
	p := s.shopper(t, name)
	s.band(t, p, "18_plus")
	if r := s.setRole(t, p, "organiser"); r.Status != 200 {
		t.Fatalf("organiser role: %d %s", r.Status, r.Body)
	}
	if !adult {
		s.teen(t, p)
	}
	return s.refresh(t, p)
}

func list(t *testing.T, r reply) []map[string]any {
	t.Helper()
	raw, ok := r.json(t)["items"].([]any)
	if !ok {
		t.Fatalf("items must be a list: %s", r.Body)
	}
	out := make([]map[string]any, len(raw))
	for i, v := range raw {
		out[i] = v.(map[string]any)
	}
	return out
}

func TestRolesOrganiserAndModel(t *testing.T) {
	e := socialSetup(t)
	adult := e.shopper(t, "adult")
	e.band(t, adult, "18_plus")
	minor := e.shopper(t, "minor")
	e.teen(t, minor)
	unknown := e.shopper(t, "unknown")

	if r := e.call(t, nil, "PUT", "/me/roles/model", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, adult, "PUT", "/me/roles/designer", nil); r.Status != 422 {
		t.Fatalf("unknown role: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, adult, "GET", "/me", nil); r.Status != 200 || len(r.json(t)["roles"].([]any)) != 0 {
		t.Fatalf("a new account holds no role: %s", r.Body)
	}
	for i := 0; i < 2; i++ {
		if r := e.setRole(t, adult, "organiser"); r.Status != 200 || fmt.Sprint(r.json(t)["roles"]) != "[organiser]" {
			t.Fatalf("organiser (call %d): %d %s", i+1, r.Status, r.Body)
		}
	}
	if r := e.setRole(t, adult, "model"); r.Status != 200 || fmt.Sprint(r.json(t)["roles"]) != "[model organiser]" {
		t.Fatalf("model: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, adult, "GET", "/me", nil); fmt.Sprint(r.json(t)["roles"]) != "[model organiser]" {
		t.Fatalf("GET /me roles: %s", r.Body)
	}

	// An organiser is 18 and over; a model may be any band.
	for name, who := range map[string]*service.Principal{"minor": minor, "unanswered": unknown} {
		if r := e.setRole(t, who, "organiser"); r.Status != 403 || r.detail(t, "reason") != "age_band" {
			t.Fatalf("%s organiser: %d %s", name, r.Status, r.Body)
		}
		if r := e.setRole(t, who, "model"); r.Status != 200 {
			t.Fatalf("%s model: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, adult, "DELETE", "/me/roles/organiser", nil); r.Status != 200 || fmt.Sprint(r.json(t)["roles"]) != "[model]" {
		t.Fatalf("remove: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, adult, "DELETE", "/me/roles/organiser", nil); r.Status != 200 {
		t.Fatalf("remove twice: %d", r.Status)
	}
}

func TestOrganiserEventsAndGoLive(t *testing.T) {
	e := socialSetup(t)
	start := e.clock.now().Add(72 * time.Hour)
	org := e.organiser(t, "orgone", true)
	other := e.organiser(t, "orgtwo", true)
	shopper := e.shopper(t, "shopper")
	fan := e.shopper(t, "fan")
	minorOrg := e.organiser(t, "orgminor", false)

	if r := e.call(t, shopper, "POST", "/events", e.eventBody(start, nil)); r.Status != 403 || r.detail(t, "reason") != "organiser_required" {
		t.Fatalf("a plain account creates an event: %d %s", r.Status, r.Body)
	}
	r := e.call(t, org, "POST", "/events", e.eventBody(start, nil))
	ev := r.json(t)
	host, _ := ev["host"].(map[string]any)
	if r.Status != 201 || ev["status"] != "draft" || host["username"] != org.Username || host["is_designer"] != false {
		t.Fatalf("organiser create: %d %s", r.Status, r.Body)
	}
	id := ev["id"].(string)
	if r := e.call(t, other, "PATCH", "/events/"+id, map[string]any{"title": "Mine"}); r.Status != 404 {
		t.Fatalf("another organiser edits: %d", r.Status)
	}
	if r := e.call(t, fan, "GET", "/events/"+id, nil); r.Status != 404 {
		t.Fatalf("a draft is the host's: %d", r.Status)
	}
	if r := e.call(t, org, "PATCH", "/events/"+id, map[string]any{"title": "Lagos Runway Night", "status": "published"}); r.Status != 200 || r.json(t)["status"] != "published" {
		t.Fatalf("publish: %d %s", r.Status, r.Body)
	}
	got := e.call(t, fan, "GET", "/events/"+id, nil).json(t)
	if got["title"] != "Lagos Runway Night" || got["host"].(map[string]any)["username"] != org.Username || got["ticketing"] != nil || len(got["lineup"].([]any)) != 0 || got["my_invite"] != nil {
		t.Fatalf("published page: %v", got)
	}
	if mine := e.call(t, org, "GET", "/events/"+id, nil).json(t); mine["is_host"] != true {
		t.Fatalf("is_host: %v", mine)
	}
	if r := e.call(t, fan, "GET", "/events", nil); !contains(string(r.Body), id) {
		t.Fatalf("the organiser's event is listed: %s", r.Body)
	}
	if r := e.call(t, fan, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"}); r.Status != 200 {
		t.Fatalf("rsvp: %d %s", r.Status, r.Body)
	}
	if got := e.call(t, org, "GET", "/events/"+id+"/attendees", nil); got.Status != 200 || len(list(t, got)) != 1 {
		t.Fatalf("the organiser reads the guest list: %d %s", got.Status, got.Body)
	}
	if r := e.call(t, minorOrg, "POST", "/events", e.eventBody(start, nil)); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("a minor organiser: %d %s", r.Status, r.Body)
	}

	// An adult organiser goes live, linked to the event; the stream's host is the organiser.
	lr := e.call(t, org, "POST", "/live", map[string]any{"title": "Runway Night Live", "event_id": id})
	live := lr.json(t)
	lh, _ := live["host"].(map[string]any)
	if lr.Status != 201 || lh["username"] != org.Username || lh["is_designer"] != false {
		t.Fatalf("organiser go live: %d %s", lr.Status, lr.Body)
	}
	asked := e.outbox(t, kafka.EventLiveRequested)
	if len(asked) != 1 || asked[0]["action"] != "create" || asked[0]["host_id"] != org.AccountID {
		t.Fatalf("live.requested: %v", asked)
	}
	if r := e.call(t, org, "POST", "/live", map[string]any{"title": "Second"}); r.Status != 409 || r.errCode(t) != "live_already_active" {
		t.Fatalf("one open stream: %d %s", r.Status, r.Body)
	}
	if got := e.call(t, fan, "GET", "/events/"+id, nil).json(t); got["live"] == nil {
		t.Fatalf("the event carries its stream: %v", got)
	}
	if r := e.call(t, other, "POST", "/live", map[string]any{"title": "Not mine", "event_id": id}); r.Status != 422 {
		t.Fatalf("another organiser's event: %d %s", r.Status, r.Body)
	}
	// An organiser under 18 never goes live, and a plain account is not a host.
	if r := e.call(t, minorOrg, "POST", "/live", map[string]any{"title": "Nope"}); r.Status != 403 || r.errCode(t) != "forbidden" || r.detail(t, "reason") != "age_band" {
		t.Fatalf("under-18 organiser go live: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, shopper, "POST", "/live", map[string]any{"title": "Nope"}); r.Status != 403 || r.detail(t, "reason") != "host_required" {
		t.Fatalf("plain account go live: %d %s", r.Status, r.Body)
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE organiser_id = $1`, minorOrg.AccountID); n != 0 {
		t.Fatalf("a refused organiser left %d streams", n)
	}
	// The stream ends and the organiser's open-stream slot frees.
	e.channelReady(t, live["id"].(string), live["id"].(string)+":create", "key-"+live["id"].(string)[:8]+"-0123456789")
	e.state(t, "", map[string]any{"stream_id": live["id"], "state": "ingest_connected"})
	if r := e.call(t, org, "POST", "/live/"+live["id"].(string)+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "POST", "/live/"+live["id"].(string)+"/end", nil); r.Status != 200 {
		t.Fatalf("end: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "POST", "/live/"+live["id"].(string)+"/replay", nil); r.Status != 409 {
		t.Fatalf("an organiser's stream has no replay post: %d %s", r.Status, r.Body)
	}
	// Cancel notifies the guest.
	if r := e.call(t, org, "PATCH", "/events/"+id, map[string]any{"status": "cancelled"}); r.Status != 200 {
		t.Fatalf("cancel: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, fan, "event_reminder"); len(n) != 2 || !contains(n[1], "was cancelled") || !contains(n[0], "is live now") {
		t.Fatalf("cancel notice: %v", n)
	}
}

// ticketBank is Paystack as ticket checkout sees it: a hosted page, and a verify answer the test sets.
type ticketBank struct {
	*providerStub
	status map[string]string
	amount map[string]int64
}

func newTicketBank(e *socialEnv) *ticketBank {
	b := &ticketBank{providerStub: newProviderStub(), status: map[string]string{}, amount: map[string]int64{}}
	b.verify = func(r *http.Request) (*http.Response, error) {
		ref := path.Base(r.URL.Path)
		st, ok := b.status[ref]
		if !ok {
			return respond(r, 404, `{"status":false}`)
		}
		return respond(r, 200, fmt.Sprintf(`{"status":true,"data":{"id":7001,"status":%q,"reference":%q,"amount":%d,"currency":"NGN","domain":"test"}}`, st, ref, b.amount[ref]))
	}
	e.s.PaystackHTTPClient = &http.Client{Transport: b}
	e.s.PaystackBaseURL = "https://api.paystack.test"
	return b
}

func TestTicketTiersCheckoutAndSales(t *testing.T) {
	e := socialSetup(t)
	bank := newTicketBank(e)
	start := e.clock.now().Add(72 * time.Hour)
	org := e.organiser(t, "host", true)
	other := e.organiser(t, "other", true)
	buyer := e.shopper(t, "buyer")
	buyer2 := e.shopper(t, "buyer2")
	draft := e.newEvent(t, org, start, nil)
	id := e.publishedEvent(t, org, start, nil)
	tiers := "/events/" + id + "/ticket-tiers"

	// Tiers: the host only writes them; anyone reads a published event's.
	body := func(m map[string]any) map[string]any {
		b := map[string]any{"name": "General", "price_minor": 0, "currency": "NGN", "quantity": 4}
		for k, v := range m {
			b[k] = v
		}
		return b
	}
	if r := e.call(t, other, "POST", tiers, body(nil)); r.Status != 404 {
		t.Fatalf("another organiser adds a tier: %d", r.Status)
	}
	if r := e.call(t, buyer, "POST", tiers, body(nil)); r.Status != 404 {
		t.Fatalf("a fan adds a tier: %d", r.Status)
	}
	for name, b := range map[string]map[string]any{
		"no name": body(map[string]any{"name": " "}), "negative price": body(map[string]any{"price_minor": -1}),
		"unknown currency": body(map[string]any{"currency": "ZZZ"}), "no seats": body(map[string]any{"quantity": 0}),
	} {
		if r := e.call(t, org, "POST", tiers, b); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, org, "POST", tiers, map[string]any{"name": "Only a name"}); r.Status != 422 {
		t.Fatalf("missing fields: %d", r.Status)
	}
	free := e.call(t, org, "POST", tiers, body(nil))
	freeID := free.json(t)["id"].(string)
	if free.Status != 201 || free.json(t)["remaining"] != float64(4) || free.json(t)["sold"] != float64(0) || free.json(t)["event_id"] != id {
		t.Fatalf("free tier: %d %s", free.Status, free.Body)
	}
	vip := e.call(t, org, "POST", tiers, body(map[string]any{"name": "VIP", "price_minor": 2500000, "quantity": 2}))
	vipID := vip.json(t)["id"].(string)
	if vip.Status != 201 {
		t.Fatalf("vip tier: %d %s", vip.Status, vip.Body)
	}
	if r := e.call(t, nil, "GET", tiers, nil); r.Status != 200 || len(list(t, r)) != 2 {
		t.Fatalf("anonymous tier list: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer, "GET", "/events/"+draft+"/ticket-tiers", nil); r.Status != 404 {
		t.Fatalf("a draft's tiers: %d", r.Status)
	}
	ev := e.call(t, buyer, "GET", "/events/"+id, nil).json(t)
	if tk, _ := ev["ticketing"].(map[string]any); tk["from_minor"] != float64(0) || tk["currency"] != "NGN" || tk["sold_out"] != false || tk["has_tiers"] != true {
		t.Fatalf("event ticketing: %v", ev["ticketing"])
	}

	// A free tier pays at once and issues tickets.
	checkout := "/events/" + id + "/tickets/checkout"
	if r := e.call(t, nil, "POST", checkout, map[string]any{"tier_id": freeID, "quantity": 1}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	for name, b := range map[string]map[string]any{"zero": {"tier_id": freeID, "quantity": 0}, "seven": {"tier_id": freeID, "quantity": 7}, "no tier": {"quantity": 1},
		"foreign tier": {"tier_id": "00000000-0000-4000-8000-000000000000", "quantity": 1}} {
		if r := e.call(t, buyer, "POST", checkout, b); r.Status != 422 && r.Status != 404 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, buyer, "POST", "/events/"+draft+"/tickets/checkout", map[string]any{"tier_id": freeID, "quantity": 1}); r.Status != 404 {
		t.Fatalf("a draft sells nothing: %d", r.Status)
	}
	fr := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": freeID, "quantity": 2}, "Idempotency-Key", "free-1")
	fj := fr.json(t)
	order := fj["order"].(map[string]any)
	if fr.Status != 201 || order["status"] != "paid" || order["quantity"] != float64(2) || order["amount_minor"] != float64(0) ||
		fj["checkout"].(map[string]any)["provider"] != "free" || len(fj["tickets"].([]any)) != 2 || order["tier"].(map[string]any)["remaining"] != float64(2) {
		t.Fatalf("free checkout: %d %s", fr.Status, fr.Body)
	}
	if again := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": freeID, "quantity": 2}, "Idempotency-Key", "free-1"); again.json(t)["order"].(map[string]any)["id"] != order["id"] {
		t.Fatalf("an Idempotency-Key replay made another order: %s", again.Body)
	}
	if n := e.count(t, `SELECT sold FROM event_ticket_tier WHERE id = $1`, freeID); n != 2 {
		t.Fatalf("a replay reserved seats twice: sold %d", n)
	}
	if n := e.count(t, `SELECT going_count FROM event WHERE id = $1`, id); n != 1 {
		t.Fatalf("a ticket holder counts as going once: %d", n)
	}
	if n := e.notes(t, buyer, "ticket_paid"); len(n) != 1 || !contains(n[0], "Aso Oke Runway") {
		t.Fatalf("ticket notice: %v", n)
	}

	// A paid tier opens a hosted test checkout and settles on verify-payment.
	pr := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": vipID, "quantity": 1})
	pj := pr.json(t)
	porder, pco := pj["order"].(map[string]any), pj["checkout"].(map[string]any)
	if pr.Status != 201 || porder["status"] != "pending" || porder["amount_minor"] != float64(2500000) ||
		pco["provider"] != "paystack" || !strings.HasPrefix(pco["url"].(string), "https://checkout.paystack.test/") || len(pj["tickets"].([]any)) != 0 {
		t.Fatalf("paid checkout: %d %s", pr.Status, pr.Body)
	}
	ref := porder["reference"].(string)
	bank.amount[ref] = 2500000
	verify := "/ticket-orders/" + porder["id"].(string) + "/verify-payment"
	if r := e.call(t, buyer2, "POST", verify, nil); r.Status != 404 {
		t.Fatalf("another buyer verifies: %d", r.Status)
	}
	bank.status[ref] = "abandoned"
	if r := e.call(t, buyer, "POST", verify, map[string]any{"reference": ref}); r.Status != 200 || r.json(t)["order"].(map[string]any)["status"] != "pending" || len(r.json(t)["tickets"].([]any)) != 0 {
		t.Fatalf("verify while unpaid: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer, "POST", verify, map[string]any{"reference": "tkt_other"}); r.Status != 409 {
		t.Fatalf("wrong reference: %d %s", r.Status, r.Body)
	}
	bank.amount[ref] = 100
	bank.status[ref] = "success"
	if r := e.call(t, buyer, "POST", verify, nil); r.Status != 409 || r.errCode(t) != "payment_amount_mismatch" {
		t.Fatalf("a charge for another amount: %d %s", r.Status, r.Body)
	}
	bank.amount[ref] = 2500000
	vr := e.call(t, buyer, "POST", verify, nil)
	if vr.Status != 200 || vr.json(t)["order"].(map[string]any)["status"] != "paid" || len(vr.json(t)["tickets"].([]any)) != 1 {
		t.Fatalf("verify after payment: %d %s", vr.Status, vr.Body)
	}
	if again := e.call(t, buyer, "POST", verify, nil); again.Status != 200 || len(again.json(t)["tickets"].([]any)) != 1 || e.count(t, `SELECT count(*) FROM ticket WHERE order_id = $1`, porder["id"]) != 1 {
		t.Fatalf("verify twice: %d %s", again.Status, again.Body)
	}
	mine := e.call(t, buyer, "GET", "/me/tickets", nil)
	if mine.Status != 200 || len(list(t, mine)) != 3 || list(t, mine)[0]["event"].(map[string]any)["id"] != id {
		t.Fatalf("my tickets: %d %s", mine.Status, mine.Body)
	}
	if r := e.call(t, buyer2, "GET", "/me/tickets", nil); len(list(t, r)) != 0 {
		t.Fatalf("someone else's tickets: %s", r.Body)
	}

	// Oversell is refused; an unpaid hold is released after half an hour.
	hold := e.call(t, buyer2, "POST", checkout, map[string]any{"tier_id": vipID, "quantity": 2})
	if hold.Status != 409 || hold.errCode(t) != "sold_out" {
		t.Fatalf("oversell: %d %s", hold.Status, hold.Body)
	}
	one := e.call(t, buyer2, "POST", checkout, map[string]any{"tier_id": vipID, "quantity": 1})
	if one.Status != 201 {
		t.Fatalf("last seat: %d %s", one.Status, one.Body)
	}
	if r := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": vipID, "quantity": 1}); r.Status != 409 || r.errCode(t) != "sold_out" {
		t.Fatalf("sold out: %d %s", r.Status, r.Body)
	}
	if tk := e.call(t, buyer, "GET", "/events/"+id, nil).json(t)["ticketing"].(map[string]any); tk["sold_out"] != false {
		t.Fatalf("the free tier still has seats: %v", tk)
	}
	e.clock.advance(31 * time.Minute)
	if r := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": vipID, "quantity": 1}); r.Status != 201 {
		t.Fatalf("an expired hold frees its seat: %d %s", r.Status, r.Body)
	}

	// Sales are the host's; the tier is locked once sold.
	if r := e.call(t, buyer, "GET", "/events/"+id+"/sales", nil); r.Status != 404 {
		t.Fatalf("a buyer reads sales: %d", r.Status)
	}
	sales := e.call(t, org, "GET", "/events/"+id+"/sales", nil).json(t)
	if sales["sold"] != float64(3) || sales["gross_minor"] != float64(2500000) || sales["currency"] != "NGN" || len(sales["by_tier"].([]any)) != 2 {
		t.Fatalf("sales: %v", sales)
	}
	if r := e.call(t, org, "PATCH", "/ticket-tiers/"+vipID, map[string]any{"price_minor": 1}); r.Status != 409 || r.errCode(t) != "tier_sold" {
		t.Fatalf("price after a sale: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "PATCH", "/ticket-tiers/"+vipID, map[string]any{"quantity": 0}); r.Status != 422 {
		t.Fatalf("quantity zero: %d", r.Status)
	}
	if r := e.call(t, org, "PATCH", "/ticket-tiers/"+freeID, map[string]any{"name": "Standing", "quantity": 10}); r.Status != 200 || r.json(t)["name"] != "Standing" || r.json(t)["remaining"] != float64(8) {
		t.Fatalf("rename and enlarge: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "DELETE", "/ticket-tiers/"+freeID, nil); r.Status != 409 {
		t.Fatalf("delete a sold tier: %d", r.Status)
	}
	spare := e.call(t, org, "POST", tiers, body(map[string]any{"name": "Spare"})).json(t)["id"].(string)
	if r := e.call(t, other, "DELETE", "/ticket-tiers/"+spare, nil); r.Status != 404 {
		t.Fatalf("another organiser deletes a tier: %d", r.Status)
	}
	if r := e.call(t, org, "DELETE", "/ticket-tiers/"+spare, nil); r.Status != 204 {
		t.Fatalf("delete an unsold tier: %d", r.Status)
	}

	// A cancelled event stops selling.
	if r := e.call(t, org, "PATCH", "/events/"+id, map[string]any{"status": "cancelled"}); r.Status != 200 {
		t.Fatalf("cancel: %d", r.Status)
	}
	if r := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": freeID, "quantity": 1}); r.Status != 409 || r.errCode(t) != "event_cancelled" {
		t.Fatalf("a cancelled event: %d %s", r.Status, r.Body)
	}
}

func TestEventInvitesAndLineup(t *testing.T) {
	e := socialSetup(t)
	start := e.clock.now().Add(72 * time.Hour)
	org := e.organiser(t, "host", true)
	d1 := e.designer(t, "dolapo", true)
	d2 := e.designer(t, "eniola", true)
	foe := e.designer(t, "foe", true)
	minor := e.designer(t, "minor", false)
	fan := e.shopper(t, "fan")
	e.block(t, org, foe)
	draft := e.newEvent(t, org, start, nil)
	id := e.publishedEvent(t, org, start, nil)
	invites := "/events/" + id + "/invites"

	if r := e.call(t, org, "POST", "/events/"+draft+"/invites", map[string]any{"username": d1.Username}); r.Status != 409 || r.errCode(t) != "event_not_published" {
		t.Fatalf("a draft invites nobody: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, d1, "POST", invites, map[string]any{"username": d2.Username}); r.Status != 404 {
		t.Fatalf("a designer invites to another's event: %d", r.Status)
	}
	for name, b := range map[string]map[string]any{"a plain account": {"username": fan.Username}, "a blocked designer": {"username": foe.Username},
		"a minor": {"username": minor.Username}, "oneself": {"username": org.Username}, "nobody": {}, "an unknown name": {"username": "no.such.person"}} {
		if r := e.call(t, org, "POST", invites, b); r.Status != 422 {
			t.Fatalf("invite %s: %d %s", name, r.Status, r.Body)
		}
	}
	r := e.call(t, org, "POST", invites, map[string]any{"username": "@" + d1.Username, "message": "Walk with us"})
	inv := r.json(t)
	if r.Status != 201 || inv["state"] != "pending" || inv["message"] != "Walk with us" || inv["invitee"].(map[string]any)["username"] != d1.Username {
		t.Fatalf("invite: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, d1, "event_invite"); len(n) != 1 || !contains(n[0], "Aso Oke Runway") {
		t.Fatalf("invite notice: %v", n)
	}
	if r := e.call(t, org, "POST", invites, map[string]any{"designer_id": *d1.DesignerID}); r.Status != 409 || r.errCode(t) != "already_invited" {
		t.Fatalf("duplicate invite: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "POST", invites, map[string]any{"designer_id": *d2.DesignerID}); r.Status != 201 {
		t.Fatalf("invite by designer id: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "GET", invites, nil); r.Status != 200 || len(list(t, r)) != 2 {
		t.Fatalf("host invite list: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, d1, "GET", invites, nil); r.Status != 404 {
		t.Fatalf("an invitee reads the host's list: %d", r.Status)
	}

	mine := e.call(t, d1, "GET", "/me/event-invites?state=pending", nil)
	row := list(t, mine)[0]
	ev := row["event"].(map[string]any)
	if mine.Status != 200 || len(list(t, mine)) != 1 || row["id"] != inv["id"] || ev["id"] != id || ev["title"] != "Aso Oke Runway" || ev["host"].(map[string]any)["username"] != org.Username {
		t.Fatalf("my invites: %d %s", mine.Status, mine.Body)
	}
	if r := e.call(t, d1, "GET", "/me/event-invites?state=bogus", nil); r.Status != 422 {
		t.Fatalf("bad state: %d", r.Status)
	}
	if r := e.call(t, d2, "POST", "/event-invites/"+inv["id"].(string)+"/accept", nil); r.Status != 404 {
		t.Fatalf("someone else accepts: %d", r.Status)
	}
	if r := e.call(t, org, "POST", "/event-invites/"+inv["id"].(string)+"/accept", nil); r.Status != 404 {
		t.Fatalf("the host accepts for the invitee: %d", r.Status)
	}
	if got := e.call(t, d1, "GET", "/events/"+id, nil).json(t); got["my_invite"].(map[string]any)["state"] != "pending" || len(got["lineup"].([]any)) != 0 {
		t.Fatalf("before accepting: %v", got)
	}
	acc := e.call(t, d1, "POST", "/event-invites/"+inv["id"].(string)+"/accept", nil)
	if acc.Status != 200 || acc.json(t)["state"] != "accepted" {
		t.Fatalf("accept: %d %s", acc.Status, acc.Body)
	}
	if n := e.notes(t, org, "event_invite_reply"); len(n) != 1 || !contains(n[0], "accepted") {
		t.Fatalf("host notice: %v", n)
	}
	for _, who := range []*service.Principal{fan, d1, nil} {
		got := e.call(t, who, "GET", "/events/"+id, nil).json(t)
		lineup := got["lineup"].([]any)
		if len(lineup) != 1 || lineup[0].(map[string]any)["username"] != d1.Username {
			t.Fatalf("lineup: %v", got["lineup"])
		}
	}
	if got := e.call(t, d1, "GET", "/events/"+id, nil).json(t); got["my_invite"].(map[string]any)["state"] != "accepted" {
		t.Fatalf("my_invite: %v", got["my_invite"])
	}
	if r := e.call(t, fan, "GET", "/events/"+id, nil).json(t); r["my_invite"] != nil {
		t.Fatalf("a fan has no invite: %v", r["my_invite"])
	}
	if r := e.call(t, d1, "POST", "/event-invites/"+inv["id"].(string)+"/decline", nil); r.Status != 409 || r.errCode(t) != "invite_not_pending" {
		t.Fatalf("answer twice: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "DELETE", "/event-invites/"+inv["id"].(string), nil); r.Status != 409 {
		t.Fatalf("withdraw an accepted invite: %d", r.Status)
	}

	// The second designer declines; the host may invite again, then withdraw.
	second := list(t, e.call(t, d2, "GET", "/me/event-invites?state=pending", nil))[0]["id"].(string)
	if r := e.call(t, d2, "POST", "/event-invites/"+second+"/decline", nil); r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("decline: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, d2, "POST", "/event-invites/"+second+"/accept", nil); r.Status != 409 {
		t.Fatalf("accept after declining: %d", r.Status)
	}
	if r := e.call(t, org, "POST", invites, map[string]any{"username": d2.Username}); r.Status != 201 || r.json(t)["state"] != "pending" || r.json(t)["id"] != second {
		t.Fatalf("invite again: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, org, "DELETE", "/event-invites/"+second, nil); r.Status != 204 {
		t.Fatalf("withdraw: %d", r.Status)
	}
	if r := e.call(t, d2, "POST", "/event-invites/"+second+"/accept", nil); r.Status != 409 || r.errCode(t) != "invite_not_pending" {
		t.Fatalf("accept a withdrawn invite: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, d2, "GET", "/me/event-invites", nil); len(list(t, r)) != 0 {
		t.Fatalf("a withdrawn invite is not listed: %s", r.Body)
	}
	// A cancelled event takes no acceptance.
	e3 := e.publishedEvent(t, org, start, map[string]any{"title": "Second night"})
	third := e.call(t, org, "POST", "/events/"+e3+"/invites", map[string]any{"username": d2.Username}).json(t)["id"].(string)
	e.call(t, org, "PATCH", "/events/"+e3, map[string]any{"status": "cancelled"})
	if r := e.call(t, d2, "POST", "/event-invites/"+third+"/accept", nil); r.Status != 409 || r.errCode(t) != "event_cancelled" {
		t.Fatalf("accept for a cancelled event: %d %s", r.Status, r.Body)
	}
}

func TestEventsMineListsEveryStatusOfTheCallersEvents(t *testing.T) {
	e := socialSetup(t)
	start := e.clock.now().Add(72 * time.Hour)
	org := e.organiser(t, "mineorg", true)
	des := e.designer(t, "minedes", true)
	other := e.organiser(t, "otherorg", true)
	staff := e.shopper(t, "minestaff")
	e.makeStaff(t, staff)

	draft := e.newEvent(t, org, start, map[string]any{"title": "Draft night"})
	pub := e.publishedEvent(t, org, start.Add(24*time.Hour), map[string]any{"title": "Published night"})
	cancelled := e.publishedEvent(t, org, start.Add(48*time.Hour), map[string]any{"title": "Cancelled night"})
	e.call(t, org, "PATCH", "/events/"+cancelled, map[string]any{"status": "cancelled"})
	past := e.publishedEvent(t, org, start.Add(72*time.Hour), map[string]any{"title": "Past night"})
	e.exec(t, `UPDATE event SET starts_at = now() - interval '2 days', ends_at = now() - interval '1 day' WHERE id = $1`, past)
	hidden := e.publishedEvent(t, org, start.Add(96*time.Hour), map[string]any{"title": "Hidden night"})
	e.exec(t, `UPDATE event SET hidden_by_moderation = true WHERE id = $1`, hidden)
	theirs := e.publishedEvent(t, other, start, map[string]any{"title": "Someone else's"})
	desEvent := e.newEvent(t, des, start, map[string]any{"title": "Designer draft"})
	staffEvent := e.newEvent(t, staff, start, map[string]any{"title": "Staff draft"})

	ids := func(r reply) []string {
		var out []string
		for _, m := range list(t, r) {
			out = append(out, m["id"].(string))
		}
		return out
	}
	if r := e.call(t, nil, "GET", "/events?mine=1", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	got := ids(e.call(t, org, "GET", "/events?mine=1", nil))
	want := []string{cancelled, pub, draft, past}
	if len(got) != 4 || got[0] != cancelled || got[1] != pub || got[2] != draft || got[3] != past {
		t.Fatalf("organiser's own events, latest start first (want %v): %v", want, got)
	}
	for _, m := range list(t, e.call(t, org, "GET", "/events?mine=1", nil)) {
		if m["is_host"] != true {
			t.Fatalf("an event in my list says is_host: %v", m)
		}
	}
	if g := ids(e.call(t, org, "GET", "/events?mine=true", nil)); len(g) != 4 {
		t.Fatalf("mine=true: %v", g)
	}
	if g := ids(e.call(t, des, "GET", "/events?mine=1", nil)); len(g) != 1 || g[0] != desEvent {
		t.Fatalf("designer host: %v", g)
	}
	if g := ids(e.call(t, other, "GET", "/events?mine=1", nil)); len(g) != 1 || g[0] != theirs {
		t.Fatalf("another organiser: %v", g)
	}
	if g := ids(e.call(t, staff, "GET", "/events?mine=1", nil)); len(g) != 1 || g[0] != staffEvent {
		t.Fatalf("staff's own: %v", g)
	}
	if g := ids(e.call(t, e.shopper(t, "nobody"), "GET", "/events?mine=1", nil)); len(g) != 0 {
		t.Fatalf("a plain account owns nothing: %v", g)
	}
	// Hidden events show to staff who made them only.
	e.exec(t, `UPDATE event SET hidden_by_moderation = true WHERE id = $1`, staffEvent)
	if g := ids(e.call(t, staff, "GET", "/events?mine=1", nil)); len(g) != 1 {
		t.Fatalf("staff see their hidden event: %v", g)
	}
	if page := e.call(t, org, "GET", "/events?mine=1&limit=2", nil).json(t); len(page["items"].([]any)) != 2 || page["next_cursor"] == nil {
		t.Fatalf("paging: %v", page)
	}
}

// Paid tickets settle through the provider the order flow picks for their currency: Paystack for the
// naira, Stripe for the dollar; verify-payment and both signed webhooks settle them once.
func TestTicketCheckoutThroughPaystackAndStripe(t *testing.T) {
	e := socialSetup(t)
	bank := newTicketBank(e)
	e.s.StripeHTTPClient = &http.Client{Transport: bank}
	e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_live_tickets", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	e.s.Config.Ads.PaystackCurrencies = []string{"NGN"}
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	start := e.clock.now().Add(72 * time.Hour)
	org := e.organiser(t, "host", true)
	buyer, buyer2, buyer3 := e.shopper(t, "buyer"), e.shopper(t, "buyer2"), e.shopper(t, "buyer3")
	id := e.publishedEvent(t, org, start, nil)
	tier := func(name, cur string, price int64, qty int) string {
		r := e.call(t, org, "POST", "/events/"+id+"/ticket-tiers", map[string]any{"name": name, "price_minor": price, "currency": cur, "quantity": qty})
		if r.Status != 201 {
			t.Fatalf("tier %s: %d %s", name, r.Status, r.Body)
		}
		return r.json(t)["id"].(string)
	}
	naira, dollar := tier("Naira", "NGN", 100000, 3), tier("Dollar", "USD", 5000, 2)
	checkout := "/events/" + id + "/tickets/checkout"
	buy := func(who *service.Principal, tierID string) (map[string]any, map[string]any) {
		r := e.call(t, who, "POST", checkout, map[string]any{"tier_id": tierID, "quantity": 1})
		if r.Status != 201 {
			t.Fatalf("checkout: %d %s", r.Status, r.Body)
		}
		j := r.json(t)
		return j["order"].(map[string]any), j["checkout"].(map[string]any)
	}
	verify := func(who *service.Principal, order map[string]any) reply {
		return e.call(t, who, "POST", "/ticket-orders/"+order["id"].(string)+"/verify-payment", nil)
	}

	// Stripe: a hosted session, unpaid until the provider says so.
	o1, c1 := buy(buyer, dollar)
	if c1["provider"] != "stripe" || !strings.HasPrefix(c1["url"].(string), "https://checkout.stripe.test/cs_test_tkt_") || o1["amount_minor"] != float64(5000) || o1["currency"] != "USD" {
		t.Fatalf("stripe checkout: %v %v", o1, c1)
	}
	if _, has := c1["test_mode"]; has {
		t.Fatalf("no test_mode field: %v", c1)
	}
	if r := verify(buyer, o1); r.Status != 200 || r.json(t)["order"].(map[string]any)["status"] != "pending" || len(r.json(t)["tickets"].([]any)) != 0 {
		t.Fatalf("stripe verify unpaid: %d %s", r.Status, r.Body)
	}
	bank.pay(o1["reference"].(string))
	if r := verify(buyer, o1); r.Status != 200 || r.json(t)["order"].(map[string]any)["status"] != "paid" || len(r.json(t)["tickets"].([]any)) != 1 {
		t.Fatalf("stripe verify paid: %d %s", r.Status, r.Body)
	}
	if r := verify(buyer, o1); r.Status != 200 || len(r.json(t)["tickets"].([]any)) != 1 || e.count(t, `SELECT count(*) FROM ticket WHERE order_id = $1`, o1["id"]) != 1 {
		t.Fatalf("verify twice: %d %s", r.Status, r.Body)
	}

	// A charge for another amount settles nothing; the seat stays held, so the tier is full for others.
	o2, _ := buy(buyer2, dollar)
	bank.mu.Lock()
	bank.sessions["cs_test_"+o2["reference"].(string)].Amount = 1
	bank.mu.Unlock()
	bank.pay(o2["reference"].(string))
	if r := verify(buyer2, o2); r.Status != 409 || r.errCode(t) != "payment_amount_mismatch" {
		t.Fatalf("stripe amount mismatch: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer3, "POST", checkout, map[string]any{"tier_id": dollar, "quantity": 1}); r.Status != 409 || r.errCode(t) != "sold_out" {
		t.Fatalf("oversell: %d %s", r.Status, r.Body)
	}
	// The signed Stripe webhook carries the true amount and settles the held order.
	event := fmt.Sprintf(`{"id":"evt_t1","type":"checkout.session.completed","data":{"object":{"id":"cs_test_%s","status":"complete","payment_status":"paid","amount_total":5000,"currency":"usd","client_reference_id":%q,"livemode":true}}}`,
		o2["reference"], o2["reference"])
	if err := e.s.ReceiveStripeWebhook(context.Background(), []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if err := e.s.ReceiveStripeWebhook(context.Background(), []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if e.count(t, `SELECT count(*) FROM ticket WHERE order_id = $1`, o2["id"]) != 1 || e.text(t, `SELECT status FROM ticket_order WHERE id = $1`, o2["id"]) != "paid" {
		t.Fatalf("stripe webhook did not settle once")
	}
	if n := len(e.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("a ticket charge reached commerce: %d", n)
	}

	// Paystack: a hosted page, verify-payment, and a signed webhook.
	p1, pc1 := buy(buyer, naira)
	if pc1["provider"] != "paystack" || !strings.HasPrefix(pc1["url"].(string), "https://checkout.paystack.test/tkt_") || p1["amount_minor"] != float64(100000) {
		t.Fatalf("paystack checkout: %v %v", p1, pc1)
	}
	ref := p1["reference"].(string)
	bank.amount[ref], bank.status[ref] = 100000, "success"
	if r := verify(buyer, p1); r.Status != 200 || r.json(t)["order"].(map[string]any)["status"] != "paid" || len(r.json(t)["tickets"].([]any)) != 1 {
		t.Fatalf("paystack verify: %d %s", r.Status, r.Body)
	}
	p2, _ := buy(buyer2, naira)
	// The webhook settles only on what Paystack answers for the reference.
	bank.amount[p2["reference"].(string)], bank.status[p2["reference"].(string)] = 100000, "success"
	body := fmt.Sprintf(`{"event":"charge.success","data":{"id":9001,"reference":%q,"amount":100000,"currency":"NGN","status":"success"}}`, p2["reference"])
	mac := hmac.New(sha512.New, []byte(e.s.Config.Paystack.SecretKey))
	mac.Write([]byte(body))
	if err := e.s.ReceiveWebhook(context.Background(), []byte(body), hex.EncodeToString(mac.Sum(nil))); err != nil {
		t.Fatal(err)
	}
	if r := verify(buyer2, p2); r.Status != 200 || r.json(t)["order"].(map[string]any)["status"] != "paid" || len(r.json(t)["tickets"].([]any)) != 1 {
		t.Fatalf("paystack webhook settled: %d %s", r.Status, r.Body)
	}
	// A Paystack charge for another amount is refused.
	p3, _ := buy(buyer3, naira)
	bank.amount[p3["reference"].(string)], bank.status[p3["reference"].(string)] = 5, "success"
	if r := verify(buyer3, p3); r.Status != 409 || r.errCode(t) != "payment_amount_mismatch" {
		t.Fatalf("paystack amount mismatch: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer, "POST", checkout, map[string]any{"tier_id": naira, "quantity": 1}); r.Status != 409 || r.errCode(t) != "sold_out" {
		t.Fatalf("naira oversell: %d %s", r.Status, r.Body)
	}
	if sales := e.call(t, org, "GET", "/events/"+id+"/sales", nil).json(t); sales["sold"] != float64(4) {
		t.Fatalf("sales: %v", sales)
	}
}
