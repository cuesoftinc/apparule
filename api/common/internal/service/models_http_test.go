package service_test

import (
	"fmt"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// modelPerson is an account of the given band that holds the model role.
func (s *socialEnv) modelPerson(t *testing.T, name string, band string) *service.Principal {
	t.Helper()
	p := s.shopper(t, name)
	if band == "13_17" {
		s.teen(t, p)
	} else {
		s.band(t, p, band)
	}
	if r := s.setRole(t, p, "model"); r.Status != 200 {
		t.Fatalf("model role: %d %s", r.Status, r.Body)
	}
	return s.refresh(t, p)
}

func day(e *socialEnv, plus int) string {
	return e.clock.now().UTC().AddDate(0, 0, plus).Format("2006-01-02")
}

func TestModelProfilePortfolioAndDiscovery(t *testing.T) {
	e := socialSetup(t)
	ada := e.modelPerson(t, "ada", "18_plus")
	kemi := e.modelPerson(t, "kemi", "18_plus")
	teen := e.modelPerson(t, "teen", "13_17")
	plain := e.shopper(t, "plain")
	designer := e.designer(t, "designer", true)
	e.block(t, designer, kemi)

	if r := e.call(t, plain, "GET", "/me/model-profile", nil); r.Status != 403 || r.detail(t, "reason") != "model_required" {
		t.Fatalf("no role: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, plain, "PUT", "/me/model-profile", map[string]any{"headline": "x"}); r.Status != 403 {
		t.Fatalf("no role save: %d", r.Status)
	}
	if r := e.call(t, ada, "GET", "/me/model-profile", nil); r.Status != 200 || r.json(t)["bookable"] != true || r.json(t)["height_cm"] != nil || r.json(t)["person"].(map[string]any)["username"] != ada.Username {
		t.Fatalf("empty profile: %d %s", r.Status, r.Body)
	}
	for name, b := range map[string]map[string]any{"too short": {"height_cm": 100}, "too tall": {"height_cm": 240}, "bad waist": {"sizes": map[string]any{"waist_cm": 5}},
		"bad shoe": {"sizes": map[string]any{"shoe_eu": 70}}} {
		if r := e.call(t, ada, "PUT", "/me/model-profile", b); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	save := e.call(t, ada, "PUT", "/me/model-profile", map[string]any{"headline": "Runway and editorial", "bio": "Five years on the runway.", "height_cm": 178,
		"sizes": map[string]any{"bust_cm": 84, "waist_cm": 64, "hip_cm": 90, "shoe_eu": 40, "dress": "UK 8"}, "city": "Lagos", "rate_note": "Day rate on request"})
	sj := save.json(t)
	if save.Status != 200 || sj["height_cm"] != float64(178) || sj["bookable"] != true || sj["sizes"].(map[string]any)["dress"] != "UK 8" || sj["city"] != "Lagos" {
		t.Fatalf("save: %d %s", save.Status, save.Body)
	}
	e.call(t, kemi, "PUT", "/me/model-profile", map[string]any{"headline": "Fit model", "city": "Abuja", "bookable": false})
	e.call(t, teen, "PUT", "/me/model-profile", map[string]any{"headline": "New face", "city": "Lagos"})

	// The portfolio: walks and shoots, counted; a picture is an uploaded event_cover.
	for name, b := range map[string]map[string]any{"bad kind": {"kind": "party", "title": "x", "occurred_on": "2026-01-01"},
		"no title": {"kind": "walk", "title": " ", "occurred_on": "2026-01-01"}, "bad date": {"kind": "walk", "title": "x", "occurred_on": "soon"},
		"unknown event": {"kind": "walk", "title": "x", "occurred_on": "2026-01-01", "event_id": "00000000-0000-4000-8000-000000000000"}} {
		if r := e.call(t, ada, "POST", "/me/model-profile/portfolio", b); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := e.call(t, plain, "POST", "/me/model-profile/portfolio", map[string]any{"kind": "walk", "title": "x", "occurred_on": "2026-01-01"}); r.Status != 403 {
		t.Fatalf("no role portfolio: %d", r.Status)
	}
	var itemID string
	for i, kind := range []string{"walk", "walk", "shoot"} {
		r := e.call(t, ada, "POST", "/me/model-profile/portfolio", map[string]any{"kind": kind, "title": fmt.Sprintf("Item %d", i), "occurred_on": fmt.Sprintf("2026-0%d-10", i+1)})
		if r.Status != 201 || r.json(t)["kind"] != kind || r.json(t)["occurred_on"] != fmt.Sprintf("2026-0%d-10", i+1) {
			t.Fatalf("portfolio add: %d %s", r.Status, r.Body)
		}
		itemID = r.json(t)["id"].(string)
	}
	if r := e.call(t, kemi, "DELETE", "/me/model-profile/portfolio/"+itemID, nil); r.Status != 404 {
		t.Fatalf("delete another's item: %d", r.Status)
	}

	page := e.call(t, designer, "GET", "/models/"+ada.Username, nil).json(t)
	if page["walks_count"] != float64(2) || page["shoots_count"] != float64(1) || len(page["portfolio"].([]any)) != 3 || page["height_cm"] != float64(178) ||
		page["my_booking_open"] != true || page["tagged_posts_count"] != float64(0) || page["person"].(map[string]any)["username"] != ada.Username {
		t.Fatalf("model page: %v", page)
	}
	if first := page["portfolio"].([]any)[0].(map[string]any); first["id"] != itemID {
		t.Fatalf("newest portfolio item first: %v", page["portfolio"])
	}
	if p := e.call(t, plain, "GET", "/models/"+ada.Username, nil).json(t); p["my_booking_open"] != false {
		t.Fatalf("a plain account can't book: %v", p["my_booking_open"])
	}
	if r := e.call(t, ada, "DELETE", "/me/model-profile/portfolio/"+itemID, nil); r.Status != 204 {
		t.Fatalf("delete: %d", r.Status)
	}
	if p := e.call(t, ada, "GET", "/models/"+ada.Username, nil).json(t); p["my_booking_open"] != false || p["walks_count"] != float64(2) || p["shoots_count"] != float64(0) {
		t.Fatalf("own page after a delete: %v", p)
	}

	// Discovery hides minors and blocked pairs; a model who isn't bookable is listed, flagged.
	rows := list(t, e.call(t, plain, "GET", "/models", nil))
	names := map[string]map[string]any{}
	for _, m := range rows {
		names[m["person"].(map[string]any)["username"].(string)] = m
	}
	if names[ada.Username] == nil || names[kemi.Username] == nil || names[teen.Username] != nil || names[kemi.Username]["bookable"] != false {
		t.Fatalf("models: %v", names)
	}
	for _, m := range list(t, e.call(t, designer, "GET", "/models", nil)) {
		if m["person"].(map[string]any)["username"] == kemi.Username {
			t.Fatalf("a blocked pair is listed")
		}
	}
	if got := list(t, e.call(t, plain, "GET", "/models?city=lag", nil)); len(got) != 1 || got[0]["person"].(map[string]any)["username"] != ada.Username {
		t.Fatalf("city filter: %v", got)
	}
	if got := list(t, e.call(t, plain, "GET", "/models?q=fit", nil)); len(got) != 1 || got[0]["person"].(map[string]any)["username"] != kemi.Username {
		t.Fatalf("q filter: %v", got)
	}
	if r := e.call(t, plain, "GET", "/models/"+teen.Username, nil); r.Status != 404 {
		t.Fatalf("a minor's profile: %d", r.Status)
	}
	if r := e.call(t, teen, "GET", "/models/"+teen.Username, nil); r.Status != 200 {
		t.Fatalf("a minor reads their own: %d", r.Status)
	}
	if r := e.call(t, designer, "GET", "/models/"+kemi.Username, nil); r.Status != 404 {
		t.Fatalf("a blocked pair: %d", r.Status)
	}
	if r := e.call(t, plain, "GET", "/models/"+plain.Username, nil); r.Status != 404 {
		t.Fatalf("not a model: %d", r.Status)
	}
	// Turning the role off hides the profile.
	e.call(t, ada, "DELETE", "/me/roles/model", nil)
	if r := e.call(t, plain, "GET", "/models/"+ada.Username, nil); r.Status != 404 {
		t.Fatalf("a model who left: %d", r.Status)
	}
}

func TestModelBookings(t *testing.T) {
	e := socialSetup(t)
	ada := e.modelPerson(t, "ada", "18_plus")
	closed := e.modelPerson(t, "closed", "18_plus")
	teen := e.modelPerson(t, "teen", "13_17")
	designer := e.designer(t, "designer", true)
	org := e.organiser(t, "org", true)
	minorDesigner := e.designer(t, "minordes", false)
	plain := e.shopper(t, "plain")
	e.call(t, ada, "PUT", "/me/model-profile", map[string]any{"headline": "Runway"})
	e.call(t, closed, "PUT", "/me/model-profile", map[string]any{"bookable": false})
	e.call(t, teen, "PUT", "/me/model-profile", map[string]any{"headline": "New face"})
	book := func(who *service.Principal, username string, b map[string]any, key ...string) reply {
		return e.call(t, who, "POST", "/models/"+username+"/bookings", b, key...)
	}
	start := day(e, 10)

	if r := book(plain, ada.Username, map[string]any{"starts_on": start}); r.Status != 403 || r.detail(t, "reason") != "booker_required" {
		t.Fatalf("a plain account books: %d %s", r.Status, r.Body)
	}
	if r := book(minorDesigner, ada.Username, map[string]any{"starts_on": start}); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("a minor books: %d %s", r.Status, r.Body)
	}
	if r := book(designer, teen.Username, map[string]any{"starts_on": start}); r.Status != 404 {
		t.Fatalf("a minor model is never bookable: %d %s", r.Status, r.Body)
	}
	if r := book(designer, closed.Username, map[string]any{"starts_on": start}); r.Status != 409 || r.errCode(t) != "not_bookable" {
		t.Fatalf("not bookable: %d %s", r.Status, r.Body)
	}
	if r := book(designer, plain.Username, map[string]any{"starts_on": start}); r.Status != 404 {
		t.Fatalf("not a model: %d", r.Status)
	}
	for name, b := range map[string]map[string]any{"past": {"starts_on": day(e, -2)}, "no date": {}, "ends first": {"starts_on": start, "ends_on": day(e, 5)},
		"too long": {"starts_on": start, "ends_on": day(e, 60)}, "offer without a currency": {"starts_on": start, "rate_offer_minor": 100},
		"unknown currency": {"starts_on": start, "rate_offer_minor": 100, "currency": "ZZZ"}, "foreign event": {"starts_on": start, "event_id": "00000000-0000-4000-8000-000000000000"}} {
		if r := book(designer, ada.Username, b); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if r := book(designer, ada.Username, map[string]any{"starts_on": start}); r.Status != 201 {
		t.Fatalf("first: %d %s", r.Status, r.Body)
	}
	// start..start+2 for the designer is the first request; the repeat is refused.
	r1 := book(designer, ada.Username, map[string]any{"starts_on": day(e, 20), "ends_on": day(e, 22), "note": "Lookbook shoot", "rate_offer_minor": 5000000, "currency": "ngn"}, "Idempotency-Key", "bk-1")
	b1 := r1.json(t)
	if r1.Status != 201 || b1["state"] != "pending" || b1["note"] != "Lookbook shoot" || b1["rate_offer_minor"] != float64(5000000) || b1["currency"] != "NGN" ||
		b1["model"].(map[string]any)["username"] != ada.Username || b1["requester"].(map[string]any)["username"] != designer.Username || b1["event"] != nil {
		t.Fatalf("booking: %d %s", r1.Status, r1.Body)
	}
	if again := book(designer, ada.Username, map[string]any{"starts_on": day(e, 20), "ends_on": day(e, 22), "note": "Lookbook shoot", "rate_offer_minor": 5000000, "currency": "ngn"}, "Idempotency-Key", "bk-1"); again.json(t)["id"] != b1["id"] {
		t.Fatalf("replay made another booking: %s", again.Body)
	}
	if r := book(designer, ada.Username, map[string]any{"starts_on": day(e, 20), "ends_on": day(e, 22)}); r.Status != 409 || r.errCode(t) != "already_requested" {
		t.Fatalf("same dates twice: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, ada, "booking_request"); len(n) != 2 || !contains(n[0], designer.Username) {
		t.Fatalf("model notices: %v", n)
	}
	// An event of the requester's can ride along.
	ev := e.publishedEvent(t, org, e.clock.now().Add(20*24*time.Hour), nil)
	rOrg := book(org, ada.Username, map[string]any{"starts_on": day(e, 21), "ends_on": day(e, 23), "event_id": ev})
	if rOrg.Status != 201 || rOrg.json(t)["event"].(map[string]any)["id"] != ev {
		t.Fatalf("organiser booking: %d %s", rOrg.Status, rOrg.Body)
	}
	if r := book(designer, ada.Username, map[string]any{"starts_on": day(e, 40), "event_id": ev}); r.Status != 422 {
		t.Fatalf("another's event: %d %s", r.Status, r.Body)
	}

	// The model's inbox: only they answer; accepting re-checks the dates.
	pending := e.call(t, ada, "GET", "/me/bookings?as=model&state=pending", nil)
	if pending.Status != 200 || len(list(t, pending)) != 3 {
		t.Fatalf("model inbox: %d %s", pending.Status, pending.Body)
	}
	if mine := e.call(t, designer, "GET", "/me/bookings?as=requester", nil); len(list(t, mine)) != 2 {
		t.Fatalf("requester list: %s", mine.Body)
	}
	if bad := e.call(t, designer, "GET", "/me/bookings?as=other", nil); bad.Status != 422 {
		t.Fatalf("bad as: %d", bad.Status)
	}
	id1, id2 := b1["id"].(string), rOrg.json(t)["id"].(string)
	if r := e.call(t, designer, "POST", "/bookings/"+id1+"/accept", nil); r.Status != 404 {
		t.Fatalf("the requester accepts: %d", r.Status)
	}
	if r := e.call(t, plain, "POST", "/bookings/"+id1+"/accept", nil); r.Status != 404 {
		t.Fatalf("a stranger accepts: %d", r.Status)
	}
	if r := e.call(t, ada, "POST", "/bookings/"+id1+"/accept", nil); r.Status != 200 || r.json(t)["state"] != "accepted" {
		t.Fatalf("accept: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, designer, "booking_update"); len(n) != 1 || !contains(n[0], "accepted") {
		t.Fatalf("requester notice: %v", n)
	}
	if r := e.call(t, ada, "POST", "/bookings/"+id2+"/accept", nil); r.Status != 409 || r.errCode(t) != "date_taken" {
		t.Fatalf("overlapping accept: %d %s", r.Status, r.Body)
	}
	if r := book(org, ada.Username, map[string]any{"starts_on": day(e, 22)}); r.Status != 409 || r.errCode(t) != "date_taken" {
		t.Fatalf("overlapping request: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/bookings/"+id1+"/accept", nil); r.Status != 409 || r.errCode(t) != "booking_not_pending" {
		t.Fatalf("accept twice: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/bookings/"+id2+"/decline", nil); r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("decline: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/bookings/"+id2+"/cancel", nil); r.Status != 409 {
		t.Fatalf("cancel a declined booking: %d", r.Status)
	}
	// Either side cancels an accepted booking; the dates free up.
	if r := e.call(t, designer, "POST", "/bookings/"+id1+"/cancel", nil); r.Status != 200 || r.json(t)["state"] != "cancelled" {
		t.Fatalf("cancel: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, ada, "booking_update"); len(n) != 1 || !contains(n[0], "cancelled") {
		t.Fatalf("model cancel notice: %v", n)
	}
	if r := book(org, ada.Username, map[string]any{"starts_on": day(e, 22)}); r.Status != 201 {
		t.Fatalf("dates free again: %d %s", r.Status, r.Body)
	}
	if got := e.call(t, ada, "GET", "/me/bookings?state=accepted", nil); len(list(t, got)) != 0 {
		t.Fatalf("no accepted booking left: %s", got.Body)
	}
}

func TestModelTagsInLooks(t *testing.T) {
	g := glueSetup(t)
	ada, kemi := g.maker(t, "ada"), g.maker(t, "kemi")
	model1, model2, teen, plain := g.person(t, "mo"), g.person(t, "mt"), g.person(t, "teen"), g.person(t, "plain")
	foe := g.person(t, "foe")
	for _, who := range []*service.Principal{model1, model2, teen, foe} {
		if st, body := g.call(t, who, "PUT", "/me/roles/model", nil); st != 200 {
			t.Fatalf("model role: %d %v", st, body)
		}
	}
	for _, who := range []*service.Principal{model1, model2} {
		if st, body := g.call(t, who, "PUT", "/me/model-profile", map[string]any{"headline": "Runway"}); st != 200 {
			t.Fatalf("model profile: %d %v", st, body)
		}
	}
	g.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, teen.AccountID)
	g.call(t, ada, "POST", "/blocks/"+foe.Username, nil)
	look := g.post(t, ada, "Ivory set", 1)
	url := "/posts/" + look + "/model-tags"

	if st, _ := g.call(t, nil, "PUT", url, map[string]any{"usernames": []string{model1.Username}}); st != 401 {
		t.Fatalf("signed out: %d", st)
	}
	if st, body := g.call(t, kemi, "PUT", url, map[string]any{"usernames": []string{model1.Username}}); st != 403 {
		t.Fatalf("another designer tags: %d %v", st, body)
	}
	if st, _ := g.call(t, plain, "PUT", url, map[string]any{"usernames": []string{model1.Username}}); st != 403 {
		t.Fatalf("a plain account tags: %d", st)
	}
	for name, names := range map[string][]string{"not a model": {plain.Username}, "a minor model": {teen.Username}, "a blocked model": {foe.Username},
		"an unknown name": {"no.such"}, "the designer": {ada.Username}, "six models": {"a1", "a2", "a3", "a4", "a5", "a6"}} {
		if st, body := g.call(t, ada, "PUT", url, map[string]any{"usernames": names}); st != 422 {
			t.Fatalf("%s: %d %v", name, st, body)
		}
	}
	if g.count(t, `SELECT count(*) FROM post_tag WHERE post_id = $1`, look) != 0 {
		t.Fatalf("a refused set tagged somebody")
	}
	st, post := g.call(t, ada, "PUT", url, map[string]any{"usernames": []string{"@" + model1.Username, model2.Username, model1.Username}})
	tags, _ := post["model_tags"].([]any)
	got := map[any]bool{}
	for _, tg := range tags {
		got[tg.(map[string]any)["username"]] = true
	}
	if st != 200 || len(tags) != 2 || !got[model1.Username] || !got[model2.Username] {
		t.Fatalf("set: %d %v", st, post)
	}
	// The link data rides on the post wherever it is read.
	_, detail := g.call(t, plain, "GET", "/posts/"+look, nil)
	if got, _ := detail["model_tags"].([]any); len(got) != 2 {
		t.Fatalf("post detail: %v", detail)
	}
	_, profile := g.call(t, plain, "GET", "/profiles/"+ada.Username+"/posts", nil)
	if items := glueItems(t, profile); len(items) != 1 || len(items[0]["model_tags"].([]any)) != 2 {
		t.Fatalf("profile posts: %v", profile)
	}
	_, other := g.call(t, plain, "GET", "/posts/"+g.post(t, ada, "Untagged look", 2), nil)
	if got, ok := other["model_tags"].([]any); !ok || len(got) != 0 {
		t.Fatalf("an untagged look carries an empty list: %v", other["model_tags"])
	}
	// The model's pages: their tagged-posts and the count on their profile.
	_, tagged := g.call(t, plain, "GET", "/models/"+model1.Username+"/tagged-posts", nil)
	if items := glueItems(t, tagged); len(items) != 1 || items[0]["id"] != look {
		t.Fatalf("tagged posts: %v", tagged)
	}
	if _, pg := g.call(t, plain, "GET", "/models/"+model1.Username, nil); pg["tagged_posts_count"] != float64(1) {
		t.Fatalf("tagged_posts_count: %v", pg)
	}
	// A plain tag is not a model tag.
	plainTagged := g.post(t, ada, "Plain tag", 3)
	g.exec(t, `INSERT INTO post_tag (post_id, account_id) VALUES ($1, $2)`, plainTagged, model2.AccountID)
	if _, tagged = g.call(t, plain, "GET", "/models/"+model2.Username+"/tagged-posts", nil); len(glueItems(t, tagged)) != 1 {
		t.Fatalf("model tags only: %v", tagged)
	}
	if st, _ := g.call(t, plain, "GET", "/models/"+plain.Username+"/tagged-posts", nil); st != 404 {
		t.Fatalf("not a model: %d", st)
	}
	// Replacing the set drops a model; an empty set clears it.
	if st, post = g.call(t, ada, "PUT", url, map[string]any{"usernames": []string{model2.Username}}); st != 200 || len(post["model_tags"].([]any)) != 1 {
		t.Fatalf("replace: %d %v", st, post)
	}
	if st, _ := g.call(t, model1, "DELETE", url+"/me", nil); st != 404 {
		t.Fatalf("a dropped model has no tag to remove: %d", st)
	}
	if st, _ := g.call(t, model2, "DELETE", url+"/me", nil); st != 204 {
		t.Fatalf("remove own: %d", st)
	}
	if g.count(t, `SELECT count(*) FROM post_tag WHERE post_id = $1`, look) != 0 {
		t.Fatalf("tag still stored")
	}
	g.call(t, ada, "PUT", url, map[string]any{"usernames": []string{model1.Username}})
	if st, post = g.call(t, ada, "PUT", url, map[string]any{"usernames": []string{}}); st != 200 || len(post["model_tags"].([]any)) != 0 {
		t.Fatalf("clear: %d %v", st, post)
	}
}

func TestPortfolioPictureTicketIsForModels(t *testing.T) {
	e := socialSetup(t)
	ada := e.modelPerson(t, "ada", "18_plus")
	plain := e.shopper(t, "plain")
	body := map[string]any{"kind": "event_cover", "count": 1}
	if r := e.call(t, plain, "POST", "/media/tickets", body); r.Status != 403 {
		t.Fatalf("shopper ticket: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/media/tickets", body); r.Status != 201 {
		t.Fatalf("model ticket: %d %s", r.Status, r.Body)
	}
}
