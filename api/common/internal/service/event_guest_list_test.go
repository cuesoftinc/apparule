package service_test

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestEventGuestListIsOffByDefaultAndTheHostSetsIt(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := e.clock.now().Add(48 * time.Hour)

	id := e.newEvent(t, host, start, nil)
	if m := e.call(t, host, "GET", "/events/"+id, nil).json(t); m["guest_list_visible"] != false || m["can_see_guest_list"] != true {
		t.Fatalf("a new event hides its guest list and the host can read it: %v", m)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"guest_list_visible": true}); r.Status != 200 || r.json(t)["guest_list_visible"] != true {
		t.Fatalf("turn it on: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"title": "Renamed"}); r.json(t)["guest_list_visible"] != true {
		t.Fatalf("a change that leaves it out keeps it: %s", r.Body)
	}
	on := e.newEvent(t, host, start, map[string]any{"guest_list_visible": true})
	if m := e.call(t, host, "GET", "/events/"+on, nil).json(t); m["guest_list_visible"] != true {
		t.Fatalf("created on: %v", m)
	}
}

func TestEventCountryMustBeACountry(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := e.clock.now().Add(48 * time.Hour)
	venue := func(country string) map[string]any {
		return map[string]any{"venue": map[string]any{"name": "Hall", "city": "Accra", "country": country}}
	}
	for _, country := range []string{"GH", "Ghana"} {
		if r := e.call(t, host, "POST", "/events", e.eventBody(start, venue(country))); r.Status != http.StatusCreated {
			t.Fatalf("country %q: %d %s", country, r.Status, r.Body)
		}
	}
	for _, country := range []string{"Atlantis", "ZZ", "12"} {
		if r := e.call(t, host, "POST", "/events", e.eventBody(start, venue(country))); r.Status != 422 || r.errCode(t) != "validation_failed" {
			t.Fatalf("country %q: %d %s", country, r.Status, r.Body)
		}
	}
	id := e.newEvent(t, host, start, nil)
	if r := e.call(t, host, "PATCH", "/events/"+id, venue("Atlantis")); r.Status != 422 {
		t.Fatalf("an edit to a made-up country: %d %s", r.Status, r.Body)
	}
}

func TestGuestListReadsForHoldersRespectsPrivacyAndLeaksNothing(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := e.clock.now().Add(48 * time.Hour)
	id := e.publishedEvent(t, host, start, nil)
	path := "/events/" + id + "/attendees"

	adult := func(name string) *service.Principal {
		p := e.shopper(t, name)
		e.band(t, p, "18_plus")
		return e.refresh(t, p)
	}
	ada, bim, cara, teen, stranger, buyer := adult("ada"), adult("bim"), adult("cara"), e.shopper(t, "teen"), adult("stranger"), adult("buyer")
	e.band(t, teen, "13_17")
	e.exec(t, `UPDATE account SET parent_consent_state = 'approved' WHERE id = $1`, teen.AccountID)
	e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state) VALUES ($1, $2, 'going')`, id, teen.AccountID)
	for _, p := range []*service.Principal{ada, bim, cara} {
		if r := e.call(t, p, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"}); r.Status != 200 {
			t.Fatalf("rsvp: %d %s", r.Status, r.Body)
		}
	}
	// buyer holds a ticket and no RSVP.
	e.exec(t, `INSERT INTO event_ticket_tier (id, event_id, name, price_minor, currency, quantity) VALUES ('11111111-1111-1111-1111-111111111111', $1, 'GA', 0, 'NGN', 5)`, id)
	e.exec(t, `INSERT INTO ticket_order (id, event_id, tier_id, buyer_id, quantity, amount_minor, currency, status, reference, provider)
		VALUES ('22222222-2222-2222-2222-222222222222', $1, '11111111-1111-1111-1111-111111111111', $2, 1, 0, 'NGN', 'paid', 'ref-guest-list', 'free')`, id, buyer.AccountID)
	e.exec(t, `INSERT INTO ticket (order_id, event_id, buyer_id, code) VALUES ('22222222-2222-2222-2222-222222222222', $1, $2, 'CODE-GL-1')`, id, buyer.AccountID)

	if r := e.call(t, ada, "GET", path, nil); r.Status != 404 {
		t.Fatalf("with the list off a guest reads nothing: %d", r.Status)
	}
	e.call(t, host, "PATCH", "/events/"+id, map[string]any{"guest_list_visible": true})
	if m := e.call(t, ada, "GET", "/events/"+id, nil).json(t); m["can_see_guest_list"] != true {
		t.Fatalf("a holder can see the list: %v", m)
	}
	if m := e.call(t, stranger, "GET", "/events/"+id, nil).json(t); m["can_see_guest_list"] != false || m["guest_list_visible"] != true {
		t.Fatalf("someone with no RSVP or ticket cannot: %v", m)
	}
	if r := e.call(t, stranger, "GET", path, nil); r.Status != 404 {
		t.Fatalf("a stranger reads the list: %d", r.Status)
	}
	if r := e.call(t, buyer, "GET", path, nil); r.Status != 200 {
		t.Fatalf("a ticket holder with no RSVP reads it: %d %s", r.Status, r.Body)
	}

	if r := e.call(t, bim, "PATCH", "/me", map[string]any{"privacy_prefs": map[string]bool{"appear_on_guest_lists": false}}); r.Status != 200 {
		t.Fatalf("hide: %d %s", r.Status, r.Body)
	}
	if m := e.call(t, ada, "GET", "/me", nil).json(t); m["privacy_prefs"].(map[string]any)["appear_on_guest_lists"] != true {
		t.Fatalf("on by default: %v", m["privacy_prefs"])
	}
	r := e.call(t, ada, "GET", path, nil)
	names := map[string]bool{}
	for _, a := range list(t, r) {
		acct := a["account"].(map[string]any)
		names[acct["username"].(string)] = true
		for _, leaked := range []string{"email", "phone", "city", "followed"} {
			if _, has := a[leaked]; has && a[leaked] != false && a[leaked] != "" {
				t.Fatalf("the list carries %s: %v", leaked, a)
			}
			if _, has := acct[leaked]; has {
				t.Fatalf("the person carries %s: %v", leaked, acct)
			}
		}
	}
	if strings.Contains(string(r.Body), "@example.com") {
		t.Fatalf("an email reached the list: %s", r.Body)
	}
	if !names[ada.Username] || !names[cara.Username] || names[bim.Username] || names[teen.Username] || len(names) != 2 {
		t.Fatalf("those who hid themselves and minors are left out: %v", names)
	}
	if hostView := list(t, e.call(t, host, "GET", path, nil)); len(hostView) != 4 {
		t.Fatalf("the host still reads every RSVP: %d", len(hostView))
	}
	if r := e.call(t, bim, "PATCH", "/me", map[string]any{"privacy_prefs": map[string]bool{"appear_on_guest_lists": true}}); r.Status != 200 {
		t.Fatalf("show again: %d", r.Status)
	}
	if got := list(t, e.call(t, ada, "GET", path, nil)); len(got) != 3 {
		t.Fatalf("turning it back on shows them again: %d", len(got))
	}
}
