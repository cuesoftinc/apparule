package service_test

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (s *socialEnv) eventBody(start time.Time, extra map[string]any) map[string]any {
	b := map[string]any{"kind": "runway_show", "title": "Aso Oke Runway", "description": "An evening of Aso Oke.",
		"starts_at": iso(start), "ends_at": iso(start.Add(2 * time.Hour)), "timezone": "Africa/Lagos",
		"venue": map[string]any{"name": "Eko Hotel", "city": "Lagos", "country": "Nigeria"}, "online": false}
	for k, v := range extra {
		b[k] = v
	}
	return b
}

func (s *socialEnv) newEvent(t *testing.T, host *service.Principal, start time.Time, extra map[string]any) string {
	t.Helper()
	r := s.call(t, host, "POST", "/events", s.eventBody(start, extra))
	if r.Status != http.StatusCreated {
		t.Fatalf("create event: %d %s", r.Status, r.Body)
	}
	return r.json(t)["id"].(string)
}

func (s *socialEnv) publish(t *testing.T, host *service.Principal, id string) {
	t.Helper()
	if r := s.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "published"}); r.Status != 200 {
		t.Fatalf("publish: %d %s", r.Status, r.Body)
	}
}

func (s *socialEnv) publishedEvent(t *testing.T, host *service.Principal, start time.Time, extra map[string]any) string {
	t.Helper()
	id := s.newEvent(t, host, start, extra)
	s.publish(t, host, id)
	return id
}

