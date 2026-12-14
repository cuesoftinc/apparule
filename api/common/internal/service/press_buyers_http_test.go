package service_test

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (s *socialEnv) adult(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := s.shopper(t, name)
	s.band(t, p, "18_plus")
	return s.refresh(t, p)
}

func (s *socialEnv) pressUser(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := s.adult(t, name)
	r := s.call(t, p, "PUT", "/me/press-profile", map[string]any{"outlet": "Vogue Africa", "outlet_url": "https://example.com/vogue", "job_title": "Editor", "country": "Kenya"})
	if r.Status != 200 {
		t.Fatalf("press profile: %d %s", r.Status, r.Body)
	}
	return p
}

func (s *socialEnv) staffUser(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := s.shopper(t, name)
	s.makeStaff(t, p)
	return s.refresh(t, p)
}

func (s *socialEnv) verified(t *testing.T, staff, who *service.Principal, kind string) {
	t.Helper()
	r := s.call(t, who, "POST", "/me/"+kind+"-profile/verification", map[string]any{"evidence_url": "https://example.com/proof"})
	if r.Status != 200 {
		t.Fatalf("%s verification request: %d %s", kind, r.Status, r.Body)
	}
	if r := s.call(t, staff, "POST", "/staff/verifications/"+kind+"/"+who.Username, map[string]any{"decision": "approve"}); r.Status != 200 {
		t.Fatalf("%s approval: %d %s", kind, r.Status, r.Body)
	}
}

