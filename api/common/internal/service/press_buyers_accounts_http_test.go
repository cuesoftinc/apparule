package service_test

import (
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestVerificationQueueCarriesDetails(t *testing.T) {
	e := socialSetup(t)
	staff := e.staffUser(t, "staff")
	ada := e.adult(t, "ada")
	buyer := e.adult(t, "buyer")
	e.call(t, ada, "PUT", "/me/press-profile", map[string]any{"outlet": "Vogue Africa", "outlet_url": "https://example.com/vogue", "job_title": "Editor", "country": "Kenya", "bio": "Fashion desk."})
	e.call(t, ada, "POST", "/me/press-profile/verification", map[string]any{"note": "Staff page"})
	e.call(t, buyer, "PUT", "/me/buyer-profile", map[string]any{"store_name": "Zuri Boutique", "store_type": "boutique", "city": "Nairobi", "country": "Kenya", "website": "https://zuri.example.com", "about": "Contemporary fashion."})
	e.call(t, buyer, "POST", "/me/buyer-profile/verification", map[string]any{"evidence_url": "https://example.com/licence"})

	items, _ := e.call(t, staff, "GET", "/staff/verifications", nil).json(t)["items"].([]any)
	if len(items) != 2 {
		t.Fatalf("queue holds %d, want 2", len(items))
	}
	byKind := map[string]map[string]any{}
	for _, it := range items {
		m := it.(map[string]any)
		byKind[m["kind"].(string)] = m
	}
	pd := byKind["press"]["detail"].(map[string]any)
	if pd["url"] != "https://example.com/vogue" || pd["role"] != "Editor" || pd["country"] != "Kenya" || pd["about"] != "Fashion desk." {
		t.Fatalf("press detail: %v", pd)
	}
	bd := byKind["buyer"]["detail"].(map[string]any)
	if bd["url"] != "https://zuri.example.com" || bd["role"] != "boutique" || bd["city"] != "Nairobi" || bd["about"] != "Contemporary fashion." {
		t.Fatalf("buyer detail: %v", bd)
	}
	if byKind["buyer"]["verification"].(map[string]any)["evidence_url"] != "https://example.com/licence" {
		t.Fatalf("buyer evidence: %v", byKind["buyer"])
	}
}

func flag(m map[string]any, key string) bool {
	v, _ := m[key].(bool)
	return v
}

func TestVerifiedBadgesShowOnPeople(t *testing.T) {
	e := socialSetup(t)
	staff := e.staffUser(t, "staff")
	designer := e.designer(t, "maker", true)
	press := e.pressUser(t, "press")
	pending := e.pressUser(t, "pending")
	buyer := e.adult(t, "buyer")
	e.call(t, buyer, "PUT", "/me/buyer-profile", map[string]any{"store_name": "Zuri Boutique", "store_type": "boutique"})
	e.verified(t, staff, press, "press")
	e.verified(t, staff, buyer, "buyer")
	e.call(t, pending, "POST", "/me/press-profile/verification", map[string]any{"note": "asked"})
	post := e.lookPost(t, designer, "Gele gown", nil)

	for _, who := range []*service.Principal{press, pending, buyer} {
		if r := e.call(t, who, "POST", "/posts/"+post+"/comments", map[string]any{"body": "lovely work from " + who.Username}); r.Status != 201 {
			t.Fatalf("comment: %d %s", r.Status, r.Body)
		}
	}
	got := map[string]map[string]any{}
	for _, c := range e.call(t, designer, "GET", "/posts/"+post+"/comments", nil).json(t)["items"].([]any) {
		a := c.(map[string]any)["author"].(map[string]any)
		got[a["username"].(string)] = a
	}
	if !flag(got[press.Username], "press_verified") || flag(got[press.Username], "buyer_verified") {
		t.Fatalf("a verified journalist's comment: %v", got[press.Username])
	}
	if flag(got[pending.Username], "press_verified") {
		t.Fatalf("a pending journalist wears the badge: %v", got[pending.Username])
	}
	if !flag(got[buyer.Username], "buyer_verified") || flag(got[buyer.Username], "press_verified") {
		t.Fatalf("a verified buyer's comment: %v", got[buyer.Username])
	}

	// The comment just posted carries the badge too, and the profile page shows it.
	r := e.call(t, press, "POST", "/posts/"+post+"/comments", map[string]any{"body": "second"})
	if !flag(r.json(t)["author"].(map[string]any), "press_verified") {
		t.Fatalf("a posted comment: %s", r.Body)
	}
	prof := e.call(t, designer, "GET", "/profiles/"+press.Username, nil).json(t)["account"].(map[string]any)
	if !flag(prof, "press_verified") {
		t.Fatalf("profile: %v", prof)
	}
	if flag(e.call(t, designer, "GET", "/profiles/"+pending.Username, nil).json(t)["account"].(map[string]any), "press_verified") {
		t.Fatalf("a pending journalist's profile wears the badge")
	}
	if p := e.call(t, designer, "GET", "/press/"+press.Username, nil).json(t)["person"].(map[string]any); !flag(p, "press_verified") {
		t.Fatalf("public press page person: %v", p)
	}

	// Live chat names carry it.
	id := e.goLive(t, designer, "Runway")
	for _, who := range []*service.Principal{press, pending} {
		if r := e.call(t, who, "POST", "/live/"+id+"/comments", map[string]any{"body": "hello from " + who.Username}); r.Status != 201 {
			t.Fatalf("live comment: %d %s", r.Status, r.Body)
		}
	}
	chat := map[string]map[string]any{}
	for _, c := range e.call(t, designer, "GET", "/live/"+id+"/comments", nil).json(t)["items"].([]any) {
		a := c.(map[string]any)["author"].(map[string]any)
		chat[a["username"].(string)] = a
	}
	if !flag(chat[press.Username], "press_verified") || flag(chat[pending.Username], "press_verified") {
		t.Fatalf("live chat badges: %v", chat)
	}
}

func TestVerifiedPressEntersATicketedShowWithAnApprovedPass(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	staff := e.staffUser(t, "staff")
	stream, event := ticketedLive(t, e, host)

	approved := e.pressUser(t, "approved")
	e.verified(t, staff, approved, "press")
	pendingPass := e.pressUser(t, "pendingpass")
	e.verified(t, staff, pendingPass, "press")
	declined := e.pressUser(t, "declined")
	e.verified(t, staff, declined, "press")
	noPass := e.pressUser(t, "nopass")
	e.verified(t, staff, noPass, "press")
	unverified := e.pressUser(t, "unverified")
	fan := e.adult(t, "fan")

	var passes = map[*service.Principal]string{}
	for _, who := range []*service.Principal{approved, pendingPass, declined, unverified} {
		r := e.call(t, who, "POST", "/events/"+event+"/accreditations", map[string]any{"note": "Covering the show"})
		if r.Status != 201 {
			t.Fatalf("request: %d %s", r.Status, r.Body)
		}
		passes[who] = r.json(t)["id"].(string)
	}
	for who, decision := range map[*service.Principal]string{approved: "approve", declined: "decline", unverified: "approve"} {
		if r := e.call(t, host, "POST", "/accreditations/"+passes[who]+"/"+decision, map[string]any{"note": "Full"}); r.Status != 200 {
			t.Fatalf("%s: %d %s", decision, r.Status, r.Body)
		}
	}

	join := func(who *service.Principal) reply { return e.call(t, who, "POST", "/live/"+stream+"/join", nil) }
	if r := join(approved); r.Status != 200 || r.json(t)["playback"] == nil {
		t.Fatalf("verified press with an approved pass: %d %s", r.Status, r.Body)
	}
	for name, who := range map[string]*service.Principal{"pending pass": pendingPass, "declined pass": declined, "no pass": noPass, "not verified": unverified, "not press": fan} {
		if r := join(who); r.Status != 403 || r.detail(t, "reason") != "ticket_required" {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	// The chat and reactions follow the same door.
	if r := e.call(t, approved, "POST", "/live/"+stream+"/comments", map[string]any{"body": "Press in the room"}); r.Status != 201 {
		t.Fatalf("approved press comments: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, pendingPass, "GET", "/live/"+stream+"/comments", nil); r.Status != 403 {
		t.Fatalf("a pending pass reads the chat: %d", r.Status)
	}
	// A withdrawn pass shuts the door again.
	if r := e.call(t, approved, "DELETE", "/accreditations/"+passes[approved], nil); r.Status != 204 {
		t.Fatalf("withdraw: %d", r.Status)
	}
	if r := join(approved); r.Status != 403 {
		t.Fatalf("a withdrawn pass: %d", r.Status)
	}

	// The access route tells each journalist where they stand.
	access := func(who *service.Principal) map[string]any {
		t.Helper()
		r := e.call(t, who, "GET", "/live/"+stream+"/press-access", nil)
		if r.Status != 200 {
			t.Fatalf("press-access: %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	if a := access(noPass); a["state"] != "none" || a["can_request"] != true || a["verified"] != true || a["event_id"] != event {
		t.Fatalf("no pass: %v", a)
	}
	if a := access(pendingPass); a["state"] != "requested" || a["can_request"] != false {
		t.Fatalf("pending: %v", a)
	}
	if a := access(declined); a["state"] != "declined" || a["can_request"] != true || a["decision_note"] != "Full" {
		t.Fatalf("declined: %v", a)
	}
	if a := access(unverified); a["verified"] != false || a["can_request"] != false {
		t.Fatalf("unverified: %v", a)
	}
	if a := access(approved); a["state"] != "withdrawn" || a["can_request"] != true {
		t.Fatalf("withdrawn: %v", a)
	}
	if r := e.call(t, fan, "GET", "/live/"+stream+"/press-access", nil); r.Status != 403 || r.detail(t, "reason") != "press_required" {
		t.Fatalf("a non-press reads press access: %d %s", r.Status, r.Body)
	}
	free := e.goLive(t, e.designer(t, "freehost", true), "Free show")
	if r := e.call(t, noPass, "GET", "/live/"+free+"/press-access", nil); r.Status != 404 {
		t.Fatalf("a free show has no press access: %d", r.Status)
	}
}

func TestPressKitLookbookAndDownloadsAreForVerifiedPress(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	staff := e.staffUser(t, "staff")
	press := e.pressUser(t, "press")
	e.verified(t, staff, press, "press")
	pending := e.pressUser(t, "pending")
	reader := e.adult(t, "reader")

	kit := map[string]any{"bio": "Aso Oke house from Lagos.", "contact_name": "Ife", "contact_email": "press@example.com", "published": true}
	r := e.call(t, host, "PUT", "/me/press-kit", kit)
	id, _ := r.json(t)["id"].(string)
	if r.Status != 200 || id == "" {
		t.Fatalf("save: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "p1"), "kind": "poster"}); r.Status != 422 {
		t.Fatalf("an unknown kind: %d", r.Status)
	}
	if r := e.call(t, other, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, other, "x1"), "kind": "lookbook"}); r.Status != 404 {
		t.Fatalf("another designer adds a lookbook page: %d", r.Status)
	}
	photo := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "p2"), "caption": "Look 1"})
	page := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "p3"), "caption": "Spring lookbook, page 1", "kind": "lookbook"})
	if photo.Status != 201 || page.Status != 201 {
		t.Fatalf("add: %d %s / %d %s", photo.Status, photo.Body, page.Status, page.Body)
	}

	// The kit lists photos and lookbook pages apart.
	view := e.call(t, reader, "GET", "/designers/"+host.Username+"/press-kit", nil).json(t)
	if len(view["images"].([]any)) != 1 || len(view["lookbook"].([]any)) != 1 || view["downloadable"] != false {
		t.Fatalf("a reader's kit: %v", view)
	}
	if v := e.call(t, press, "GET", "/designers/"+host.Username+"/press-kit", nil).json(t); v["downloadable"] != true {
		t.Fatalf("a verified journalist's kit: %v", v)
	}

	// Downloads: verified press, the owner and staff only.
	dl := "/press-kits/" + id + "/downloads"
	for name, c := range map[string]struct {
		who    *service.Principal
		status int
		reason string
	}{
		"signed out":     {nil, 401, ""},
		"reader":         {reader, 403, "press_required"},
		"pending press":  {pending, 403, "press_unverified"},
		"other designer": {other, 403, "press_required"},
		"verified press": {press, 200, ""},
		"owner":          {host, 200, ""},
		"staff":          {staff, 200, ""},
	} {
		r := e.call(t, c.who, "GET", dl, nil)
		if r.Status != c.status || (c.reason != "" && r.detail(t, "reason") != c.reason) {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	out := e.call(t, press, "GET", dl, nil).json(t)
	files := out["files"].([]any)
	if out["kit_id"] != id || out["bio"] != "Aso Oke house from Lagos." || len(files) != 2 || out["expires_at"] == nil {
		t.Fatalf("bundle: %v", out)
	}
	first, second := files[0].(map[string]any), files[1].(map[string]any)
	if first["kind"] != "photo" || first["filename"] != "photo-01.jpg" || first["url"] == "" || second["kind"] != "lookbook" || second["filename"] != "lookbook-01.jpg" || second["caption"] != "Spring lookbook, page 1" {
		t.Fatalf("files: %v", files)
	}
	one := e.call(t, press, "GET", dl+"/"+second["id"].(string), nil)
	if one.Status != 200 || one.json(t)["id"] != second["id"] || one.json(t)["url"] != second["url"] {
		t.Fatalf("one file: %d %s", one.Status, one.Body)
	}
	if r := e.call(t, press, "GET", dl+"/00000000-0000-4000-8000-000000000009", nil); r.Status != 404 {
		t.Fatalf("a missing file: %d", r.Status)
	}
	if r := e.call(t, reader, "GET", dl+"/"+second["id"].(string), nil); r.Status != 403 {
		t.Fatalf("a reader fetches one file: %d", r.Status)
	}

	// An unpublished kit is the owner's alone, press included.
	kit["published"] = false
	e.call(t, host, "PUT", "/me/press-kit", kit)
	if r := e.call(t, press, "GET", dl, nil); r.Status != 404 {
		t.Fatalf("press downloads an unpublished kit: %d", r.Status)
	}
	if r := e.call(t, host, "GET", dl, nil); r.Status != 200 {
		t.Fatalf("the owner downloads an unpublished kit: %d", r.Status)
	}

	// Lookbook pages are capped apart from photos.
	for i := 1; i < 40; i++ {
		if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "lb"+string(rune('a'+i%26))+string(rune('a'+i/26))), "kind": "lookbook"}); r.Status != 201 {
			t.Fatalf("lookbook page %d: %d %s", i+1, r.Status, r.Body)
		}
	}
	if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "lbfull"), "kind": "lookbook"}); r.Status != 409 || r.errCode(t) != "kit_full" {
		t.Fatalf("the 41st lookbook page: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "phone")}); r.Status != 201 {
		t.Fatalf("a photo after a full lookbook: %d %s", r.Status, r.Body)
	}
}