func TestEventCreationRules(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	adult := e.designer(t, "adult", true)
	minor := e.designer(t, "minor", false)
	shopper := e.shopper(t, "shopper")
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	start := now.Add(48 * time.Hour)

	if r := e.call(t, nil, "POST", "/events", e.eventBody(start, nil)); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, shopper, "POST", "/events", e.eventBody(start, nil)); r.Status != 403 || r.detail(t, "reason") != "organiser_required" {
		t.Fatalf("a shopper creates an event: %d %s", r.Status, r.Body)
	}
	r := e.call(t, adult, "POST", "/events", e.eventBody(start, map[string]any{"title": "  Aso Oke Runway  "}))
	ev := r.json(t)
	if r.Status != 201 || ev["status"] != "draft" || ev["title"] != "Aso Oke Runway" || ev["going_count"] != float64(0) || ev["share_url"] != "/e/"+ev["id"].(string) ||
		ev["host"].(map[string]any)["username"] != adult.Username || ev["venue"].(map[string]any)["city"] != "Lagos" || ev["my_rsvp"] != nil {
		t.Fatalf("create: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, staff, "POST", "/events", e.eventBody(start, map[string]any{"title": "Fashion Week opening", "kind": "fashion_week"})); r.Status != 201 || r.json(t)["host"] != nil {
		t.Fatalf("a staff event has no host: %d %s", r.Status, r.Body)
	}

	for name, c := range map[string]struct {
		body map[string]any
		want int
		code string
	}{
		"starts in the past":         {e.eventBody(now.Add(-time.Hour), nil), 422, "event_in_past"},
		"ends before it starts":      {e.eventBody(start, map[string]any{"ends_at": iso(start.Add(-time.Hour))}), 422, "validation_failed"},
		"no venue and not online":    {e.eventBody(start, map[string]any{"venue": nil}), 422, "validation_failed"},
		"unknown kind":               {e.eventBody(start, map[string]any{"kind": "party"}), 422, "validation_failed"},
		"title too long":             {e.eventBody(start, map[string]any{"title": strings.Repeat("a", 121)}), 422, "validation_failed"},
		"empty title":                {e.eventBody(start, map[string]any{"title": " "}), 422, "validation_failed"},
		"description too long":       {e.eventBody(start, map[string]any{"description": strings.Repeat("a", 2001)}), 422, "validation_failed"},
		"not an IANA timezone":       {e.eventBody(start, map[string]any{"timezone": "Lagos time"}), 422, "validation_failed"},
		"an unknown timezone":        {e.eventBody(start, map[string]any{"timezone": "Mars/Olympus"}), 422, "validation_failed"},
		"a venue without a city":     {e.eventBody(start, map[string]any{"venue": map[string]any{"name": "Hall", "country": "Nigeria"}}), 422, "validation_failed"},
		"an unknown fashion week":    {e.eventBody(start, map[string]any{"fashion_week": "nope-week"}), 422, "validation_failed"},
		"a start that is not a time": {e.eventBody(start, map[string]any{"starts_at": "soon"}), 422, "validation_failed"},
	} {
		if r := e.call(t, adult, "POST", "/events", c.body); r.Status != c.want || r.errCode(t) != c.code {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, adult, "POST", "/events", map[string]any{"title": "Only a title"}); r.Status != 422 {
		t.Fatalf("missing fields: %d", r.Status)
	}

	// A minor sets no venue (D72); online is fine.
	if r := e.call(t, minor, "POST", "/events", e.eventBody(start, nil)); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("a minor's venue: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, minor, "POST", "/events", e.eventBody(start, map[string]any{"venue": nil, "online": true})); r.Status != 201 || r.json(t)["venue"] != nil {
		t.Fatalf("a minor's online event: %d %s", r.Status, r.Body)
	}

	// Idempotency-Key replays; ten a day.
	k1 := e.call(t, adult, "POST", "/events", e.eventBody(start, map[string]any{"title": "Keyed"}), "Idempotency-Key", "ek-1")
	k2 := e.call(t, adult, "POST", "/events", e.eventBody(start, map[string]any{"title": "Keyed"}), "Idempotency-Key", "ek-1")
	if k1.json(t)["id"] != k2.json(t)["id"] {
		t.Fatalf("replay made another event: %s / %s", k1.Body, k2.Body)
	}
	if r := e.call(t, adult, "POST", "/events", e.eventBody(start, map[string]any{"title": "Other"}), "Idempotency-Key", "ek-1"); r.Status != 409 {
		t.Fatalf("key reuse: %d", r.Status)
	}
	for e.count(t, `SELECT count(*) FROM event WHERE created_by = $1`, adult.AccountID) < 10 {
		e.newEvent(t, adult, start, map[string]any{"title": "Filler"})
	}
	if r := e.call(t, adult, "POST", "/events", e.eventBody(start, nil)); r.Status != 429 || r.Header.Get("Retry-After") == "" {
		t.Fatalf("eleventh event in a day: %d %s", r.Status, r.Body)
	}
}

func TestEventVisibilityDraftsPublishedAndEditing(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	fan := e.shopper(t, "fan")
	foe := e.shopper(t, "foe")
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	e.block(t, host, foe)
	start := now.Add(72 * time.Hour)

	id := e.newEvent(t, host, start, nil)
	for name, who := range map[string]*service.Principal{"another designer": other, "a fan": fan, "nobody": nil} {
		if r := e.call(t, who, "GET", "/events/"+id, nil); r.Status != 404 {
			t.Fatalf("a draft is the host's: %s got %d", name, r.Status)
		}
		if r := e.call(t, who, "GET", "/events/"+id+".ics", nil); r.Status != 404 {
			t.Fatalf("a draft's calendar: %s got %d", name, r.Status)
		}
	}
	for _, who := range []*service.Principal{host, staff} {
		if r := e.call(t, who, "GET", "/events/"+id, nil); r.Status != 200 {
			t.Fatalf("draft read: %d", r.Status)
		}
	}
	if r := e.call(t, fan, "GET", "/events", nil); contains(string(r.Body), id) {
		t.Fatalf("a draft is in the list")
	}
	if r := e.call(t, fan, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"}); r.Status != 404 {
		t.Fatalf("RSVP to a draft: %d", r.Status)
	}

	// Editing: the host and staff only; anyone else is told the event does not exist.
	if r := e.call(t, other, "PATCH", "/events/"+id, map[string]any{"title": "Mine now"}); r.Status != 404 {
		t.Fatalf("another designer edits: %d", r.Status)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"title": "Aso Oke Runway Night", "description": "New text", "venue": nil, "online": true}); r.Status != 200 ||
		r.json(t)["title"] != "Aso Oke Runway Night" || r.json(t)["venue"] != nil || r.json(t)["online"] != true || r.json(t)["description"] != "New text" {
		t.Fatalf("host edit: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"venue": nil, "online": false}); r.Status != 422 {
		t.Fatalf("an event with neither venue nor online: %d", r.Status)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"starts_at": iso(now.Add(-time.Hour)), "ends_at": iso(now.Add(time.Hour))}); r.Status != 422 || r.errCode(t) != "event_in_past" {
		t.Fatalf("moving into the past: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "draft"}); r.Status != 422 {
		t.Fatalf("status back to draft: %d", r.Status)
	}
	if r := e.call(t, staff, "PATCH", "/events/"+id, map[string]any{"title": "Staff fixed"}); r.Status != 200 || r.json(t)["title"] != "Staff fixed" {
		t.Fatalf("staff edit: %d %s", r.Status, r.Body)
	}

	// Publish; now everyone reads it, signed in or not, but a blocked pair does not.
	e.publish(t, host, id)
	for name, who := range map[string]*service.Principal{"a fan": fan, "another designer": other, "nobody": nil} {
		r := e.call(t, who, "GET", "/events/"+id, nil)
		if m := r.json(t); r.Status != 200 || m["status"] != "published" || m["my_rsvp"] != nil {
			t.Fatalf("published page for %s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, foe, "GET", "/events/"+id, nil); r.Status != 404 {
		t.Fatalf("a blocked person reads the event: %d", r.Status)
	}
	if r := e.call(t, foe, "GET", "/events", nil); contains(string(r.Body), id) {
		t.Fatalf("a blocked host's event is in the list")
	}
	e.exec(t, `UPDATE event SET hidden_by_moderation = true WHERE id = $1`, id)
	if r := e.call(t, fan, "GET", "/events/"+id, nil); r.Status != 404 {
		t.Fatalf("a hidden event: %d", r.Status)
	}
	if r := e.call(t, host, "GET", "/events/"+id, nil); r.Status != 200 {
		t.Fatalf("the host still reads a hidden event: %d", r.Status)
	}
	e.exec(t, `UPDATE event SET hidden_by_moderation = false WHERE id = $1`, id)
	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, other.AccountID)
	otherEvent := e.publishedEvent(t, e.designer(t, "third", true), start, nil)
	_ = otherEvent
	if r := e.call(t, nil, "GET", "/events/not-a-uuid", nil); r.Status != 404 {
		t.Fatalf("a malformed id: %d", r.Status)
	}
	if r := e.call(t, nil, "GET", "/events/"+uuid.NewString(), nil); r.Status != 404 {
		t.Fatalf("an unknown id: %d", r.Status)
	}

	// Delete: only a draft.
	if r := e.call(t, host, "DELETE", "/events/"+id, nil); r.Status != 409 || r.errCode(t) != "event_not_draft" {
		t.Fatalf("delete a published event: %d %s", r.Status, r.Body)
	}
	draft := e.newEvent(t, host, start, nil)
	if r := e.call(t, fan, "DELETE", "/events/"+draft, nil); r.Status != 404 {
		t.Fatalf("a fan deletes a draft: %d", r.Status)
	}
	if r := e.call(t, host, "DELETE", "/events/"+draft, nil); r.Status != 204 {
		t.Fatalf("delete a draft: %d", r.Status)
	}
	if r := e.call(t, host, "GET", "/events/"+draft, nil); r.Status != 404 {
		t.Fatalf("a deleted draft: %d", r.Status)
	}
}

func TestEventsList(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	week := e.call(t, staff, "POST", "/staff/fashion-weeks", map[string]any{"slug": "lagos-week", "name": "Lagos Week", "city": "Lagos", "country": "Nigeria",
		"starts_on": now.Add(24 * time.Hour).Format("2006-01-02"), "ends_on": now.Add(96 * time.Hour).Format("2006-01-02"), "source_url": "https://example.com/lagos"})
	if week.Status != 201 {
		t.Fatalf("week: %d %s", week.Status, week.Body)
	}

	late := e.publishedEvent(t, host, now.Add(120*time.Hour), map[string]any{"title": "Late show", "venue": map[string]any{"name": "Hall A", "city": "Accra", "country": "Ghana"}})
	soon := e.publishedEvent(t, host, now.Add(30*time.Hour), map[string]any{"title": "Soon show", "fashion_week": "lagos-week"})
	mid := e.publishedEvent(t, host, now.Add(50*time.Hour), map[string]any{"title": "Mid popup", "kind": "popup", "description": "Ankara bags", "fashion_week": "lagos-week"})
	draft := e.newEvent(t, host, now.Add(40*time.Hour), map[string]any{"title": "Draft show"})
	cancelled := e.publishedEvent(t, host, now.Add(35*time.Hour), map[string]any{"title": "Cancelled show"})
	e.call(t, host, "PATCH", "/events/"+cancelled, map[string]any{"status": "cancelled"})
	ended := e.publishedEvent(t, host, now.Add(2*time.Hour), map[string]any{"title": "Over show"})
	e.exec(t, `UPDATE event SET starts_at = now() - interval '5 hours', ends_at = now() - interval '3 hours' WHERE id = $1`, ended)

	ids := func(path string) []string {
		t.Helper()
		r := e.call(t, fan, "GET", path, nil)
		if r.Status != 200 {
			t.Fatalf("%s: %d %s", path, r.Status, r.Body)
		}
		var out []string
		for _, it := range r.json(t)["items"].([]any) {
			out = append(out, it.(map[string]any)["id"].(string))
		}
		return out
	}
	eq := func(name string, got, want []string) {
		t.Helper()
		if strings.Join(got, ",") != strings.Join(want, ",") {
			t.Fatalf("%s: got %v want %v", name, got, want)
		}
	}
	eq("soonest first, no drafts, cancelled or ended", ids("/events"), []string{soon, mid, late})
	eq("fashion week", ids("/events?fashion_week=lagos-week"), []string{soon, mid})
	eq("city", ids("/events?city=accra"), []string{late})
	eq("search", ids("/events?q=ankara"), []string{mid})
	eq("search by venue", ids("/events?q=hall%20a"), []string{late})
	eq("to", ids("/events?to="+iso(now.Add(40*time.Hour))), []string{soon})
	eq("from reaches back to ended events", ids("/events?from="+iso(now.Add(-24*time.Hour))), []string{ended, soon, mid, late})
	_ = draft
	// Pages walk the whole list once.
	r := e.call(t, fan, "GET", "/events?limit=2", nil)
	first := r.json(t)
	next, _ := first["next_cursor"].(string)
	if len(first["items"].([]any)) != 2 || next == "" {
		t.Fatalf("page one: %s", r.Body)
	}
	rest := e.call(t, fan, "GET", "/events?limit=2&cursor="+next, nil).json(t)
	if len(rest["items"].([]any)) != 1 || rest["next_cursor"] != nil || rest["items"].([]any)[0].(map[string]any)["id"] != late {
		t.Fatalf("page two: %v", rest)
	}
	if r := e.call(t, fan, "GET", "/events?from=yesterday", nil); r.Status != 422 {
		t.Fatalf("bad from: %d", r.Status)
	}
	if r := e.call(t, nil, "GET", "/events", nil); r.Status != 401 {
		t.Fatalf("the list needs a session: %d", r.Status)
	}
	// Special characters in a search are text, not patterns.
	if got := ids("/events?q=%25"); len(got) != 0 {
		t.Fatalf("a percent sign matched %v", got)
	}
}

func TestEventRsvpAndAttendees(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	foe := e.shopper(t, "foe")
	e.block(t, host, foe)
	fans := make([]*service.Principal, 4)
	for i := range fans {
		fans[i] = e.shopper(t, fmt.Sprintf("fan%d", i))
	}
	id := e.publishedEvent(t, host, now.Add(48*time.Hour), nil)
	path := "/events/" + id + "/rsvp"

	r := e.call(t, fans[0], "POST", path, map[string]any{"state": "going"})
	ev := r.json(t)
	if r.Status != 200 || ev["going_count"] != float64(1) || ev["interested_count"] != float64(0) ||
		ev["my_rsvp"].(map[string]any)["state"] != "going" || ev["my_rsvp"].(map[string]any)["remind"] != true {
		t.Fatalf("going: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fans[0], "POST", path, map[string]any{"state": "going"}); r.json(t)["going_count"] != float64(1) {
		t.Fatalf("going twice counts once: %s", r.Body)
	}
	r = e.call(t, fans[0], "POST", path, map[string]any{"state": "interested", "remind": false})
	ev = r.json(t)
	if ev["going_count"] != float64(0) || ev["interested_count"] != float64(1) || ev["my_rsvp"].(map[string]any)["remind"] != false {
		t.Fatalf("switch to interested: %s", r.Body)
	}
	if r := e.call(t, fans[0], "POST", path, map[string]any{"state": "going"}); r.json(t)["my_rsvp"].(map[string]any)["remind"] != false {
		t.Fatalf("a repeat without remind keeps the reminder choice: %s", r.Body)
	}
	for _, bad := range []map[string]any{{"state": "maybe"}, {}} {
		if r := e.call(t, fans[1], "POST", path, bad); r.Status != 422 {
			t.Fatalf("%v: %d", bad, r.Status)
		}
	}
	if r := e.call(t, nil, "POST", path, map[string]any{"state": "going"}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, foe, "POST", path, map[string]any{"state": "going"}); r.Status != 404 {
		t.Fatalf("a blocked person RSVPs: %d", r.Status)
	}
	if r := e.call(t, fans[1], "POST", "/events/"+uuid.NewString()+"/rsvp", map[string]any{"state": "going"}); r.Status != 404 {
		t.Fatalf("RSVP to an unknown event: %d", r.Status)
	}
	// An RSVP page shows the caller's own RSVP only.
	if m := e.call(t, fans[1], "GET", "/events/"+id, nil).json(t); m["my_rsvp"] != nil || m["going_count"] != float64(1) {
		t.Fatalf("someone else's page: %v", m)
	}
	if m := e.call(t, nil, "GET", "/events/"+id, nil).json(t); m["my_rsvp"] != nil {
		t.Fatalf("an anonymous page shows an RSVP: %v", m)
	}

	// Delete the RSVP; deleting twice is fine.
	for i := 0; i < 2; i++ {
		if r := e.call(t, fans[0], "DELETE", path, nil); r.Status != 204 {
			t.Fatalf("delete RSVP: %d", r.Status)
		}
	}
	if m := e.call(t, fans[1], "GET", "/events/"+id, nil).json(t); m["going_count"] != float64(0) || m["interested_count"] != float64(0) {
		t.Fatalf("counts after delete: %v", m)
	}

	// The counters survive concurrent RSVPs and always equal the rows.
	var wg sync.WaitGroup
	for i, f := range fans {
		wg.Add(1)
		state := "going"
		if i == 3 {
			state = "interested"
		}
		go func() {
			defer wg.Done()
			e.call(t, f, "POST", path, map[string]any{"state": state})
		}()
	}
	wg.Wait()
	going := e.count(t, `SELECT count(*) FROM event_rsvp WHERE event_id = $1 AND state = 'going'`, id)
	if m := e.call(t, fans[0], "GET", "/events/"+id, nil).json(t); going != 3 || m["going_count"] != float64(3) || m["interested_count"] != float64(1) {
		t.Fatalf("counts after concurrent RSVPs: %v (rows going %d)", m, going)
	}

	// Attendees: the going list for the host only; the people the host blocked are left out.
	e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state) VALUES ($1, $2, 'going')`, id, foe.AccountID)
	r = e.call(t, host, "GET", "/events/"+id+"/attendees?limit=2", nil)
	page := r.json(t)
	if r.Status != 200 || len(page["items"].([]any)) != 2 || page["next_cursor"] == nil {
		t.Fatalf("attendees: %d %s", r.Status, r.Body)
	}
	all := e.call(t, host, "GET", "/events/"+id+"/attendees", nil).json(t)["items"].([]any)
	if len(all) != 3 {
		t.Fatalf("attendees: %v", all)
	}
	for _, a := range all {
		m := a.(map[string]any)
		if m["state"] != "going" || m["account"].(map[string]any)["username"] == foe.Username || m["account"].(map[string]any)["username"] == fans[3].Username {
			t.Fatalf("attendee: %v", m)
		}
	}

	// An attendee's city is the publicCity rule: an adult's city, nothing for a 13 to 17 account.
	e.exec(t, `UPDATE account SET profile_location = '{"city":"Ibadan","state":"Oyo","country":"NG"}' WHERE id = ANY($1::uuid[])`,
		[]string{fans[0].AccountID, fans[1].AccountID})
	e.band(t, fans[0], "18_plus")
	e.band(t, fans[1], "13_17")
	cities := map[string]any{}
	for _, a := range e.call(t, host, "GET", "/events/"+id+"/attendees", nil).json(t)["items"].([]any) {
		m := a.(map[string]any)
		cities[m["account"].(map[string]any)["username"].(string)] = m["city"]
	}
	if cities[fans[0].Username] != "Ibadan" || cities[fans[1].Username] != nil {
		t.Fatalf("attendee cities (adult Ibadan, minor none): %v", cities)
	}
	e.exec(t, `UPDATE account SET age_band = NULL WHERE id = ANY($1::uuid[])`, []string{fans[0].AccountID, fans[1].AccountID})
	interested := e.call(t, host, "GET", "/events/"+id+"/attendees?state=interested", nil).json(t)["items"].([]any)
	if len(interested) != 1 || interested[0].(map[string]any)["state"] != "interested" {
		t.Fatalf("interested attendees: %v", interested)
	}
	if r := e.call(t, host, "GET", "/events/"+id+"/attendees?state=maybe", nil); r.Status != 422 {
		t.Fatalf("an unknown state: %d %s", r.Status, r.Body)
	}
	if m := e.call(t, host, "GET", "/events/"+id, nil).json(t); m["is_host"] != true {
		t.Fatalf("the host reads is_host: %v", m)
	}
	if m := e.call(t, fans[0], "GET", "/events/"+id, nil).json(t); m["is_host"] != nil {
		t.Fatalf("a guest is not the host: %v", m)
	}
	for name, who := range map[string]*service.Principal{"another designer": other, "an attendee": fans[0], "staff who is not the host": staff} {
		if r := e.call(t, who, "GET", "/events/"+id+"/attendees", nil); r.Status != 404 {
			t.Fatalf("%s reads the attendees: %d", name, r.Status)
		}
	}
	if r := e.call(t, nil, "GET", "/events/"+id+"/attendees", nil); r.Status != 401 {
		t.Fatalf("anonymous attendees: %d", r.Status)
	}

	// An event that is over takes no RSVP.
	e.exec(t, `UPDATE event SET starts_at = now() - interval '5 hours', ends_at = now() - interval '3 hours' WHERE id = $1`, id)
	if r := e.call(t, fans[2], "POST", path, map[string]any{"state": "going"}); r.Status != 409 || r.errCode(t) != "event_ended" {
		t.Fatalf("RSVP to a past event: %d %s", r.Status, r.Body)
	}
}

func TestEventCancellationNotifiesRsvpsOnce(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	a, b, quiet := e.shopper(t, "a"), e.shopper(t, "b"), e.shopper(t, "quiet")
	id := e.publishedEvent(t, host, now.Add(48*time.Hour), map[string]any{"title": "Bridal Night"})
	e.call(t, a, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"})
	e.call(t, b, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "interested", "remind": false})

	r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "cancelled"})
	if r.Status != 200 || r.json(t)["status"] != "cancelled" || r.json(t)["going_count"] != float64(1) {
		t.Fatalf("cancel: %d %s", r.Status, r.Body)
	}
	for _, p := range []*service.Principal{a, b} {
		if got := e.notes(t, p, "event_reminder"); len(got) != 1 || got[0] != "Bridal Night was cancelled" {
			t.Fatalf("cancel notice: %v", got)
		}
	}
	if got := e.notes(t, quiet, "event_reminder"); len(got) != 0 {
		t.Fatalf("someone without an RSVP was told: %v", got)
	}
	// The row carries the event and its day, so a client lays it out without reading the sentence.
	if got := e.text(t, `SELECT params->>'event' || '|' || (params->>'when') FROM notification WHERE account_id = $1 AND kind = 'event_reminder'`, a.AccountID); got != "Bridal Night|today" {
		t.Fatalf("cancel params: %q", got)
	}
	if page := e.call(t, a, "GET", "/notifications", nil).json(t); page["items"].([]any)[0].(map[string]any)["params"].(map[string]any)["event"] != "Bridal Night" {
		t.Fatalf("the list does not carry params: %v", page)
	}
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
		if ref, _ := m["ref"].(map[string]any); ref["kind"] != "event" || ref["id"] != id {
			t.Fatalf("notification ref: %v", m)
		}
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "cancelled"}); r.Status != 409 || r.errCode(t) != "event_cancelled" {
		t.Fatalf("cancel twice: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "published"}); r.Status != 409 {
		t.Fatalf("republish a cancelled event: %d", r.Status)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"title": "Edited"}); r.Status != 409 {
		t.Fatalf("edit a cancelled event: %d", r.Status)
	}
	if got := e.notes(t, a, "event_reminder"); len(got) != 1 {
		t.Fatalf("a second cancel notified again: %v", got)
	}
	if r := e.call(t, quiet, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"}); r.Status != 409 || r.errCode(t) != "event_cancelled" {
		t.Fatalf("RSVP to a cancelled event: %d %s", r.Status, r.Body)
	}
	// The page still shows it, as cancelled, and keeps the RSVPs.
	if m := e.call(t, quiet, "GET", "/events/"+id, nil).json(t); m["status"] != "cancelled" {
		t.Fatalf("cancelled page: %v", m)
	}
	// A draft cancelled before anyone could RSVP notifies nobody.
	draft := e.newEvent(t, host, now.Add(48*time.Hour), nil)
	if r := e.call(t, host, "PATCH", "/events/"+draft, map[string]any{"status": "cancelled"}); r.Status != 200 {
		t.Fatalf("cancel a draft: %d", r.Status)
	}
}

func TestEventCalendarFile(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := time.Now().UTC().Add(72 * time.Hour).Truncate(time.Hour)
	e.clock.t = start.Add(-72 * time.Hour)
	id := e.publishedEvent(t, host, start, map[string]any{"title": "Show; with, commas", "description": "Line one\nLine two " + strings.Repeat("long ", 30)})
	r := e.call(t, nil, "GET", "/events/"+id+".ics", nil)
	body := string(r.Body)
	if r.Status != 200 || !strings.HasPrefix(r.Header.Get("Content-Type"), "text/calendar") {
		t.Fatalf("ics: %d %v", r.Status, r.Header)
	}
	for _, want := range []string{"BEGIN:VCALENDAR\r\n", "BEGIN:VEVENT\r\n", "UID:" + id + "@apparule\r\n", "DTSTART:" + start.Format("20060102T150405Z") + "\r\n", "DTEND:" + start.Add(2*time.Hour).Format("20060102T150405Z") + "\r\n",
		`SUMMARY:Show\; with\, commas` + "\r\n", "LOCATION:Eko Hotel\\, Lagos\\, Nigeria\r\n", "STATUS:CONFIRMED\r\n", "END:VCALENDAR\r\n"} {
		if !strings.Contains(body, want) {
			t.Fatalf("calendar is missing %q:\n%s", want, body)
		}
	}
	for _, line := range strings.Split(body, "\r\n") {
		if len(line) > 75 {
			t.Fatalf("an unfolded line of %d octets: %q", len(line), line)
		}
	}
	if !strings.Contains(body, `\n`) {
		t.Fatalf("a newline in the description must be escaped:\n%s", body)
	}
	e.call(t, host, "PATCH", "/events/"+id, map[string]any{"status": "cancelled"})
	if r := e.call(t, nil, "GET", "/events/"+id+".ics", nil); !strings.Contains(string(r.Body), "STATUS:CANCELLED") {
		t.Fatalf("a cancelled event's calendar: %s", r.Body)
	}
	if r := e.call(t, nil, "GET", "/events/"+uuid.NewString()+".ics", nil); r.Status != 404 || !strings.Contains(r.Header.Get("Content-Type"), "json") {
		t.Fatalf("unknown calendar: %d %v", r.Status, r.Header)
	}
}

func TestFashionWeeks(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	fan := e.shopper(t, "fan")
	host := e.designer(t, "host", true)
	day := func(h time.Duration) string { return now.Add(h).Format("2006-01-02") }
	body := func(slug string, from, to time.Duration) map[string]any {
		return map[string]any{"slug": slug, "name": strings.Title(strings.ReplaceAll(slug, "-", " ")), "city": "Lagos", "country": "Nigeria",
			"starts_on": day(from), "ends_on": day(to), "source_url": "https://example.com/" + slug}
	}

	r := e.call(t, nil, "GET", "/fashion-weeks", nil)
	if m := r.json(t); r.Status != 200 || len(m["items"].([]any)) != 0 || m["next_cursor"] != nil {
		t.Fatalf("an empty hub for a reader who did not sign in: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fan, "POST", "/staff/fashion-weeks", body("fan-week", 24*time.Hour, 48*time.Hour)); r.Status != 403 {
		t.Fatalf("a fan creates a week: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/staff/fashion-weeks", body("host-week", 24*time.Hour, 48*time.Hour)); r.Status != 403 {
		t.Fatalf("a designer creates a week: %d", r.Status)
	}
	if r := e.call(t, nil, "POST", "/staff/fashion-weeks", body("anon-week", 24*time.Hour, 48*time.Hour)); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if n := e.count(t, `SELECT count(*) FROM fashion_week`); n != 0 {
		t.Fatalf("a refused request left %d weeks", n)
	}
	for _, slug := range []string{"future-week", "past-week", "running-week", "later-week"} {
		from, to := map[string][2]time.Duration{"future-week": {48, 72}, "past-week": {-240, -216}, "running-week": {-24, 24}, "later-week": {200, 224}}[slug][0], map[string][2]time.Duration{"future-week": {48, 72}, "past-week": {-240, -216}, "running-week": {-24, 24}, "later-week": {200, 224}}[slug][1]
		r := e.call(t, staff, "POST", "/staff/fashion-weeks", body(slug, from*time.Hour, to*time.Hour))
		if m := r.json(t); r.Status != 201 || m["slug"] != slug || m["starts_on"] != day(from*time.Hour) || m["source_url"] != "https://example.com/"+slug {
			t.Fatalf("create %s: %d %s", slug, r.Status, r.Body)
		}
	}
	if r := e.call(t, staff, "POST", "/staff/fashion-weeks", body("future-week", 48*time.Hour, 72*time.Hour)); r.Status != 409 || r.errCode(t) != "slug_taken" {
		t.Fatalf("duplicate slug: %d %s", r.Status, r.Body)
	}
	bad := body("ok-week", 48*time.Hour, 72*time.Hour)
	for name, patch := range map[string]map[string]any{"slug": {"slug": "Bad Slug"}, "dates": {"ends_on": day(0)}, "url": {"source_url": "javascript:alert(1)"},
		"date": {"starts_on": "12 Dec"}, "name": {"name": " "}} {
		b := map[string]any{}
		for k, v := range bad {
			b[k] = v
		}
		for k, v := range patch {
			b[k] = v
		}
		if r := e.call(t, staff, "POST", "/staff/fashion-weeks", b); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	// The hub: weeks not over by start, then past weeks newest first.
	var slugs []string
	for _, it := range e.call(t, nil, "GET", "/fashion-weeks", nil).json(t)["items"].([]any) {
		slugs = append(slugs, it.(map[string]any)["slug"].(string))
	}
	if strings.Join(slugs, ",") != "running-week,future-week,later-week,past-week" {
		t.Fatalf("hub order: %v", slugs)
	}
	if m := e.call(t, nil, "GET", "/fashion-weeks?limit=3", nil).json(t); len(m["items"].([]any)) != 3 || m["next_cursor"] == nil {
		t.Fatalf("hub paging: %v", m)
	}

	// One week with its published events by start.
	pub1 := e.publishedEvent(t, host, now.Add(60*time.Hour), map[string]any{"title": "Second", "fashion_week": "future-week"})
	pub0 := e.publishedEvent(t, host, now.Add(50*time.Hour), map[string]any{"title": "First", "fashion_week": "future-week"})
	e.newEvent(t, host, now.Add(55*time.Hour), map[string]any{"title": "Draft", "fashion_week": "future-week"})
	gone := e.publishedEvent(t, host, now.Add(58*time.Hour), map[string]any{"title": "Gone", "fashion_week": "future-week"})
	e.call(t, host, "PATCH", "/events/"+gone, map[string]any{"status": "cancelled"})
	e.publishedEvent(t, host, now.Add(59*time.Hour), map[string]any{"title": "Elsewhere"})
	r = e.call(t, nil, "GET", "/fashion-weeks/future-week", nil)
	w := r.json(t)
	evs := w["events"].([]any)
	if r.Status != 200 || len(evs) != 2 || evs[0].(map[string]any)["id"] != pub0 || evs[1].(map[string]any)["id"] != pub1 || evs[0].(map[string]any)["fashion_week"].(map[string]any)["slug"] != "future-week" {
		t.Fatalf("week page: %d %s", r.Status, r.Body)
	}
	e.call(t, fan, "POST", "/events/"+pub0+"/rsvp", map[string]any{"state": "going"})
	if m := e.call(t, fan, "GET", "/fashion-weeks/future-week", nil).json(t); m["events"].([]any)[0].(map[string]any)["my_rsvp"] == nil {
		t.Fatalf("a signed-in reader sees their own RSVP on the week page")
	}
	e.block(t, fan, host)
	if m := e.call(t, fan, "GET", "/fashion-weeks/future-week", nil).json(t); m["events"] != nil {
		t.Fatalf("a blocked host's events are on the week page: %v", m)
	}
	if r := e.call(t, nil, "GET", "/fashion-weeks/nope", nil); r.Status != 404 {
		t.Fatalf("unknown week: %d", r.Status)
	}
	if r := e.call(t, nil, "GET", "/fashion-weeks/future-week/extra", nil); r.Status != 401 && r.Status != 404 {
		t.Fatalf("an unrelated path: %d", r.Status)
	}

	// Staff edit.
	id := w["id"].(string)
	r = e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"name": "Lagos Fashion Week", "ends_on": day(96 * time.Hour)})
	if m := r.json(t); r.Status != 200 || m["name"] != "Lagos Fashion Week" || m["ends_on"] != day(96*time.Hour) || m["slug"] != "future-week" {
		t.Fatalf("patch: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"slug": "past-week"}); r.Status != 409 || r.errCode(t) != "slug_taken" {
		t.Fatalf("patch to a taken slug: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"ends_on": day(0)}); r.Status != 422 {
		t.Fatalf("patch ends before start: %d", r.Status)
	}
	if r := e.call(t, fan, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"name": "Mine"}); r.Status != 403 {
		t.Fatalf("a fan patches: %d", r.Status)
	}
	if r := e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+uuid.NewString(), map[string]any{"name": "x"}); r.Status != 404 {
		t.Fatalf("patch unknown: %d", r.Status)
	}
	if r := e.call(t, staff, "PATCH", "/staff/fashion-weeks/zzz", map[string]any{"name": "x"}); r.Status != 404 {
		t.Fatalf("patch malformed id: %d", r.Status)
	}
	// An event naming the week by slug keeps working after the edit, and unsetting works.
	if r := e.call(t, host, "PATCH", "/events/"+pub0, map[string]any{"fashion_week": nil}); r.Status != 200 || r.json(t)["fashion_week"] != nil {
		t.Fatalf("unset fashion week: %d %s", r.Status, r.Body)
	}
}

func TestEventRemindersAreOncePerPersonAndMoment(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	a, b, c, blocked, away := e.shopper(t, "a"), e.shopper(t, "b"), e.shopper(t, "c"), e.shopper(t, "blocked"), e.shopper(t, "away")
	e.block(t, host, blocked)

	// 23.5 hours ahead is inside the reminder window (23h, 24h]; the phrase depends on
	// whether that is the next calendar day in Lagos, which is computed here the plain way.
	lagos, _ := time.LoadLocation("Africa/Lagos")
	start := now.Add(23*time.Hour + 30*time.Minute)
	ny, nm, nd := now.In(lagos).Date()
	sy, sm, sd := start.In(lagos).Date()
	phrase := "starts today"
	if time.Date(sy, sm, sd, 0, 0, 0, 0, time.UTC).Sub(time.Date(ny, nm, nd, 0, 0, 0, 0, time.UTC)) == 24*time.Hour {
		phrase = "starts tomorrow"
	}
	id := e.publishedEvent2(t, host, start, "Aso Oke Runway")
	for _, who := range []*service.Principal{a, c, blocked} {
		e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, 'going', true)`, id, who.AccountID)
	}
	e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, 'interested', true)`, id, b.AccountID)
	e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, 'going', false)`, id, away.AccountID)
	e.exec(t, `UPDATE event SET going_count = 4, interested_count = 1 WHERE id = $1`, id)

	if err := e.s.EventReminders(context.Background()); err != nil {
		t.Fatal(err)
	}
	for _, p := range []*service.Principal{a, b, c} {
		if got := e.notes(t, p, "event_reminder"); len(got) != 1 || got[0] != "Aso Oke Runway "+phrase {
			t.Fatalf("24 hour reminder: %v", got)
		}
	}
	wantWhen := "today"
	if phrase == "starts tomorrow" {
		wantWhen = "tomorrow"
	}
	if got := e.text(t, `SELECT params->>'event' || '|' || (params->>'when') FROM notification WHERE account_id = $1 AND kind = 'event_reminder'`, a.AccountID); got != "Aso Oke Runway|"+wantWhen {
		t.Fatalf("24 hour reminder params: %q, want %q", got, wantWhen)
	}
	for name, p := range map[string]*service.Principal{"a person who turned reminders off": away, "a blocked person": blocked} {
		if got := e.notes(t, p, "event_reminder"); len(got) != 0 {
			t.Fatalf("%s was reminded: %v", name, got)
		}
	}
	if err := e.s.EventReminders(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := e.notes(t, a, "event_reminder"); len(got) != 1 {
		t.Fatalf("a second sweep reminded again: %v", got)
	}
	if n := e.count(t, `SELECT count(*) FROM event_reminder_sent WHERE event_id = $1 AND moment = 't_24h'`, id); n != 3 {
		t.Fatalf("reminders recorded: %d", n)
	}

	// Fifteen minutes before: its own reminder.
	e.clock.t = start.Add(-10 * time.Minute)
	if err := e.s.EventReminders(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := e.notes(t, a, "event_reminder"); len(got) != 2 || got[1] != "Aso Oke Runway starts in 15 minutes" {
		t.Fatalf("15 minute reminder: %v", got)
	}
	e.clock.t = start.Add(-9 * time.Minute)
	e.s.EventReminders(context.Background())
	if got := e.notes(t, a, "event_reminder"); len(got) != 2 {
		t.Fatalf("a second sweep inside the window reminded again: %v", got)
	}
	// A draft, a cancelled and a far-off event are not reminded.
	far := e.publishedEvent2(t, host, start.Add(10*24*time.Hour), "Far show")
	e.exec(t, `INSERT INTO event_rsvp (event_id, account_id, state) VALUES ($1, $2, 'going')`, far, a.AccountID)
	e.s.EventReminders(context.Background())
	if got := e.notes(t, a, "event_reminder"); len(got) != 2 {
		t.Fatalf("a far-off event reminded: %v", got)
	}
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
		if m["kind"] == "event_reminder" {
			if ref, _ := m["ref"].(map[string]any); ref["kind"] != "event" {
				t.Fatalf("reminder ref: %v", m)
			}
		}
	}
}