func (s *socialEnv) tmpMedia(t *testing.T, owner *service.Principal, name string) string {
	t.Helper()
	var id string
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		batch, err := repository.InsertMediaBatch(ctx, tx, owner.AccountID, "event_cover", nil)
		if err != nil {
			return err
		}
		if _, err := repository.FillMediaBatch(ctx, tx, batch, []repository.MediaRow{{AccountID: owner.AccountID, Kind: "event_cover", Key: "apparule/test/tmp/" + name + ".jpg", Width: 1200, Height: 800, Size: 5}}); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT id FROM media WHERE batch_id = $1`, batch).Scan(&id)
	})
	s.store.objects["apparule/test/tmp/"+name+".jpg"] = []byte("jpeg")
	return id
}

func hasRole(t *testing.T, r reply, role string) bool {
	t.Helper()
	roles, _ := r.json(t)["roles"].([]any)
	for _, v := range roles {
		if v == role {
			return true
		}
	}
	return false
}

func TestPressProfileVerificationAndBadge(t *testing.T) {
	e := socialSetup(t)
	minor := e.shopper(t, "minor")
	ada := e.adult(t, "ada")
	staff := e.staffUser(t, "staff")
	body := map[string]any{"outlet": "  Vogue Africa ", "outlet_url": "https://example.com/vogue", "job_title": "Editor", "country": "Kenya", "bio": "Fashion desk."}

	if r := e.call(t, nil, "PUT", "/me/press-profile", body); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, minor, "PUT", "/me/press-profile", body); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("a minor turns on press: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "GET", "/me/press-profile", nil); r.Status != 403 || r.detail(t, "reason") != "press_required" {
		t.Fatalf("a non-press reads the profile: %d %s", r.Status, r.Body)
	}
	for name, bad := range map[string]map[string]any{"no outlet": {"outlet": " "}, "bad url": {"outlet": "X", "outlet_url": "ftp://x"}, "long bio": {"outlet": "X", "bio": strings.Repeat("a", 601)}} {
		if r := e.call(t, ada, "PUT", "/me/press-profile", bad); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	r := e.call(t, ada, "PUT", "/me/press-profile", body)
	v := r.json(t)["verification"].(map[string]any)
	if r.Status != 200 || r.json(t)["outlet"] != "Vogue Africa" || v["status"] != "unverified" || v["badge"] != false {
		t.Fatalf("press profile: %d %s", r.Status, r.Body)
	}
	if !hasRole(t, e.call(t, ada, "GET", "/me", nil), "press") {
		t.Fatalf("/me lists no press role")
	}

	// A request needs something staff can check, runs once, and only staff decide it.
	if r := e.call(t, ada, "POST", "/me/press-profile/verification", map[string]any{}); r.Status != 422 {
		t.Fatalf("empty evidence: %d", r.Status)
	}
	if r := e.call(t, ada, "POST", "/me/press-profile/verification", map[string]any{"evidence_url": "https://example.com/staff-page", "note": "Staff page"}); r.Status != 200 ||
		r.json(t)["verification"].(map[string]any)["status"] != "pending" {
		t.Fatalf("request: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/me/press-profile/verification", map[string]any{"note": "again"}); r.Status != 409 || r.errCode(t) != "verification_not_open" {
		t.Fatalf("second request: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "approve"}); r.Status != 403 {
		t.Fatalf("a journalist approves herself: %d", r.Status)
	}
	if r := e.call(t, ada, "GET", "/staff/verifications", nil); r.Status != 403 {
		t.Fatalf("a journalist reads the queue: %d", r.Status)
	}
	q := e.call(t, staff, "GET", "/staff/verifications?kind=press", nil)
	items, _ := q.json(t)["items"].([]any)
	if q.Status != 200 || len(items) != 1 || items[0].(map[string]any)["name"] != "Vogue Africa" {
		t.Fatalf("queue: %d %s", q.Status, q.Body)
	}
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "reject"}); r.Status != 422 {
		t.Fatalf("a rejection with no reason: %d", r.Status)
	}
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "reject", "note": "The page does not list you"}); r.Status != 200 {
		t.Fatalf("reject: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, ada, "press_verification"); len(got) != 1 || !strings.Contains(got[0], "not approved") {
		t.Fatalf("rejection notice: %v", got)
	}
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "approve"}); r.Status != 409 {
		t.Fatalf("deciding twice: %d", r.Status)
	}
	e.verified(t, staff, ada, "press")
	r = e.call(t, ada, "GET", "/me/press-profile", nil)
	if v := r.json(t)["verification"].(map[string]any); v["status"] != "verified" || v["badge"] != true {
		t.Fatalf("badge: %s", r.Body)
	}

	// A change while a request is pending cancels it; an approval needs the outlet the request was made for.
	fresh := e.adult(t, "fresh")
	e.call(t, fresh, "PUT", "/me/press-profile", map[string]any{"outlet": "Real Paper"})
	e.call(t, fresh, "POST", "/me/press-profile/verification", map[string]any{"note": "staff page"})
	e.call(t, fresh, "PUT", "/me/press-profile", map[string]any{"outlet": "Other Paper"})
	if r := e.call(t, fresh, "GET", "/me/press-profile", nil); r.json(t)["verification"].(map[string]any)["status"] != "unverified" {
		t.Fatalf("an outlet change left the request pending: %s", r.Body)
	}
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+fresh.Username, map[string]any{"decision": "approve"}); r.Status != 409 {
		t.Fatalf("approving a cancelled request: %d", r.Status)
	}
	e.call(t, fresh, "POST", "/me/press-profile/verification", map[string]any{"note": "staff page"})
	e.exec(t, `UPDATE press_profile SET outlet = 'Swapped Paper' WHERE account_id = $1`, fresh.AccountID)
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+fresh.Username, map[string]any{"decision": "approve"}); r.Status != 409 {
		t.Fatalf("approving for an outlet that changed under the request: %d", r.Status)
	}

	// The public page shows the outlet and the badge, never the evidence.
	pub := e.call(t, minor, "GET", "/press/"+ada.Username, nil)
	pv := pub.json(t)["verification"].(map[string]any)
	if pub.Status != 200 || pv["badge"] != true || pv["evidence_url"] != nil || pv["decision_note"] != nil {
		t.Fatalf("public press page: %d %s", pub.Status, pub.Body)
	}
	if r := e.call(t, ada, "GET", "/press/"+minor.Username, nil); r.Status != 404 {
		t.Fatalf("a non-press page: %d", r.Status)
	}

	// Changing the outlet takes the badge back; the same outlet keeps it.
	body["bio"] = "A new bio."
	if r := e.call(t, ada, "PUT", "/me/press-profile", body); r.json(t)["verification"].(map[string]any)["badge"] != true {
		t.Fatalf("a bio edit lost the badge: %s", r.Body)
	}
	body["outlet"] = "Another Paper"
	if r := e.call(t, ada, "PUT", "/me/press-profile", body); r.json(t)["verification"].(map[string]any)["status"] != "unverified" {
		t.Fatalf("a new outlet kept the badge: %s", r.Body)
	}

	// Leaving drops the role and keeps the details for a return.
	if r := e.call(t, ada, "DELETE", "/me/press-profile", nil); r.Status != 204 {
		t.Fatalf("leave: %d", r.Status)
	}
	if hasRole(t, e.call(t, ada, "GET", "/me", nil), "press") {
		t.Fatalf("the press role stayed")
	}
	if r := e.call(t, ada, "GET", "/me/press-profile", nil); r.Status != 403 {
		t.Fatalf("a former journalist reads the profile: %d", r.Status)
	}
	if n := e.count(t, `SELECT count(*) FROM press_profile WHERE account_id = $1`, ada.AccountID); n != 1 {
		t.Fatalf("details kept: %d", n)
	}
}

func TestPressAccreditationForAnEvent(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	press := e.pressUser(t, "press")
	shopper := e.adult(t, "shopper")
	staff := e.staffUser(t, "staff")
	ev := e.publishedEvent(t, host, now.Add(48*time.Hour), nil)

	if r := e.call(t, shopper, "POST", "/events/"+ev+"/accreditations", map[string]any{}); r.Status != 403 || r.detail(t, "reason") != "press_required" {
		t.Fatalf("a non-press asks: %d %s", r.Status, r.Body)
	}
	draft := e.newEvent(t, host, now.Add(72*time.Hour), nil)
	if r := e.call(t, press, "POST", "/events/"+draft+"/accreditations", map[string]any{}); r.Status != 404 {
		t.Fatalf("a draft event: %d", r.Status)
	}
	r := e.call(t, press, "POST", "/events/"+ev+"/accreditations", map[string]any{"note": "Covering for the March issue"})
	acc := r.json(t)
	if r.Status != 201 || acc["state"] != "requested" || acc["pass_code"] != nil || acc["note"] != "Covering for the March issue" {
		t.Fatalf("request: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, host, "press_accreditation_request"); len(got) != 1 || !strings.Contains(got[0], "Vogue Africa") {
		t.Fatalf("the host notice: %v", got)
	}
	if r := e.call(t, press, "POST", "/events/"+ev+"/accreditations", map[string]any{}); r.Status != 409 {
		t.Fatalf("asking twice: %d", r.Status)
	}
	id := acc["id"].(string)

	// Only the host (and staff) read the requests and decide them.
	if r := e.call(t, other, "GET", "/events/"+ev+"/accreditations", nil); r.Status != 404 {
		t.Fatalf("another designer reads the list: %d", r.Status)
	}
	if r := e.call(t, press, "POST", "/accreditations/"+id+"/approve", map[string]any{}); r.Status != 404 {
		t.Fatalf("the journalist approves herself: %d", r.Status)
	}
	if r := e.call(t, other, "POST", "/accreditations/"+id+"/approve", map[string]any{}); r.Status != 404 {
		t.Fatalf("another designer approves: %d", r.Status)
	}
	e.call(t, press, "POST", "/me/press-profile/verification", map[string]any{"evidence_url": "https://example.com/private-proof", "note": "secret note"})
	list := e.call(t, host, "GET", "/events/"+ev+"/accreditations?state=requested", nil)
	if strings.Contains(string(list.Body), "private-proof") || strings.Contains(string(list.Body), "secret note") {
		t.Fatalf("the host list leaks the verification evidence: %s", list.Body)
	}
	items := list.json(t)["items"].([]any)
	if list.Status != 200 || len(items) != 1 || items[0].(map[string]any)["press"].(map[string]any)["outlet"] != "Vogue Africa" {
		t.Fatalf("host list: %d %s", list.Status, list.Body)
	}
	r = e.call(t, host, "POST", "/accreditations/"+id+"/approve", nil)
	pass, _ := r.json(t)["pass_code"].(string)
	if r.Status != 200 || r.json(t)["state"] != "approved" || !strings.HasPrefix(pass, "PRESS-") || len(pass) != 15 {
		t.Fatalf("approve: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, press, "press_accreditation_decision"); len(got) != 1 || !strings.Contains(got[0], "approved") {
		t.Fatalf("the journalist notice: %v", got)
	}
	if r := e.call(t, host, "POST", "/accreditations/"+id+"/decline", map[string]any{}); r.Status != 409 || r.errCode(t) != "accreditation_not_requested" {
		t.Fatalf("deciding twice: %d %s", r.Status, r.Body)
	}
	mine := e.call(t, press, "GET", "/me/accreditations?state=approved", nil)
	got := mine.json(t)["items"].([]any)
	if mine.Status != 200 || len(got) != 1 || got[0].(map[string]any)["pass_code"] != pass || got[0].(map[string]any)["event"].(map[string]any)["title"] != "Aso Oke Runway" {
		t.Fatalf("my passes: %d %s", mine.Status, mine.Body)
	}
	if r := e.call(t, shopper, "GET", "/me/accreditations", nil); r.Status != 403 {
		t.Fatalf("a non-press lists passes: %d", r.Status)
	}

	// A withdrawn pass is gone; asking again makes a fresh request that can be declined and re-asked.
	if r := e.call(t, press, "DELETE", "/accreditations/"+id, nil); r.Status != 204 {
		t.Fatalf("withdraw: %d", r.Status)
	}
	if n := e.count(t, `SELECT count(*) FROM press_accreditation WHERE id = $1 AND state = 'withdrawn' AND pass_code IS NULL`, id); n != 1 {
		t.Fatalf("the pass stayed after a withdrawal")
	}
	if r := e.call(t, press, "POST", "/events/"+ev+"/accreditations", map[string]any{}); r.Status != 201 || r.json(t)["id"] != id {
		t.Fatalf("asking again: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/accreditations/"+id+"/decline", map[string]any{"note": "Full"}); r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("decline: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, staff, "GET", "/events/"+ev+"/accreditations", nil); r.Status != 200 {
		t.Fatalf("staff reads the list: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/events/"+ev+"/accreditations", map[string]any{}); r.Status != 403 {
		t.Fatalf("the host asks for her own event: %d", r.Status)
	}

	// A blocked pair cannot see each other's events; an ended event takes no requests.
	e.block(t, host, press)
	if r := e.call(t, press, "POST", "/events/"+ev+"/accreditations", map[string]any{}); r.Status != 404 {
		t.Fatalf("a blocked journalist: %d", r.Status)
	}
	if n := e.count(t, `SELECT count(*) FROM press_accreditation WHERE press_id = $1 AND pass_code IS NOT NULL`, press.AccountID); n != 0 {
		t.Fatalf("passes after a withdrawal: %d", n)
	}
}

func TestPressKitControlledByItsOwner(t *testing.T) {
	e := socialSetup(t)
	now := e.clock.now()
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	press := e.pressUser(t, "press")
	staff := e.staffUser(t, "staff")
	reader := e.adult(t, "reader")
	e.verified(t, staff, press, "press")
	unverified := e.pressUser(t, "unverified")

	kit := map[string]any{"bio": "Aso Oke house from Lagos.", "contact_name": "Ife", "contact_email": "press@example.com", "contact_phone": "+2348000000000", "published": false}
	if r := e.call(t, reader, "PUT", "/me/press-kit", kit); r.Status != 403 {
		t.Fatalf("a non-designer saves a kit: %d", r.Status)
	}
	if r := e.call(t, host, "PUT", "/me/press-kit", map[string]any{"contact_email": "not-an-email"}); r.Status != 422 {
		t.Fatalf("a bad email: %d", r.Status)
	}
	r := e.call(t, host, "PUT", "/me/press-kit", kit)
	id, _ := r.json(t)["id"].(string)
	if r.Status != 200 || id == "" || r.json(t)["can_edit"] != true || r.json(t)["contact"].(map[string]any)["email"] != "press@example.com" {
		t.Fatalf("save: %d %s", r.Status, r.Body)
	}

	// Unpublished: only the owner (and staff) see it.
	for name, who := range map[string]*service.Principal{"reader": reader, "verified press": press, "other designer": other} {
		if r := e.call(t, who, "GET", "/designers/"+host.Username+"/press-kit", nil); r.Status != 404 {
			t.Fatalf("%s reads an unpublished kit: %d", name, r.Status)
		}
	}
	if r := e.call(t, staff, "GET", "/designers/"+host.Username+"/press-kit", nil); r.Status != 200 {
		t.Fatalf("staff: %d", r.Status)
	}

	// Approved images come from the owner's own uploads, and only the owner adds or removes them.
	media := e.tmpMedia(t, host, "k1")
	if r := e.call(t, other, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, other, "k2")}); r.Status != 404 {
		t.Fatalf("another designer adds an image: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": e.tmpMedia(t, other, "k3")}); r.Status != 422 {
		t.Fatalf("someone else's upload: %d", r.Status)
	}
	img := e.call(t, host, "POST", "/press-kits/"+id+"/images", map[string]any{"media_id": media, "caption": "Look 1"})
	if img.Status != 201 || img.json(t)["caption"] != "Look 1" || img.json(t)["url"] == nil {
		t.Fatalf("add image: %d %s", img.Status, img.Body)
	}

	kit["published"] = true
	if r := e.call(t, host, "PUT", "/me/press-kit", kit); r.Status != 200 {
		t.Fatalf("publish: %d %s", r.Status, r.Body)
	}
	pub := e.call(t, reader, "GET", "/designers/"+host.Username+"/press-kit", nil).json(t)
	if pub["bio"] != "Aso Oke house from Lagos." || pub["contact"] != nil || pub["contact_held"] != true || len(pub["images"].([]any)) != 1 || pub["can_edit"] != false {
		t.Fatalf("a reader sees contacts: %v", pub)
	}
	if c := e.call(t, unverified, "GET", "/designers/"+host.Username+"/press-kit", nil).json(t)["contact"]; c != nil {
		t.Fatalf("an unverified journalist sees contacts: %v", c)
	}
	if c, _ := e.call(t, press, "GET", "/designers/"+host.Username+"/press-kit", nil).json(t)["contact"].(map[string]any); c["email"] != "press@example.com" {
		t.Fatalf("a verified journalist misses the contacts: %v", c)
	}
	if r := e.call(t, other, "DELETE", "/press-kits/"+id+"/images/"+img.json(t)["id"].(string), nil); r.Status != 404 {
		t.Fatalf("another designer removes an image: %d", r.Status)
	}
	kit["published"] = false
	e.call(t, host, "PUT", "/me/press-kit", kit)
	if r := e.call(t, reader, "GET", "/designers/"+host.Username+"/press-kit", nil); r.Status != 404 {
		t.Fatalf("an unpublished kit stayed public: %d", r.Status)
	}
	if r := e.call(t, host, "DELETE", "/press-kits/"+id+"/images/"+img.json(t)["id"].(string), nil); r.Status != 204 {
		t.Fatalf("remove image: %d", r.Status)
	}

	// An event's kit is its host's.
	ev := e.publishedEvent(t, host, now.Add(48*time.Hour), nil)
	// The event says whether its kit is published, so a reader never asks for one that would 404.
	if m := e.call(t, reader, "GET", "/events/"+ev, nil).json(t); m["press_kit_published"] != false {
		t.Fatalf("an event with no kit says so: %v", m["press_kit_published"])
	}
	if r := e.call(t, reader, "GET", "/events/"+ev+"/press-kit", nil); r.Status != 404 {
		t.Fatalf("an empty event kit: %d", r.Status)
	}
	if r := e.call(t, other, "PUT", "/events/"+ev+"/press-kit", kit); r.Status != 404 {
		t.Fatalf("another designer saves an event kit: %d", r.Status)
	}
	if r := e.call(t, host, "GET", "/events/"+ev+"/press-kit", nil); r.Status != 200 || r.json(t)["can_edit"] != true {
		t.Fatalf("the host reads her empty kit: %d %s", r.Status, r.Body)
	}
	kit["published"] = true
	if r := e.call(t, host, "PUT", "/events/"+ev+"/press-kit", kit); r.Status != 200 {
		t.Fatalf("save event kit: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, reader, "GET", "/events/"+ev+"/press-kit", nil); r.Status != 200 || r.json(t)["contact"] != nil {
		t.Fatalf("event kit for a reader: %d %s", r.Status, r.Body)
	}
	if m := e.call(t, reader, "GET", "/events/"+ev, nil).json(t); m["press_kit_published"] != true {
		t.Fatalf("a published kit is on the event: %v", m["press_kit_published"])
	}
}

func TestPressEarlyAccessToReplays(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	press := e.pressUser(t, "press")
	unverified := e.pressUser(t, "unverified")
	staff := e.staffUser(t, "staff")
	fan := e.shopper(t, "fan")
	e.verified(t, staff, press, "press")

	var replay string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days, kind, duration_ms) VALUES ($1, 'The whole show', 14, 'replay', 754000) RETURNING id`,
			*host.DesignerID).Scan(&replay); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, kind, duration_ms, poster_object_key, hls_prefix)
			VALUES ($1, 0, 'apparule/test/media/video/x/poster.jpg', 'Replay', 1080, 1920, 'video', 754000, 'apparule/test/media/video/x/poster.jpg', 'apparule/test/media/video/x/')`, replay)
		return err
	})
	replays := func(who *service.Principal) int {
		return len(e.call(t, who, "GET", "/live", nil).json(t)["replays"].([]any))
	}
	if replays(fan) != 1 {
		t.Fatalf("a public replay is not listed")
	}

	if r := e.call(t, other, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 24}); r.Status != 404 {
		t.Fatalf("another designer holds the replay: %d", r.Status)
	}
	if r := e.call(t, fan, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 24}); r.Status != 403 {
		t.Fatalf("a fan holds a replay: %d", r.Status)
	}
	if r := e.call(t, host, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 200}); r.Status != 422 {
		t.Fatalf("too long: %d", r.Status)
	}
	if r := e.call(t, host, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 24}); r.Status != 200 || r.json(t)["press_until"] == nil {
		t.Fatalf("hold: %d %s", r.Status, r.Body)
	}

	// Held: the public, other designers and unverified journalists lose it everywhere; its host and verified press keep it.
	for name, who := range map[string]*service.Principal{"fan": fan, "other designer": other, "unverified press": unverified} {
		if n := replays(who); n != 0 {
			t.Fatalf("%s sees %d held replays", name, n)
		}
		if r := e.call(t, who, "GET", "/posts/"+replay, nil); r.Status != 404 {
			t.Fatalf("%s opens the held replay: %d", name, r.Status)
		}
	}
	if replays(host) != 1 || replays(press) != 1 {
		t.Fatalf("the host or verified press lost the replay")
	}
	if r := e.call(t, press, "GET", "/posts/"+replay, nil); r.Status != 200 {
		t.Fatalf("verified press opens the replay: %d", r.Status)
	}
	for name, who := range map[string]*service.Principal{"fan": fan, "other designer": other, "unverified press": unverified} {
		if r := e.call(t, who, "GET", "/posts/"+replay+"/comments", nil); r.Status != 404 {
			t.Fatalf("%s reads comments of a held replay: %d", name, r.Status)
		}
		if r := e.call(t, who, "POST", "/posts/"+replay+"/like", nil); r.Status != 404 {
			t.Fatalf("%s likes a held replay: %d", name, r.Status)
		}
	}
	if r := e.call(t, press, "GET", "/posts/"+replay+"/comments", nil); r.Status != 200 {
		t.Fatalf("verified press reads comments of the replay: %d", r.Status)
	}
	if r := e.call(t, press, "GET", "/press/replays", nil); r.Status != 200 || len(r.json(t)["items"].([]any)) != 1 {
		t.Fatalf("press replays: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, unverified, "GET", "/press/replays", nil); r.Status != 403 || r.detail(t, "reason") != "press_unverified" {
		t.Fatalf("unverified press replays: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fan, "GET", "/press/replays", nil); r.Status != 403 {
		t.Fatalf("a fan opens press replays: %d", r.Status)
	}

	// The window ends by itself and the host can end it early.
	e.exec(t, `UPDATE post SET press_until = now() - interval '1 minute' WHERE id = $1`, replay)
	if replays(fan) != 1 {
		t.Fatalf("an elapsed window still holds the replay")
	}
	e.call(t, host, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 5})
	if replays(fan) != 0 {
		t.Fatalf("a new window did not hold the replay")
	}
	if r := e.call(t, host, "PUT", "/posts/"+replay+"/press-early-access", map[string]any{"hours": 0}); r.Status != 200 || r.json(t)["press_until"] != nil || replays(fan) != 1 {
		t.Fatalf("release: %d %s", r.Status, r.Body)
	}
}

func TestBuyerProfileAndWholesaleCollection(t *testing.T) {
	e := socialSetup(t)
	designer := e.designer(t, "maker", true)
	other := e.designer(t, "other", true)
	buyer := e.adult(t, "buyer")
	minor := e.shopper(t, "minor")
	fan := e.adult(t, "fan")
	staff := e.staffUser(t, "staff")

	store := map[string]any{"store_name": "Zuri Boutique", "store_type": "boutique", "city": "Nairobi", "country": "Kenya", "website": "https://zuri.example.com", "about": "Contemporary African fashion."}
	if r := e.call(t, minor, "PUT", "/me/buyer-profile", store); r.Status != 403 || r.detail(t, "reason") != "age_band" {
		t.Fatalf("a minor turns on buyer: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer, "PUT", "/me/buyer-profile", map[string]any{"store_name": "Z", "store_type": "market"}); r.Status != 422 {
		t.Fatalf("a bad store type: %d", r.Status)
	}
	r := e.call(t, buyer, "PUT", "/me/buyer-profile", store)
	if r.Status != 200 || r.json(t)["store_type"] != "boutique" || r.json(t)["verification"].(map[string]any)["status"] != "unverified" {
		t.Fatalf("buyer profile: %d %s", r.Status, r.Body)
	}
	if !hasRole(t, e.call(t, buyer, "GET", "/me", nil), "buyer") {
		t.Fatalf("/me lists no buyer role")
	}
	if r := e.call(t, fan, "GET", "/me/buyer-profile", nil); r.Status != 403 || r.detail(t, "reason") != "buyer_required" {
		t.Fatalf("a non-buyer reads the profile: %d %s", r.Status, r.Body)
	}

	// The designer decides what buyers see: off by default, a price per look, a hidden look stays hidden.
	if r := e.call(t, buyer, "GET", "/designers/"+designer.Username+"/wholesale", nil); r.Status != 404 {
		t.Fatalf("wholesale before the designer turns it on: %d", r.Status)
	}
	if r := e.call(t, buyer, "PUT", "/me/wholesale", map[string]any{"enabled": true, "min_order_units": 5, "lead_time_days": 21}); r.Status != 403 {
		t.Fatalf("a buyer sets designer terms: %d", r.Status)
	}
	for name, bad := range map[string]map[string]any{"no units": {"enabled": true, "min_order_units": 0, "lead_time_days": 21}, "no currency": {"enabled": true, "min_order_units": 1, "lead_time_days": 21, "min_order_minor": 500000}} {
		if r := e.call(t, designer, "PUT", "/me/wholesale", bad); r.Status != 422 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	terms := map[string]any{"enabled": true, "min_order_units": 5, "min_order_minor": 50000000, "currency": "NGN", "lead_time_days": 21, "terms": "50% deposit."}
	if r := e.call(t, designer, "PUT", "/me/wholesale", terms); r.Status != 200 || r.json(t)["lead_time_days"] != float64(21) {
		t.Fatalf("terms: %d %s", r.Status, r.Body)
	}
	var shown, held, foreign string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for _, p := range []struct {
			into *string
			d    string
			c    string
		}{{&shown, *designer.DesignerID, "Gele gown"}, {&held, *designer.DesignerID, "Private sample"}, {&foreign, *other.DesignerID, "Not mine"}} {
			if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, $2, 14) RETURNING id`, p.d, p.c).Scan(p.into); err != nil {
				return err
			}
		}
		return nil
	})
	e.exec(t, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, 'apparule/test/media/look.jpg', 'Look', 800, 1200)`, shown)
	price := map[string]any{"price_minor": 4500000, "currency": "NGN", "min_units": 3}
	if r := e.call(t, designer, "PUT", "/me/wholesale/looks/"+foreign, price); r.Status != 404 {
		t.Fatalf("pricing someone else's look: %d", r.Status)
	}
	if r := e.call(t, designer, "PUT", "/me/wholesale/looks/"+shown, map[string]any{"price_minor": 0, "currency": "NGN", "min_units": 1}); r.Status != 422 {
		t.Fatalf("a zero price: %d", r.Status)
	}
	e.call(t, designer, "PUT", "/me/wholesale/looks/"+shown, price)
	e.call(t, designer, "PUT", "/me/wholesale/looks/"+held, map[string]any{"price_minor": 1000, "currency": "NGN", "min_units": 1, "visible": false})

	if r := e.call(t, fan, "GET", "/designers/"+designer.Username+"/wholesale", nil); r.Status != 403 {
		t.Fatalf("a non-buyer reads the collection: %d", r.Status)
	}
	view := e.call(t, buyer, "GET", "/designers/"+designer.Username+"/wholesale", nil).json(t)
	looks := view["looks"].([]any)
	if view["prices_locked"] != true || len(looks) != 1 || looks[0].(map[string]any)["price_minor"] != nil || looks[0].(map[string]any)["caption"] != "Gele gown" || looks[0].(map[string]any)["image_url"] == nil ||
		view["terms"].(map[string]any)["min_order_units"] != float64(5) {
		t.Fatalf("an unverified buyer's view: %v", view)
	}
	e.verified(t, staff, buyer, "buyer")
	view = e.call(t, buyer, "GET", "/designers/"+designer.Username+"/wholesale", nil).json(t)
	if view["prices_locked"] != false || view["looks"].([]any)[0].(map[string]any)["price_minor"] != float64(4500000) {
		t.Fatalf("a verified buyer's view: %v", view)
	}
	own := e.call(t, designer, "GET", "/me/wholesale", nil).json(t)
	if len(own["looks"].([]any)) != 2 {
		t.Fatalf("the designer sees every priced look: %v", own)
	}
	if r := e.call(t, designer, "DELETE", "/me/wholesale/looks/"+held, nil); r.Status != 204 {
		t.Fatalf("remove a price: %d", r.Status)
	}
	if r := e.call(t, designer, "DELETE", "/me/wholesale/looks/"+held, nil); r.Status != 404 {
		t.Fatalf("remove a price twice: %d", r.Status)
	}

	// A renamed store loses the check; the badge comes back only through staff.
	store["store_name"] = "Zuri Collective"
	if r := e.call(t, buyer, "PUT", "/me/buyer-profile", store); r.json(t)["verification"].(map[string]any)["status"] != "unverified" {
		t.Fatalf("a renamed store kept the badge: %s", r.Body)
	}
	if r := e.call(t, buyer, "DELETE", "/me/buyer-profile", nil); r.Status != 204 {
		t.Fatalf("leave: %d", r.Status)
	}
	if r := e.call(t, buyer, "GET", "/designers/"+designer.Username+"/wholesale", nil); r.Status != 403 {
		t.Fatalf("a former buyer reads the collection: %d", r.Status)
	}
}

func TestWholesaleInquiryThread(t *testing.T) {
	e := socialSetup(t)
	designer := e.designer(t, "maker", true)
	other := e.designer(t, "other", true)
	buyer := e.adult(t, "buyer")
	other2 := e.adult(t, "buyer2")
	fan := e.adult(t, "fan")
	for _, b := range []*service.Principal{buyer, other2} {
		e.call(t, b, "PUT", "/me/buyer-profile", map[string]any{"store_name": "Store " + b.Username, "store_type": "retail_buyer"})
	}
	ask := map[string]any{"subject": "Spring line sheet", "message": "What are your minimums, prices and lead time?"}

	if r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask); r.Status != 404 {
		t.Fatalf("an inquiry before wholesale is on: %d", r.Status)
	}
	e.call(t, designer, "PUT", "/me/wholesale", map[string]any{"enabled": true, "min_order_units": 5, "lead_time_days": 21})
	if r := e.call(t, fan, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask); r.Status != 403 {
		t.Fatalf("a non-buyer asks: %d", r.Status)
	}
	if r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", map[string]any{"subject": "", "message": "x"}); r.Status != 422 {
		t.Fatalf("no subject: %d", r.Status)
	}
	if r := e.call(t, buyer, "POST", "/designers/"+buyer.Username+"/wholesale-inquiries", ask); r.Status != 404 {
		t.Fatalf("an inquiry to a non-designer: %d", r.Status)
	}
	r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask)
	inq := r.json(t)
	id, _ := inq["id"].(string)
	msgs, _ := inq["messages"].([]any)
	if r.Status != 201 || inq["state"] != "open" || inq["as"] != "buyer" || len(msgs) != 1 || inq["buyer_status"] != "unverified" {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, designer, "wholesale_inquiry"); len(got) != 1 || !strings.Contains(got[0], "Spring line sheet") {
		t.Fatalf("designer notice: %v", got)
	}

	// Only the two parties read the thread.
	for name, who := range map[string]*service.Principal{"another buyer": other2, "another designer": other, "a fan": fan} {
		if r := e.call(t, who, "GET", "/wholesale-inquiries/"+id, nil); r.Status != 404 {
			t.Fatalf("%s reads the thread: %d", name, r.Status)
		}
		if r := e.call(t, who, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "hi"}); r.Status != 404 {
			t.Fatalf("%s posts in the thread: %d", name, r.Status)
		}
	}
	quote := map[string]any{"min_units": 5, "unit_price_minor": 4500000, "currency": "NGN", "lead_time_days": 21}
	if r := e.call(t, buyer, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "Here is a quote", "quote": quote}); r.Status != 403 || r.detail(t, "reason") != "quote_designer_only" {
		t.Fatalf("a buyer sends a quote: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, designer, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "Bad quote", "quote": map[string]any{"min_units": 0}}); r.Status != 422 {
		t.Fatalf("an incomplete quote: %d", r.Status)
	}
	if r := e.call(t, designer, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "Minimum five pieces.", "quote": quote}); r.Status != 201 ||
		r.json(t)["quote"].(map[string]any)["unit_price_minor"] != float64(4500000) {
		t.Fatalf("reply: %d %s", r.Status, r.Body)
	}
	if got := e.notes(t, buyer, "wholesale_message"); len(got) != 1 {
		t.Fatalf("buyer notice: %v", got)
	}
	e.call(t, buyer, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "Thank you, sending a PO."})
	th := e.call(t, designer, "GET", "/wholesale-inquiries/"+id, nil).json(t)
	if th["as"] != "designer" || len(th["messages"].([]any)) != 3 {
		t.Fatalf("thread: %v", th)
	}
	for who, p := range map[string]*service.Principal{"buyer": buyer, "designer": designer} {
		l := e.call(t, p, "GET", "/me/wholesale-inquiries?state=open", nil).json(t)["items"].([]any)
		if len(l) != 1 || l[0].(map[string]any)["last_message"] != "Thank you, sending a PO." {
			t.Fatalf("%s list: %v", who, l)
		}
	}
	if l := e.call(t, other2, "GET", "/me/wholesale-inquiries", nil).json(t)["items"].([]any); len(l) != 0 {
		t.Fatalf("a stranger lists the thread: %v", l)
	}

	// Closing ends the thread; at most three stay open to one designer.
	if r := e.call(t, designer, "POST", "/wholesale-inquiries/"+id+"/close", nil); r.Status != 200 || r.json(t)["state"] != "closed" {
		t.Fatalf("close: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, buyer, "POST", "/wholesale-inquiries/"+id+"/messages", map[string]any{"body": "More"}); r.Status != 409 || r.errCode(t) != "inquiry_closed" {
		t.Fatalf("a closed thread takes messages: %d %s", r.Status, r.Body)
	}
	for i := 0; i < 3; i++ {
		if r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask); r.Status != 201 {
			t.Fatalf("inquiry %d: %d %s", i, r.Status, r.Body)
		}
	}
	if r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask); r.Status != 409 || r.errCode(t) != "too_many_inquiries" {
		t.Fatalf("a fourth open inquiry: %d %s", r.Status, r.Body)
	}

	// A block ends the conversation.
	e.block(t, designer, buyer)
	if r := e.call(t, buyer, "POST", "/designers/"+designer.Username+"/wholesale-inquiries", ask); r.Status != 404 {
		t.Fatalf("a blocked buyer asks: %d", r.Status)
	}
	if got := e.count(t, `SELECT count(*) FROM wholesale_message`); got != 6 {
		t.Fatalf("messages stored: %d", got)
	}
	_ = http.StatusOK
}