type tradeEnv struct {
	*socialEnv
	designer, other, buyer, fan, staff *service.Principal
	a, b, usd, hidden, foreign         string
}

// tradeSetup is a designer with wholesale on (5 units and NGN 200,000 minimum), four priced looks and a verified buyer.
func tradeSetup(t *testing.T) *tradeEnv {
	t.Helper()
	e := socialSetup(t)
	x := &tradeEnv{socialEnv: e, designer: e.designer(t, "maker", true), other: e.designer(t, "other", true), buyer: e.adult(t, "buyer"), fan: e.adult(t, "fan"), staff: e.staffUser(t, "staff")}
	if r := e.call(t, x.designer, "PUT", "/me/wholesale", map[string]any{"enabled": true, "min_order_units": 5, "min_order_minor": 20000000, "currency": "NGN", "lead_time_days": 21}); r.Status != 200 {
		t.Fatalf("terms: %d %s", r.Status, r.Body)
	}
	price := func(who *service.Principal, caption, cur string, minor, minUnits int, visible bool) string {
		id := e.lookPost(t, who, caption, nil)
		if r := e.call(t, who, "PUT", "/me/wholesale/looks/"+id, map[string]any{"price_minor": minor, "currency": cur, "min_units": minUnits, "visible": visible}); r.Status != 204 && r.Status != 200 {
			t.Fatalf("price %s: %d %s", caption, r.Status, r.Body)
		}
		return id
	}
	x.a = price(x.designer, "Gele gown", "NGN", 4500000, 3, true)
	x.b = price(x.designer, "Aso oke set", "NGN", 2000000, 1, true)
	x.usd = price(x.designer, "Export cape", "USD", 12000, 1, true)
	x.hidden = price(x.designer, "Private sample", "NGN", 1000, 1, false)
	x.foreign = price(x.other, "Not mine", "NGN", 1000, 1, true)
	e.call(t, x.buyer, "PUT", "/me/buyer-profile", map[string]any{"store_name": "Zuri Boutique", "store_type": "boutique", "city": "Nairobi"})
	e.verified(t, x.staff, x.buyer, "buyer")
	return x
}