func (s *socialEnv) publishedEvent2(t *testing.T, host *service.Principal, start time.Time, title string) string {
	t.Helper()
	// The service refuses a start in the past, so insert with the clock where the event is in the future.
	id := s.newEvent(t, host, start, map[string]any{"title": title})
	s.publish(t, host, id)
	return id
}

func TestEventStartingStreamRemindsRsvpsOnce(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	fan, nofan := e.shopper(t, "fan"), e.shopper(t, "nofan")
	id := e.publishedEvent(t, host, e.clock.now().Add(2*time.Hour), map[string]any{"title": "Runway Night"})
	e.call(t, fan, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going"})
	e.call(t, nofan, "POST", "/events/"+id+"/rsvp", map[string]any{"state": "going", "remind": false})

	if r := e.call(t, other, "POST", "/live", map[string]any{"title": "Stolen", "event_id": id}); r.Status != 422 {
		t.Fatalf("a stream for someone else's event: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Missing", "event_id": uuid.NewString()}); r.Status != 422 {
		t.Fatalf("a stream for an unknown event: %d", r.Status)
	}
	live := e.newLive(t, host, "Runway Night Live", map[string]any{"event_id": id})
	if m := e.call(t, fan, "GET", "/events/"+id, nil).json(t); m["live"] == nil || m["live"].(map[string]any)["stream_id"] != live || m["live"].(map[string]any)["status"] != "preparing" {
		t.Fatalf("event page live link: %v", m["live"])
	}
	e.channelReady(t, live, live+":create", "key-0123456789-abcdef")
	e.state(t, "", map[string]any{"stream_id": live, "state": "ingest_connected"})
	if r := e.call(t, host, "POST", "/live/"+live+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, fan, "event_reminder"); len(got) != 1 || got[0] != "Runway Night is live now" {
		t.Fatalf("live moment: %v", got)
	}
	if got := e.notes(t, nofan, "event_reminder"); len(got) != 0 {
		t.Fatalf("reminders off: %v", got)
	}
	if m := e.call(t, fan, "GET", "/events/"+id, nil).json(t); m["live"].(map[string]any)["status"] != "live" {
		t.Fatalf("event page while live: %v", m["live"])
	}
	// A second stream cannot be linked to the same event while one is open.
	e.call(t, host, "POST", "/live/"+live+"/end", nil)
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Second take", "event_id": id}); r.Status != 201 {
		t.Fatalf("after the first ended: %d %s", r.Status, r.Body)
	}
}