func (x *tradeEnv) line(post, size string, qty int) map[string]any {
	return map[string]any{"post_id": post, "size_label": size, "quantity": qty}
}

func TestWholesaleOrdersEnforceMinimumsAndPrices(t *testing.T) {
	x := tradeSetup(t)
	e := x.socialEnv
	path := "/designers/" + x.designer.Username + "/wholesale-orders"
	order := func(who *service.Principal, lines ...map[string]any) reply {
		return e.call(t, who, "POST", path, map[string]any{"note": "Spring restock", "lines": lines})
	}

	fresh := e.adult(t, "fresh")
	e.call(t, fresh, "PUT", "/me/buyer-profile", map[string]any{"store_name": "New Shop", "store_type": "retail_buyer"})
	if r := order(fresh, x.line(x.a, "M", 3)); r.Status != 403 || r.detail(t, "reason") != "buyer_unverified" {
		t.Fatalf("an unverified buyer: %d %s", r.Status, r.Body)
	}
	if r := order(x.fan, x.line(x.a, "M", 3)); r.Status != 403 || r.detail(t, "reason") != "buyer_required" {
		t.Fatalf("a non-buyer: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, nil, "POST", path, map[string]any{}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	bad := map[string][]map[string]any{
		"no lines":       {},
		"zero quantity":  {x.line(x.a, "M", 0)},
		"bad size":       {x.line(x.a, "<b>", 1)},
		"not a look":     {x.line("nope", "M", 1)},
		"foreign look":   {x.line(x.foreign, "M", 5)},
		"hidden look":    {x.line(x.hidden, "M", 5)},
		"mixed currency": {x.line(x.a, "M", 3), x.line(x.usd, "M", 3)},
	}
	for name, lines := range bad {
		if r := order(x.buyer, lines...); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}

	// The three minimums: per look, in units and in value.
	r := order(x.buyer, x.line(x.a, "M", 1), x.line(x.a, "L", 1), x.line(x.b, "S", 3))
	if r.Status != 422 || r.errCode(t) != "below_minimum" || r.detail(t, "post_id") != x.a || r.detail(t, "min_units") != float64(3) {
		t.Fatalf("below the look minimum: %d %s", r.Status, r.Body)
	}
	r = order(x.buyer, x.line(x.a, "M", 3), x.line(x.b, "S", 1))
	if r.Status != 422 || r.errCode(t) != "below_minimum" || r.detail(t, "min_order_units") != float64(5) || r.detail(t, "total_units") != float64(4) {
		t.Fatalf("below the order minimum in units: %d %s", r.Status, r.Body)
	}
	r = order(x.buyer, x.line(x.a, "M", 3), x.line(x.b, "S", 2))
	if r.Status != 422 || r.errCode(t) != "below_minimum" || r.detail(t, "min_order_minor") != float64(20000000) || r.detail(t, "total_minor") != float64(17500000) {
		t.Fatalf("below the order minimum in value: %d %s", r.Status, r.Body)
	}

	// A valid size run is priced by the designer's offer, never by the client; the same size twice adds up.
	body := map[string]any{"note": "Spring restock", "lines": []map[string]any{x.line(x.a, "M", 2), x.line(x.a, "M", 1), x.line(x.a, "L", 2), x.line(x.b, "S", 2)}}
	body["lines"].([]map[string]any)[0]["unit_price_minor"] = 1
	r = e.call(t, x.buyer, "POST", path, body)
	got := r.json(t)
	if r.Status != 201 || got["state"] != "requested" || got["as"] != "buyer" || got["currency"] != "NGN" || got["total_units"] != float64(7) || got["total_minor"] != float64(26500000) ||
		got["store_name"] != "Zuri Boutique" || len(got["lines"].([]any)) != 3 {
		t.Fatalf("order: %d %s", r.Status, r.Body)
	}
	first := got["lines"].([]any)[0].(map[string]any)
	if first["unit_price_minor"] != float64(4500000) && first["unit_price_minor"] != float64(2000000) {
		t.Fatalf("the client set a price: %v", first)
	}
	if n := e.count(t, `SELECT count(*) FROM wholesale_order_line WHERE unit_price_minor = 1`); n != 0 {
		t.Fatalf("a client price reached the table")
	}
	if got := e.notes(t, x.designer, "wholesale_order"); len(got) != 1 || !strings.Contains(got[0], "Zuri Boutique") || !strings.Contains(got[0], "7 units") {
		t.Fatalf("the designer's notice: %v", got)
	}
	// A blocked pair and a wholesale switched off take no order.
	e.block(t, x.designer, x.buyer)
	if r := order(x.buyer, x.line(x.a, "M", 5)); r.Status != 404 {
		t.Fatalf("a blocked buyer: %d", r.Status)
	}
}

func TestWholesaleOrderLifecycle(t *testing.T) {
	x := tradeSetup(t)
	e := x.socialEnv
	place := func() map[string]any {
		t.Helper()
		r := e.call(t, x.buyer, "POST", "/designers/"+x.designer.Username+"/wholesale-orders", map[string]any{"note": "Restock", "lines": []map[string]any{x.line(x.a, "M", 3), x.line(x.b, "S", 4)}})
		if r.Status != 201 {
			t.Fatalf("place: %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	act := func(who *service.Principal, id, verb string, body map[string]any) reply {
		return e.call(t, who, "POST", "/wholesale-orders/"+id+"/"+verb, body)
	}

	// The buyer can take an order back before it is accepted, and the designer is told.
	o := place()
	id := o["id"].(string)
	if r := act(x.designer, id, "cancel", nil); r.Status != 403 || r.detail(t, "reason") != "buyer_only" {
		t.Fatalf("the designer cancels: %d %s", r.Status, r.Body)
	}
	if r := act(x.buyer, id, "cancel", nil); r.Status != 200 || r.json(t)["state"] != "cancelled" || r.json(t)["cancelled_at"] == nil {
		t.Fatalf("cancel: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, id, "accept", map[string]any{}); r.Status != 409 || r.errCode(t) != "order_state" {
		t.Fatalf("accepting a cancelled order: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, x.designer, "wholesale_order"); len(got) != 2 || !strings.Contains(got[0]+got[1], "cancelled") {
		t.Fatalf("the cancel notice: %v", got)
	}

	// Decline needs a reason; a stranger sees nothing.
	o = place()
	id = o["id"].(string)
	if r := e.call(t, x.fan, "GET", "/wholesale-orders/"+id, nil); r.Status != 404 {
		t.Fatalf("a stranger reads the order: %d", r.Status)
	}
	if r := act(x.other, id, "accept", map[string]any{}); r.Status != 404 {
		t.Fatalf("another designer accepts: %d", r.Status)
	}
	if r := act(x.designer, id, "decline", map[string]any{}); r.Status != 422 {
		t.Fatalf("a decline with no reason: %d", r.Status)
	}
	if r := act(x.designer, id, "decline", map[string]any{"note": "Out of fabric"}); r.Status != 200 || r.json(t)["state"] != "declined" || r.json(t)["decision_note"] != "Out of fabric" {
		t.Fatalf("decline: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, x.buyer, "wholesale_order_decision"); len(got) != 1 || !strings.Contains(got[0], "Out of fabric") {
		t.Fatalf("the decline notice: %v", got)
	}
	if r := act(x.buyer, id, "cancel", nil); r.Status != 409 {
		t.Fatalf("cancelling a declined order: %d", r.Status)
	}

	// Accept confirms or adjusts the unit prices and sets the lead time; after that the buyer cannot cancel.
	o = place()
	id = o["id"].(string)
	lines := o["lines"].([]any)
	adjusted := lines[0].(map[string]any)["id"].(string)
	if r := act(x.buyer, id, "accept", map[string]any{}); r.Status != 403 || r.detail(t, "reason") != "designer_only" {
		t.Fatalf("the buyer accepts: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, id, "accept", map[string]any{"lead_time_days": 400}); r.Status != 422 {
		t.Fatalf("a lead time of 400 days: %d", r.Status)
	}
	if r := act(x.designer, id, "accept", map[string]any{"lines": []map[string]any{{"line_id": "00000000-0000-4000-8000-000000000001", "unit_price_minor": 5}}}); r.Status != 422 {
		t.Fatalf("a line of another order: %d", r.Status)
	}
	r := act(x.designer, id, "accept", map[string]any{"note": "Welcome", "lead_time_days": 14, "lines": []map[string]any{{"line_id": adjusted, "unit_price_minor": 4000000}}})
	got := r.json(t)
	if r.Status != 200 || got["state"] != "accepted" || got["lead_time_days"] != float64(14) || got["decision_note"] != "Welcome" {
		t.Fatalf("accept: %d %s", r.Status, r.Body)
	}
	var adjustedLine, confirmedLine map[string]any
	for _, l := range got["lines"].([]any) {
		m := l.(map[string]any)
		if m["id"] == adjusted {
			adjustedLine = m
		} else {
			confirmedLine = m
		}
	}
	if adjustedLine["accepted_unit_price_minor"] != float64(4000000) || adjustedLine["unit_price_minor"] != float64(4500000) || confirmedLine["accepted_unit_price_minor"] != confirmedLine["unit_price_minor"] {
		t.Fatalf("accepted prices: %v / %v", adjustedLine, confirmedLine)
	}
	if got["total_minor"] != float64(4000000*3+2000000*4) {
		t.Fatalf("the total follows the accepted prices: %v", got["total_minor"])
	}
	if got := e.notes(t, x.buyer, "wholesale_order_decision"); len(got) != 2 {
		t.Fatalf("the accept notice: %v", got)
	}
	if r := act(x.buyer, id, "cancel", nil); r.Status != 409 || r.errCode(t) != "order_state" {
		t.Fatalf("cancelling an accepted order: %d %s", r.Status, r.Body)
	}
	if r := act(x.buyer, id, "fulfill", nil); r.Status != 403 {
		t.Fatalf("the buyer fulfils: %d", r.Status)
	}
	if r := act(x.designer, id, "fulfill", nil); r.Status != 200 || r.json(t)["state"] != "fulfilled" || r.json(t)["fulfilled_at"] == nil {
		t.Fatalf("fulfil: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, id, "fulfill", nil); r.Status != 409 {
		t.Fatalf("fulfilling twice: %d", r.Status)
	}

	// Both sides list their orders; the state filter and the side filter narrow them.
	mine := e.call(t, x.buyer, "GET", "/me/wholesale-orders?as=buyer", nil).json(t)["items"].([]any)
	theirs := e.call(t, x.designer, "GET", "/me/wholesale-orders?as=designer&state=fulfilled", nil).json(t)["items"].([]any)
	if len(mine) != 3 || len(theirs) != 1 || theirs[0].(map[string]any)["as"] != "designer" || theirs[0].(map[string]any)["buyer"].(map[string]any)["username"] != x.buyer.Username {
		t.Fatalf("lists: %d buyer orders, %d fulfilled designer orders", len(mine), len(theirs))
	}
	if n := len(e.call(t, x.designer, "GET", "/me/wholesale-orders?as=buyer", nil).json(t)["items"].([]any)); n != 0 {
		t.Fatalf("the designer as a buyer sees %d orders", n)
	}
	if r := e.call(t, x.buyer, "GET", "/me/wholesale-orders?state=paid", nil); r.Status != 422 {
		t.Fatalf("an unknown state: %d", r.Status)
	}
}

func TestSampleRequests(t *testing.T) {
	x := tradeSetup(t)
	e := x.socialEnv
	path := "/designers/" + x.designer.Username + "/sample-requests"
	ask := func(who *service.Principal, post, size string) reply {
		return e.call(t, who, "POST", path, map[string]any{"post_id": post, "size_label": size, "note": "For the autumn buy"})
	}
	fresh := e.adult(t, "fresh")
	e.call(t, fresh, "PUT", "/me/buyer-profile", map[string]any{"store_name": "New Shop", "store_type": "retail_buyer"})
	if r := ask(fresh, x.a, "M"); r.Status != 403 || r.detail(t, "reason") != "buyer_unverified" {
		t.Fatalf("an unverified buyer: %d %s", r.Status, r.Body)
	}
	if r := ask(x.fan, x.a, "M"); r.Status != 403 {
		t.Fatalf("a non-buyer: %d", r.Status)
	}
	for name, post := range map[string]string{"foreign look": x.foreign, "hidden look": x.hidden, "not a look": "nope"} {
		if r := ask(x.buyer, post, "M"); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	r := ask(x.buyer, x.a, "M")
	got := r.json(t)
	if r.Status != 201 || got["state"] != "requested" || got["caption"] != "Gele gown" || got["size_label"] != "M" || got["as"] != "buyer" {
		t.Fatalf("sample: %d %s", r.Status, r.Body)
	}
	id := got["id"].(string)
	if r := ask(x.buyer, x.a, "M"); r.Status != 409 || r.errCode(t) != "sample_open" {
		t.Fatalf("asking twice: %d %s", r.Status, r.Body)
	}
	if r := ask(x.buyer, x.a, "L"); r.Status != 201 {
		t.Fatalf("another size: %d", r.Status)
	}
	if n := e.notes(t, x.designer, "sample_request"); len(n) != 2 || !strings.Contains(n[0]+n[1], "Gele gown") {
		t.Fatalf("designer notices: %v", n)
	}

	act := func(who *service.Principal, verb string, body map[string]any) reply {
		return e.call(t, who, "POST", "/sample-requests/"+id+"/"+verb, body)
	}
	if r := act(x.buyer, "approve", nil); r.Status != 403 || r.detail(t, "reason") != "designer_only" {
		t.Fatalf("the buyer approves: %d %s", r.Status, r.Body)
	}
	if r := act(x.fan, "approve", nil); r.Status != 404 {
		t.Fatalf("a stranger approves: %d", r.Status)
	}
	if r := act(x.designer, "ship", map[string]any{"note": "DHL 123"}); r.Status != 409 || r.errCode(t) != "sample_state" {
		t.Fatalf("shipping before approving: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, "approve", map[string]any{"note": "One week"}); r.Status != 200 || r.json(t)["state"] != "approved" || r.json(t)["decided_at"] == nil {
		t.Fatalf("approve: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, "ship", map[string]any{"note": "DHL 123"}); r.Status != 200 || r.json(t)["state"] != "shipped" || r.json(t)["shipped_at"] == nil || r.json(t)["decision_note"] != "DHL 123" {
		t.Fatalf("ship: %d %s", r.Status, r.Body)
	}
	if n := e.notes(t, x.buyer, "sample_decision"); len(n) != 2 {
		t.Fatalf("buyer notices: %v", n)
	}
	// A declined request needs a reason, and a shipped one is closed.
	other := ask(x.buyer, x.b, "S").json(t)["id"].(string)
	if r := e.call(t, x.designer, "POST", "/sample-requests/"+other+"/decline", map[string]any{}); r.Status != 422 {
		t.Fatalf("a decline with no reason: %d", r.Status)
	}
	if r := e.call(t, x.designer, "POST", "/sample-requests/"+other+"/decline", map[string]any{"note": "Only one left"}); r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("decline: %d %s", r.Status, r.Body)
	}
	if r := act(x.designer, "decline", map[string]any{"note": "too late"}); r.Status != 409 {
		t.Fatalf("declining a shipped sample: %d", r.Status)
	}
	// A declined size can be asked for again.
	if r := ask(x.buyer, x.b, "S"); r.Status != 201 {
		t.Fatalf("asking again after a decline: %d %s", r.Status, r.Body)
	}
	mine := e.call(t, x.buyer, "GET", "/me/sample-requests?as=buyer", nil).json(t)["items"].([]any)
	open := e.call(t, x.designer, "GET", "/me/sample-requests?as=designer&state=requested", nil).json(t)["items"].([]any)
	if len(mine) != 4 || len(open) != 2 {
		t.Fatalf("lists: %d and %d", len(mine), len(open))
	}
}

func TestLineSheetCSVIsForAVerifiedBuyer(t *testing.T) {
	x := tradeSetup(t)
	e := x.socialEnv
	path := "/designers/" + x.designer.Username + "/wholesale/line-sheet.csv"
	e.call(t, x.designer, "PUT", "/me/wholesale/looks/"+x.b, map[string]any{"price_minor": 2000050, "currency": "NGN", "min_units": 1})
	e.exec(t, `UPDATE post SET caption = '=HYPERLINK("http://x")' WHERE id = $1`, x.b)
	fresh := e.adult(t, "fresh")
	e.call(t, fresh, "PUT", "/me/buyer-profile", map[string]any{"store_name": "New Shop", "store_type": "retail_buyer"})
	if r := e.call(t, fresh, "GET", path, nil); r.Status != 403 || r.detail(t, "reason") != "buyer_unverified" {
		t.Fatalf("an unverified buyer: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, x.fan, "GET", path, nil); r.Status != 403 {
		t.Fatalf("a non-buyer: %d", r.Status)
	}
	r := e.call(t, x.buyer, "GET", path, nil)
	if r.Status != 200 || !strings.HasPrefix(r.Header.Get("Content-Type"), "text/csv") || !strings.Contains(r.Header.Get("Content-Disposition"), "attachment") {
		t.Fatalf("csv: %d %v %s", r.Status, r.Header, r.Body)
	}
	lines := strings.Split(strings.TrimSpace(string(r.Body)), "\n")
	if lines[0] != "Look,Caption,Wholesale Price,Currency,Minimum Units" || len(lines) != 4 {
		t.Fatalf("csv: %q", lines)
	}
	body := string(r.Body)
	if !strings.Contains(body, "Gele gown,45000.00,NGN,3") || !strings.Contains(body, "20000.50,NGN,1") || strings.Contains(body, ",=HYPERLINK") || strings.Contains(body, "Private sample") {
		t.Fatalf("rows: %q", body)
	}
	if !strings.Contains(body, `'=HYPERLINK`) {
		t.Fatalf("a caption that reads as a formula is not neutralised: %q", body)
	}
	if r := e.call(t, x.designer, "GET", path, nil); r.Status != 200 || !strings.Contains(string(r.Body), "Private sample") {
		t.Fatalf("the designer's own sheet: %d %s", r.Status, r.Body)
	}
	e.call(t, x.designer, "PUT", "/me/wholesale", map[string]any{"enabled": false, "min_order_units": 5, "lead_time_days": 21})
	if r := e.call(t, x.buyer, "GET", path, nil); r.Status != 404 {
		t.Fatalf("wholesale off: %d", r.Status)
	}
}

func TestVerificationAndAccreditationDecisionsAreEmailed(t *testing.T) {
	e := socialSetup(t)
	staff := e.staffUser(t, "staff")
	host := e.designer(t, "host", true)
	press := e.pressUser(t, "press")
	ev := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)

	e.call(t, press, "POST", "/me/press-profile/verification", map[string]any{"note": "Staff page"})
	e.call(t, staff, "POST", "/staff/verifications/press/"+press.Username, map[string]any{"decision": "approve"})
	acc := e.call(t, press, "POST", "/events/"+ev+"/accreditations", map[string]any{}).json(t)["id"].(string)
	e.call(t, host, "POST", "/accreditations/"+acc+"/approve", nil)

	// The request to the host is in-app only; both decisions carry the journalist's address.
	sent := map[string][]string{}
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
		r, _ := m["recipient"].(map[string]any)
		email, _ := r["email"].(string)
		sent[m["kind"].(string)] = append(sent[m["kind"].(string)], email)
	}
	want := "press@example.com"
	if got := sent["press_verification"]; len(got) != 1 || got[0] != want {
		t.Fatalf("the verification email: %v (want %s)", sent, want)
	}
	if got := sent["press_accreditation_decision"]; len(got) != 1 || got[0] != want {
		t.Fatalf("the accreditation email: %v (want %s)", sent, want)
	}
	if got := sent["press_accreditation_request"]; len(got) != 1 || got[0] != "" {
		t.Fatalf("the host's request notice is not in-app only: %v", sent)
	}
}

func TestCapabilitiesReportPressBuyers(t *testing.T) {
	e := socialSetup(t)
	r := e.call(t, nil, "GET", "/capabilities", nil)
	if r.Status != 200 || r.json(t)["press_buyers"] != true {
		t.Fatalf("capabilities: %d %s", r.Status, r.Body)
	}
}

func TestKitDownloadsApplyTheGatesOfTheKitReaders(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	staff := e.staffUser(t, "staff")
	press := e.pressUser(t, "press")
	e.verified(t, staff, press, "press")
	blocked := e.pressUser(t, "blocked")
	e.verified(t, staff, blocked, "press")

	kit := map[string]any{"bio": "House bio.", "published": true}
	id := e.call(t, host, "PUT", "/me/press-kit", kit).json(t)["id"].(string)
	if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "g1")}); r.Status != 201 {
		t.Fatalf("add image: %d %s", r.Status, r.Body)
	}
	dl := "/press-kits/" + id + "/downloads"
	if r := e.call(t, press, "GET", dl, nil); r.Status != 200 || len(r.json(t)["files"].([]any)) != 1 {
		t.Fatalf("the happy path: %d %s", r.Status, r.Body)
	}

	// A press account the designer blocked, in either direction, cannot fetch by id.
	e.block(t, host, blocked)
	for _, path := range []string{dl, dl + "/" + e.call(t, host, "GET", dl, nil).json(t)["files"].([]any)[0].(map[string]any)["id"].(string)} {
		if r := e.call(t, blocked, "GET", path, nil); r.Status != 404 {
			t.Fatalf("a blocked journalist at %s: %d %s", path, r.Status, r.Body)
		}
	}

	// A suspended designer's kit is gone for press, still there for staff.
	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, host.AccountID)
	if r := e.call(t, press, "GET", dl, nil); r.Status != 404 {
		t.Fatalf("a suspended designer's kit: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, host.AccountID)
	if r := e.call(t, press, "GET", dl, nil); r.Status != 200 {
		t.Fatalf("a restored designer's kit: %d", r.Status)
	}

	// An event's kit follows the event: a draft or a hidden event gives press nothing.
	ev := e.newEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	evKit := e.call(t, host, "PUT", "/events/"+ev+"/press-kit", kit).json(t)["id"].(string)
	if r := e.call(t, host, "POST", "/press-kits/"+evKit+"/images", map[string]any{"media_id": e.tmpMedia(t, host, "g2")}); r.Status != 201 {
		t.Fatalf("add event image: %d %s", r.Status, r.Body)
	}
	evDl := "/press-kits/" + evKit + "/downloads"
	if r := e.call(t, press, "GET", evDl, nil); r.Status != 404 {
		t.Fatalf("a draft event's kit: %d %s", r.Status, r.Body)
	}
	e.publish(t, host, ev)
	if r := e.call(t, press, "GET", evDl, nil); r.Status != 200 || len(r.json(t)["files"].([]any)) != 1 {
		t.Fatalf("a published event's kit: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE event SET hidden_by_moderation = true WHERE id = $1`, ev)
	if r := e.call(t, press, "GET", evDl, nil); r.Status != 404 {
		t.Fatalf("a hidden event's kit: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "GET", evDl, nil); r.Status != 200 {
		t.Fatalf("the host's own hidden event kit: %d", r.Status)
	}
}