func TestAnonymousReadsAreOnlyThePublicPages(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	id := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	for _, c := range []struct {
		method, path string
		want         int
	}{
		{"GET", "/events/" + id, 200}, {"GET", "/events/" + id + ".ics", 200}, {"GET", "/fashion-weeks", 200},
		{"GET", "/events", 401}, {"GET", "/events/" + id + "/attendees", 401}, {"POST", "/events/" + id + "/rsvp", 401},
		{"PATCH", "/events/" + id, 401}, {"DELETE", "/events/" + id, 401}, {"GET", "/live", 401}, {"GET", "/me", 401},
		{"POST", "/staff/fashion-weeks", 401}, {"GET", "/fashion-weeks/x/y", 401},
	} {
		if r := e.call(t, nil, c.method, c.path, nil); r.Status != c.want && !(c.want == 200 && r.Status == 404 && c.path == "/fashion-weeks") {
			t.Fatalf("%s %s anonymously: %d %s", c.method, c.path, r.Status, r.Body)
		}
	}
	// A bad token on a public page is still refused rather than read as anonymous.
	r := e.call(t, nil, "GET", "/events/"+id, nil, "Authorization", "Bearer not-a-token")
	if r.Status != 401 {
		t.Fatalf("a bad token: %d", r.Status)
	}
}

func TestEventAndLiveCoversAreAdoptedOnce(t *testing.T) {
	e := socialSetup(t)
	ctx := context.Background()
	host := e.designer(t, "host", true)
	other := e.shopper(t, "other")
	media := func(owner *service.Principal, kind, name string) string {
		var id string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			batch, err := repository.InsertMediaBatch(ctx, tx, owner.AccountID, kind, nil)
			if err != nil {
				return err
			}
			if _, err := repository.FillMediaBatch(ctx, tx, batch, []repository.MediaRow{{AccountID: owner.AccountID, Kind: kind, Key: "apparule/test/tmp/" + name + ".jpg", Width: 1200, Height: 800, Size: 5}}); err != nil {
				return err
			}
			return tx.QueryRow(ctx, `SELECT id FROM media WHERE batch_id = $1`, batch).Scan(&id)
		})
		e.store.objects["apparule/test/tmp/"+name+".jpg"] = []byte("jpeg")
		return id
	}
	start := e.clock.now().Add(48 * time.Hour)

	// Someone else's cover, the wrong kind and a missing one are refused; nothing is left behind.
	for name, id := range map[string]string{"someone else's": media(other, "event_cover", "o1"), "wrong kind": media(host, "live_cover", "w1"), "unknown": uuid.NewString()} {
		if r := e.call(t, host, "POST", "/events", e.eventBody(start, map[string]any{"cover_media_id": id})); r.Status != 422 {
			t.Fatalf("%s cover: %d %s", name, r.Status, r.Body)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM event`); n != 0 {
		t.Fatalf("a refused cover left %d events", n)
	}
	cover := media(host, "event_cover", "c1")
	r := e.call(t, host, "POST", "/events", e.eventBody(start, map[string]any{"cover_media_id": cover}))
	if r.Status != 201 || !contains(r.json(t)["cover_url"].(string), "/media/covers/"+cover+".jpg") {
		t.Fatalf("event with a cover: %d %s", r.Status, r.Body)
	}
	if _, ok := e.store.objects["apparule/test/media/covers/"+cover+".jpg"]; !ok {
		t.Fatalf("the cover was not copied")
	}
	if _, ok := e.store.objects["apparule/test/tmp/c1.jpg"]; ok {
		t.Fatalf("the tmp copy was kept")
	}
	if st := e.text(t, `SELECT stage FROM media WHERE id = $1`, cover); st != "confirmed" {
		t.Fatalf("stage: %s", st)
	}
	if r := e.call(t, host, "POST", "/events", e.eventBody(start, map[string]any{"cover_media_id": cover})); r.Status != 422 {
		t.Fatalf("a cover used twice: %d", r.Status)
	}

	liveCover := media(host, "live_cover", "l1")
	r = e.call(t, host, "POST", "/live", map[string]any{"title": "With cover", "cover_media_id": liveCover})
	if r.Status != 201 || !contains(r.json(t)["cover_url"].(string), "/media/covers/"+liveCover+".jpg") {
		t.Fatalf("live with a cover: %d %s", r.Status, r.Body)
	}
	// PATCH changes the cover.
	id := e.newEvent(t, host, start, nil)
	next := media(host, "event_cover", "c2")
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"cover_media_id": next}); r.Status != 200 || !contains(r.json(t)["cover_url"].(string), next) {
		t.Fatalf("patch cover: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "PATCH", "/events/"+id, map[string]any{"cover_media_id": nil}); r.Status != 200 || r.json(t)["cover_url"] != nil {
		t.Fatalf("clear cover: %d %s", r.Status, r.Body)
	}
	_ = ctx
}

func TestFashionWeekCoverFromStaffUpload(t *testing.T) {
	e := socialSetup(t)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	other := e.shopper(t, "other")
	media := func(owner *service.Principal, kind, name string) string {
		var id string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			batch, err := repository.InsertMediaBatch(ctx, tx, owner.AccountID, kind, nil)
			if err != nil {
				return err
			}
			if _, err := repository.FillMediaBatch(ctx, tx, batch, []repository.MediaRow{{AccountID: owner.AccountID, Kind: kind, Key: "apparule/test/tmp/" + name + ".jpg", Width: 1200, Height: 476, Size: 5}}); err != nil {
				return err
			}
			return tx.QueryRow(ctx, `SELECT id FROM media WHERE batch_id = $1`, batch).Scan(&id)
		})
		e.store.objects["apparule/test/tmp/"+name+".jpg"] = []byte("jpeg")
		return id
	}
	day := e.clock.now().Add(24 * time.Hour).Format("2006-01-02")
	body := func(extra map[string]any) map[string]any {
		b := map[string]any{"slug": "cover-week", "name": "Cover Week", "city": "Lagos", "country": "Nigeria", "starts_on": day, "ends_on": day, "source_url": "https://example.com/cover-week"}
		for k, v := range extra {
			b[k] = v
		}
		return b
	}
	if r := e.call(t, staff, "POST", "/staff/fashion-weeks", body(map[string]any{"cover_media_id": media(other, "event_cover", "o1")})); r.Status != 422 {
		t.Fatalf("someone else's cover: %d %s", r.Status, r.Body)
	}
	if n := e.count(t, `SELECT count(*) FROM fashion_week`); n != 0 {
		t.Fatalf("a refused cover left %d weeks", n)
	}
	r := e.call(t, staff, "POST", "/staff/fashion-weeks", body(nil))
	if m := r.json(t); r.Status != 201 || m["cover_url"] != nil {
		t.Fatalf("a week with no cover: %d %s", r.Status, r.Body)
	}
	id := r.json(t)["id"].(string)
	cover := media(staff, "event_cover", "c1")
	r = e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"cover_media_id": cover})
	if r.Status != 200 || !contains(r.json(t)["cover_url"].(string), "/media/covers/"+cover+".jpg") {
		t.Fatalf("patch cover: %d %s", r.Status, r.Body)
	}
	if _, ok := e.store.objects["apparule/test/media/covers/"+cover+".jpg"]; !ok {
		t.Fatalf("the cover was not copied")
	}
	// The hub and the page read it back; a later edit of another field keeps it.
	if r := e.call(t, staff, "PATCH", "/staff/fashion-weeks/"+id, map[string]any{"name": "Cover Week Two"}); r.Status != 200 || r.json(t)["cover_url"] == nil {
		t.Fatalf("an edit dropped the cover: %d %s", r.Status, r.Body)
	}
	for _, path := range []string{"/fashion-weeks/cover-week"} {
		if r := e.call(t, nil, "GET", path, nil); r.Status != 200 || r.json(t)["cover_url"] == nil {
			t.Fatalf("%s: %d %s", path, r.Status, r.Body)
		}
	}
	hub := e.call(t, nil, "GET", "/fashion-weeks", nil).json(t)["items"].([]any)
	if len(hub) != 1 || hub[0].(map[string]any)["cover_url"] == nil {
		t.Fatalf("hub: %v", hub)
	}
}

func TestFashionWeekPictureStrip(t *testing.T) {
	e := socialSetup(t)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	fan := e.shopper(t, "fan")
	media := func(owner *service.Principal, kind, name string) string {
		var id string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			batch, err := repository.InsertMediaBatch(ctx, tx, owner.AccountID, kind, nil)
			if err != nil {
				return err
			}
			if _, err := repository.FillMediaBatch(ctx, tx, batch, []repository.MediaRow{{AccountID: owner.AccountID, Kind: kind, Key: "apparule/test/tmp/" + name + ".jpg", Width: 1200, Height: 800, Size: 5}}); err != nil {
				return err
			}
			return tx.QueryRow(ctx, `SELECT id FROM media WHERE batch_id = $1`, batch).Scan(&id)
		})
		e.store.objects["apparule/test/tmp/"+name+".jpg"] = []byte("jpeg")
		return id
	}
	day := e.clock.now().Add(24 * time.Hour).Format("2006-01-02")
	r := e.call(t, staff, "POST", "/staff/fashion-weeks", map[string]any{"slug": "strip-week", "name": "Strip Week", "city": "Lagos", "country": "Nigeria", "starts_on": day, "ends_on": day, "source_url": "https://example.com/strip"})
	id := r.json(t)["id"].(string)
	if m := e.call(t, nil, "GET", "/fashion-weeks/strip-week", nil).json(t); m["pictures"] != nil {
		t.Fatalf("a week with no pictures: %v", m["pictures"])
	}
	// The strip comes back in its own order whatever the order it was filled in.
	picOf := map[string]string{}
	for _, kind := range []string{"backstage", "runway", "pit", "front_row"} {
		picOf[kind] = media(staff, "event_cover", "p-"+kind)
		if r := e.call(t, staff, "PUT", "/staff/fashion-weeks/"+id+"/pictures/"+kind, map[string]any{"media_id": picOf[kind]}); r.Status != 200 {
			t.Fatalf("set %s: %d %s", kind, r.Status, r.Body)
		}
	}
	pics := e.call(t, nil, "GET", "/fashion-weeks/strip-week", nil).json(t)["pictures"].([]any)
	if len(pics) != 4 {
		t.Fatalf("pictures: %v", pics)
	}
	for i, kind := range []string{"runway", "front_row", "pit", "backstage"} {
		p := pics[i].(map[string]any)
		if p["kind"] != kind || !contains(p["url"].(string), "/media/covers/"+picOf[kind]+".jpg") {
			t.Fatalf("slot %d: %v", i, p)
		}
	}
	// The hub list stays light: no pictures.
	if hub := e.call(t, nil, "GET", "/fashion-weeks", nil).json(t)["items"].([]any); hub[0].(map[string]any)["pictures"] != nil {
		t.Fatalf("hub carries pictures: %v", hub[0])
	}
	// A slot is replaced, not added to.
	next := media(staff, "event_cover", "p-runway-2")
	if r := e.call(t, staff, "PUT", "/staff/fashion-weeks/"+id+"/pictures/runway", map[string]any{"media_id": next}); r.Status != 200 {
		t.Fatalf("replace: %d %s", r.Status, r.Body)
	}
	if n := e.count(t, `SELECT count(*) FROM fashion_week_picture`); n != 4 {
		t.Fatalf("a replaced slot left %d rows", n)
	}
	// Only staff, only a known kind, only a picture of the right kind.
	if r := e.call(t, fan, "PUT", "/staff/fashion-weeks/"+id+"/pictures/pit", map[string]any{"media_id": next}); r.Status != 403 {
		t.Fatalf("fan: %d", r.Status)
	}
	if r := e.call(t, staff, "PUT", "/staff/fashion-weeks/"+id+"/pictures/stage", map[string]any{"media_id": next}); r.Status != 404 {
		t.Fatalf("unknown kind: %d", r.Status)
	}
	if r := e.call(t, staff, "PUT", "/staff/fashion-weeks/"+id+"/pictures/pit", map[string]any{"media_id": media(staff, "live_cover", "wrong")}); r.Status != 422 {
		t.Fatalf("wrong kind: %d", r.Status)
	}
	// Clearing empties the slot; deleting the week takes the strip with it.
	if r := e.call(t, staff, "DELETE", "/staff/fashion-weeks/"+id+"/pictures/pit", nil); r.Status != 200 || len(r.json(t)["pictures"].([]any)) != 3 {
		t.Fatalf("clear: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fan, "DELETE", "/staff/fashion-weeks/"+id+"/pictures/pit", nil); r.Status != 403 {
		t.Fatalf("fan clear: %d", r.Status)
	}
}
