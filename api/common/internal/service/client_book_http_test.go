package service_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// cbPerson signs in an adult account that has accepted the terms and chosen a
// measurement set, so it can measure.
func (e *srEnv) cbPerson(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := e.user(t, name)
	e.adult(t, p)
	ready(e.env, t, p)
	return e.refresh(t, p)
}

func (e *srEnv) cbDesigner(t *testing.T, name string) *service.Principal {
	t.Helper()
	d := e.designer(t, name)
	e.adult(t, d)
	ready(e.env, t, d)
	return e.refresh(t, d)
}

func (e *srEnv) tape(t *testing.T, who *service.Principal, waist float64) {
	t.Helper()
	if _, err := e.s.CreateManualSession(context.Background(), who, []service.ManualInput{{Name: "waist", ValueCM: waist}, {Name: "bust", ValueCM: 90}}, nil, nil, ""); err != nil {
		t.Fatal(err)
	}
}

func (e *srEnv) newClient(t *testing.T, d *service.Principal, name string) string {
	t.Helper()
	r := e.call(t, d, "POST", "/api/v1/designer/clients", map[string]any{"name": name, "contact": "+234 800 000 0000", "notes": "prefers linen", "template": "women"})
	if r.Status != 201 {
		t.Fatalf("create client %s: %d %s", name, r.Status, r.Raw)
	}
	return r.json(t)["id"].(string)
}

func latestWaist(t *testing.T, detail map[string]any) float64 {
	t.Helper()
	for _, m := range detail["latest"].([]any) {
		if m.(map[string]any)["name"] == "waist" {
			return m.(map[string]any)["value_cm"].(float64)
		}
	}
	return 0
}

// A client book is its designer's alone: another designer, a shopper and a
// signed-out caller read, change, delete and measure none of it.
func TestClientBookIsVisibleOnlyToItsDesigner(t *testing.T) {
	e := srSetup(t)
	ada, bob := e.cbDesigner(t, "ada"), e.cbDesigner(t, "bob")
	cara := e.cbPerson(t, "cara")
	id := e.newClient(t, ada, "Zainab Bello")
	e.newClient(t, ada, "Amaka Obi")

	for _, c := range []struct {
		who          *service.Principal
		method, path string
		body         any
		want         int
	}{
		{cara, "GET", "/api/v1/designer/clients", nil, 403},
		{cara, "POST", "/api/v1/designer/clients", map[string]any{"name": "X"}, 403},
		{nil, "GET", "/api/v1/designer/clients", nil, 401},
		{bob, "GET", "/api/v1/designer/clients/" + id, nil, 404},
		{bob, "PATCH", "/api/v1/designer/clients/" + id, map[string]any{"name": "Taken"}, 404},
		{bob, "DELETE", "/api/v1/designer/clients/" + id, nil, 404},
		{bob, "POST", "/api/v1/designer/clients/" + id + "/sessions", map[string]any{"method": "manual", "measurements": []any{map[string]any{"name": "waist", "value_cm": 70}}}, 404},
		{bob, "POST", "/api/v1/designer/clients/" + id + "/sessions", map[string]any{"input_height_cm": 170}, 404},
		{bob, "POST", "/api/v1/designer/clients/" + id + "/share", map[string]any{"username": cara.Username}, 404},
		{bob, "DELETE", "/api/v1/designer/clients/" + id + "/share", nil, 404},
	} {
		if r := e.call(t, c.who, c.method, c.path, c.body); r.Status != c.want {
			t.Errorf("%s %s as %v: %d want %d: %s", c.method, c.path, c.who != nil, r.Status, c.want, r.Raw)
		}
	}
	if got := len(e.call(t, bob, "GET", "/api/v1/designer/clients", nil).items(t)); got != 0 {
		t.Fatalf("bob's book lists %d of ada's clients", got)
	}
	if r := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil); r.Status != 200 || r.json(t)["name"] != "Zainab Bello" {
		t.Fatalf("ada reads her own client: %d %s", r.Status, r.Raw)
	}
	if e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"name": "Zainab B."}).Status != 200 {
		t.Fatal("ada edits her client")
	}
}

func TestClientBookValidationSearchAndSort(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	for _, body := range []map[string]any{{"name": ""}, {"name": "  "}, {"name": "X", "template": "kids"}, {"name": "X", "notes": string(make([]rune, 2001))}} {
		if r := e.call(t, ada, "POST", "/api/v1/designer/clients", body); r.Status != 422 {
			t.Errorf("%v: %d %s", body, r.Status, r.Raw)
		}
	}
	zed := e.newClient(t, ada, "Zed Tailor")
	e.newClient(t, ada, "amaka obi")
	e.newClient(t, ada, "Chidi Eze")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+zed+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 72.4}, map[string]any{"name": "bust", "value_cm": 88}}}); r.Status != 201 {
		t.Fatalf("typed by hand: %d %s", r.Status, r.Raw)
	}
	names := func(path string) (out []string) {
		for _, it := range e.call(t, ada, "GET", path, nil).items(t) {
			out = append(out, it["name"].(string))
		}
		return out
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients")); got != "[amaka obi Chidi Eze Zed Tailor]" {
		t.Errorf("by name: %s", got)
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients?sort=measured")); got != "[Zed Tailor amaka obi Chidi Eze]" {
		t.Errorf("by last measured: %s", got)
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients?sort=added")); got != "[Chidi Eze amaka obi Zed Tailor]" {
		t.Errorf("by added: %s", got)
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients?q=OBI")); got != "[amaka obi]" {
		t.Errorf("search: %s", got)
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients?q=%2B234")); got != "[amaka obi Chidi Eze Zed Tailor]" {
		t.Errorf("search by contact: %s", got)
	}
	if got := fmt.Sprint(names("/api/v1/designer/clients?q=%25")); got != "[]" {
		t.Errorf("a percent sign is not a wildcard: %s", got)
	}
	first := e.call(t, ada, "GET", "/api/v1/designer/clients?limit=2", nil)
	cursor, _ := first.json(t)["next_cursor"].(string)
	if len(first.items(t)) != 2 || cursor == "" {
		t.Fatalf("first page: %s", first.Raw)
	}
	second := e.call(t, ada, "GET", "/api/v1/designer/clients?limit=2&cursor="+cursor, nil)
	if got := second.items(t); len(got) != 1 || got[0]["name"] != "Zed Tailor" || second.json(t)["next_cursor"] != nil {
		t.Fatalf("second page: %s", second.Raw)
	}
	if r := e.call(t, ada, "GET", "/api/v1/designer/clients?sort=bogus", nil); r.Status != 422 {
		t.Errorf("bad sort: %d", r.Status)
	}
	d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+zed, nil).json(t)
	if latestWaist(t, d) != 72.4 || d["session_count"].(float64) != 1 || d["sessions"].([]any)[0].(map[string]any)["source"] != "tailor" {
		t.Fatalf("detail: %v", d)
	}
}

// R38: the tailor captures on the client's behalf with a height and an
// optional weight; the photos and the result belong to the book, not to the
// tailor's own vault, and no other designer can reach the session.
func TestClientCaptureOnTheClientsBehalfWithWeight(t *testing.T) {
	e := srSetup(t)
	ada, bob := e.cbDesigner(t, "ada"), e.cbDesigner(t, "bob")
	id := e.newClient(t, ada, "Zainab Bello")
	path := "/api/v1/designer/clients/" + id + "/sessions"
	for _, w := range []float64{10, 301} {
		if r := e.call(t, ada, "POST", path, map[string]any{"input_height_cm": 170, "input_weight_kg": w}); r.Status != 422 {
			t.Errorf("weight %v: %d %s", w, r.Status, r.Raw)
		}
	}
	if r := e.call(t, ada, "POST", path, map[string]any{"input_height_cm": 20}); r.Status != 422 {
		t.Errorf("height: %d", r.Status)
	}
	r := e.call(t, ada, "POST", path, map[string]any{"input_height_cm": 171.5, "input_weight_kg": 68.25}, "Idempotency-Key", "k1")
	if r.Status != 201 {
		t.Fatalf("capture: %d %s", r.Status, r.Raw)
	}
	sid := r.json(t)["id"].(string)
	if r.json(t)["upload"] == nil || r.json(t)["status"] != "awaiting_upload" {
		t.Fatalf("no ticket: %s", r.Raw)
	}
	if again := e.call(t, ada, "POST", path, map[string]any{"input_height_cm": 171.5}, "Idempotency-Key", "k1"); again.json(t)["id"] != sid {
		t.Fatal("a retry makes another session")
	}
	if got := e.text(t, `SELECT customer_id::text || '|' || input_weight_kg FROM measurement_session WHERE id = $1`, sid); got != id+"|68.3" {
		t.Fatalf("stored %q", got)
	}
	if len(e.call(t, ada, "GET", "/api/v1/me/sessions", nil).items(t)) != 0 {
		t.Fatal("a client's capture is in the tailor's own vault")
	}
	if e.call(t, bob, "GET", "/api/v1/sessions/"+sid, nil).Status != 404 {
		t.Fatal("another designer reads the client's session")
	}
	// The result lands, the tailor saves it, and it is the client's latest.
	e.exec(t, `UPDATE measurement_session SET status = 'pending_save' WHERE id = $1`, sid)
	e.exec(t, `INSERT INTO measurement (session_id, workspace_id, position, name, value_cm, source, confidence)
		SELECT id, workspace_id, 0, 'waist', 70.1, 'pipeline', 0.9 FROM measurement_session WHERE id = $1`, sid)
	if r := e.call(t, ada, "POST", "/api/v1/sessions/"+sid+"/save", nil); r.Status != 200 {
		t.Fatalf("save: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "PATCH", "/api/v1/sessions/"+sid+"/measurements", map[string]any{"measurements": []any{map[string]any{"name": "waist", "value_cm": 71}}}); r.Status != 200 {
		t.Fatalf("correct: %d %s", r.Status, r.Raw)
	}
	d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil).json(t)
	s0 := d["sessions"].([]any)[0].(map[string]any)
	if latestWaist(t, d) != 71 || s0["input_weight_kg"].(float64) != 68.3 || s0["input_height_cm"].(float64) != 171.5 {
		t.Fatalf("detail after capture: %v", d)
	}
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil); r.Status != 204 {
		t.Fatalf("delete: %d", r.Status)
	}
	if e.scalar(t, `SELECT count(*) FROM measurement_session WHERE id = $1`, sid) != 0 {
		t.Fatal("deleting a client leaves their sessions")
	}
}

// R5: the designer reads a client's own measurements only through an active
// share, they follow a re-measure, and the client's revoke ends the reads.
func TestSharedMeasurementsNeedConsentFollowReMeasuringAndStopOnRevoke(t *testing.T) {
	e := srSetup(t)
	ada, bob := e.cbDesigner(t, "ada"), e.cbDesigner(t, "bob")
	kiki, lee := e.cbPerson(t, "kiki"), e.cbPerson(t, "lee")
	e.tape(t, kiki, 80)
	id := e.newClient(t, ada, "Kiki B")
	shares := "/api/v1/me/measurement-shares"
	detail := func() map[string]any {
		r := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil)
		if r.Status != 200 {
			t.Fatalf("detail: %d %s", r.Status, r.Raw)
		}
		return r.json(t)
	}

	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/share", map[string]any{"username": "nobody_here"}); r.Status != 422 {
		t.Fatalf("unknown username: %d", r.Status)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/share", map[string]any{"username": ada.Username}); r.Status != 422 {
		t.Fatalf("self: %d", r.Status)
	}
	r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/share", map[string]any{"username": kiki.Username})
	if r.Status != 200 || r.json(t)["share"].(map[string]any)["status"] != "pending" {
		t.Fatalf("request: %d %s", r.Status, r.Raw)
	}
	if d := detail(); len(d["latest"].([]any)) != 0 || d["session_count"].(float64) != 0 {
		t.Fatalf("a pending request already reads measurements: %v", d)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/share", map[string]any{"username": lee.Username}); r.Status != 409 {
		t.Fatalf("a second link: %d", r.Status)
	}

	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'measurement_share_request' AND payload_ref = $2`, kiki.AccountID, ada.Username); n != 1 {
		t.Fatalf("the client got %d request notifications", n)
	}
	reqs := e.call(t, kiki, "GET", shares, nil).items(t)
	if len(reqs) != 1 || reqs[0]["status"] != "pending" || reqs[0]["requested_by"] != "designer" || reqs[0]["username"] != ada.Username {
		t.Fatalf("kiki's requests: %v", reqs)
	}
	sid := reqs[0]["id"].(string)
	if got := len(e.call(t, lee, "GET", shares, nil).items(t)); got != 0 {
		t.Fatalf("lee sees %d of kiki's requests", got)
	}
	for _, c := range []struct {
		who          *service.Principal
		method, path string
	}{{lee, "POST", shares + "/" + sid + "/accept"}, {lee, "DELETE", shares + "/" + sid}, {ada, "POST", shares + "/" + sid + "/accept"}, {ada, "DELETE", shares + "/" + sid}} {
		if r := e.call(t, c.who, c.method, c.path, nil); r.Status != 404 {
			t.Errorf("%s %s by someone else: %d", c.method, c.path, r.Status)
		}
	}
	if d := detail(); d["share"].(map[string]any)["status"] != "pending" {
		t.Fatal("a stranger changed the share")
	}

	if r := e.call(t, kiki, "POST", shares+"/"+sid+"/accept", nil); r.Status != 200 || r.json(t)["status"] != "active" {
		t.Fatalf("accept: %d %s", r.Status, r.Raw)
	}
	d := detail()
	if latestWaist(t, d) != 80 || d["session_count"].(float64) != 1 || d["sessions"].([]any)[0].(map[string]any)["source"] != "shared" {
		t.Fatalf("shared detail: %v", d)
	}
	// Another designer still reads nothing of Kiki's.
	if got := len(e.call(t, bob, "GET", "/api/v1/designer/clients", nil).items(t)); got != 0 {
		t.Fatalf("bob's book: %d", got)
	}

	// Kiki re-measures: the designer's copy follows.
	e.tape(t, kiki, 76.5)
	if got := latestWaist(t, detail()); got != 76.5 {
		t.Fatalf("after re-measuring: %v", got)
	}
	// An order with the designer shows on the card.
	e.exec(t, `INSERT INTO request (post_caption, customer_account_id, designer_id, designer_account_id, status, delivery, snapshot, currency)
		VALUES ('A gown', $1, $2, $3, 'quoted', '{}', '{}', 'NGN')`, kiki.AccountID, *ada.DesignerID, ada.AccountID)
	d = detail()
	if d["order_count"].(float64) != 1 || len(d["orders"].([]any)) != 1 {
		t.Fatalf("orders: %v", d["orders"])
	}
	row := e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)[0]
	if row["order_count"].(float64) != 1 || row["session_count"].(float64) != 2 {
		t.Fatalf("list counts: %v", row)
	}

	// Kiki revokes.
	if r := e.call(t, kiki, "DELETE", shares+"/"+sid, nil); r.Status != 204 {
		t.Fatalf("revoke: %d %s", r.Status, r.Raw)
	}
	d = detail()
	if d["share"].(map[string]any)["status"] != "revoked" || len(d["latest"].([]any)) != 0 || d["session_count"].(float64) != 0 || d["order_count"].(float64) != 0 {
		t.Fatalf("after revoke the designer still reads: %v", d)
	}
	if row := e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)[0]; row["session_count"].(float64) != 0 || row["measured_at"] != nil {
		t.Fatalf("list after revoke: %v", row)
	}
	// Kiki agrees again from her side; the same entry returns to life.
	if r := e.call(t, kiki, "POST", shares, map[string]any{"designer": ada.Username}); r.Status != 201 || r.json(t)["id"] != sid || r.json(t)["status"] != "active" {
		t.Fatalf("share again: %d %s", r.Status, r.Raw)
	}
	if got := latestWaist(t, detail()); got != 76.5 {
		t.Fatalf("after sharing again: %v", got)
	}
	// The designer ends it from their side, and the client is told.
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id+"/share", nil); r.Status != 200 || len(r.json(t)["latest"].([]any)) != 0 {
		t.Fatalf("designer ends it: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'measurement_share_revoked'`, kiki.AccountID); n != 1 {
		t.Fatalf("the client got %d revoke notifications", n)
	}
	if r := e.call(t, kiki, "GET", "/api/v1/notifications", nil); r.Status != 200 {
		t.Fatalf("notifications: %d", r.Status)
	}
}

// A client who shares first lands in the designer's book; minors cannot share.
func TestClientSharesFirstAndMinorsCannot(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	mia := e.cbPerson(t, "mia")
	e.tape(t, mia, 66)
	if r := e.call(t, mia, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": mia.Username}); r.Status != 422 {
		t.Fatalf("share with a non-designer: %d %s", r.Status, r.Raw)
	}
	r := e.call(t, mia, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": "@" + ada.Username})
	if r.Status != 201 || r.json(t)["status"] != "active" || r.json(t)["requested_by"] != "client" {
		t.Fatalf("share: %d %s", r.Status, r.Raw)
	}
	book := e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)
	if len(book) != 1 || book[0]["origin"] != "shared" || book[0]["session_count"].(float64) != 1 {
		t.Fatalf("book: %v", book)
	}
	if again := e.call(t, mia, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); again.Status != 201 || again.json(t)["id"] != r.json(t)["id"] {
		t.Fatalf("sharing twice: %d %s", again.Status, again.Raw)
	}
	if got := len(e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)); got != 1 {
		t.Fatalf("sharing twice made %d entries", got)
	}

	// An account that has not answered the age question cannot share.
	unknown := e.user(t, "unknown")
	if r := e.call(t, unknown, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 403 || r.errCode(t) != "minor_cannot_share" {
		t.Fatalf("unanswered age: %d %s", r.Status, r.Raw)
	}
	// A 13 to 17 account whose parent approved can, and lands in the book.
	teen := e.user(t, "teen")
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, teen.AccountID)
	if r := e.call(t, teen, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 201 || r.json(t)["status"] != "active" {
		t.Fatalf("approved teen: %d %s", r.Status, r.Raw)
	}
}

func (e *srEnv) glue() *glue {
	return &glue{signinEnv: e.signinEnv, srv: e.srv, tokens: e.tokens}
}

func (e *srEnv) myShares(t *testing.T, who *service.Principal) []map[string]any {
	t.Helper()
	r := e.call(t, who, "GET", "/api/v1/me/measurement-shares", nil)
	if r.Status != 200 {
		t.Fatalf("my shares: %d %s", r.Status, r.Raw)
	}
	return r.items(t)
}

func (e *srEnv) shareStatus(t *testing.T, d *service.Principal, client string) string {
	t.Helper()
	r := e.call(t, d, "GET", "/api/v1/designer/clients/"+client, nil)
	if r.Status != 200 {
		t.Fatalf("client: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["share"].(map[string]any)["status"].(string)
}

// R51: a designer's request to a 13 to 17 account waits, shown on both sides,
// until the linked parent approves; only then can the teen agree. A held teen
// cannot start or accept a share.
func TestATeenSharesOnlyOnceTheParentApproves(t *testing.T) {
	e := srSetup(t)
	g := e.glue()
	ada := e.cbDesigner(t, "ada")
	teen := g.teen(t, "tomi", "tomi-mum@example.com")
	cl := e.newClient(t, ada, "Tomi")

	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+cl+"/share", map[string]any{"username": teen.Username}); r.Status != 200 {
		t.Fatalf("asking a teen: %d %s", r.Status, r.Raw)
	}
	if got := e.shareStatus(t, ada, cl); got != "pending" {
		t.Fatalf("designer side: %s", got)
	}
	mine := e.myShares(t, teen)
	if len(mine) != 1 || mine[0]["status"] != "pending" {
		t.Fatalf("teen side: %v", mine)
	}
	id := mine[0]["id"].(string)
	if r := e.call(t, teen, "POST", "/api/v1/me/measurement-shares/"+id+"/accept", nil); r.Status != 403 || r.errReason(t) != "parent_consent_pending" {
		t.Fatalf("held teen accepts: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, teen, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 403 || r.errReason(t) != "parent_consent_pending" {
		t.Fatalf("held teen shares: %d %s", r.Status, r.Raw)
	}
	if got := e.shareStatus(t, ada, cl); got != "pending" {
		t.Fatalf("still waiting: %s", got)
	}

	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "tomi-mum@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	teen = g.refresh(t, teen)
	if r := e.call(t, teen, "POST", "/api/v1/me/measurement-shares/"+id+"/accept", nil); r.Status != 200 || r.json(t)["status"] != "active" {
		t.Fatalf("approved teen accepts: %d %s", r.Status, r.Raw)
	}
	if got := e.shareStatus(t, ada, cl); got != "active" {
		t.Fatalf("designer side after: %s", got)
	}
}

// R51: a parent's decline ends the waiting request, and a parent's later
// withdrawal ends a running share, on both sides.
func TestAParentDeclineEndsTheShareRequest(t *testing.T) {
	e := srSetup(t)
	g := e.glue()
	ada := e.cbDesigner(t, "ada")

	waiting := g.teen(t, "wale", "wale-mum@example.com")
	c1 := e.newClient(t, ada, "Wale")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+c1+"/share", map[string]any{"username": waiting.Username}); r.Status != 200 {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "wale-mum@example.com"), "decision": "decline"}); st != 200 {
		t.Fatalf("decline: %d %v", st, body)
	}
	if got := e.shareStatus(t, ada, c1); got != "declined" {
		t.Fatalf("designer side: %s", got)
	}
	if mine := e.myShares(t, g.refresh(t, waiting)); len(mine) != 1 || mine[0]["status"] != "declined" {
		t.Fatalf("teen side: %v", mine)
	}

	running := g.teen(t, "ife", "ife-mum@example.com")
	c2 := e.newClient(t, ada, "Ife")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+c2+"/share", map[string]any{"username": running.Username}); r.Status != 200 {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	link := g.consentLink(t, "ife-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": link, "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	running = g.refresh(t, running)
	id := e.myShares(t, running)[0]["id"].(string)
	if r := e.call(t, running, "POST", "/api/v1/me/measurement-shares/"+id+"/accept", nil); r.Status != 200 {
		t.Fatalf("accept: %d %s", r.Status, r.Raw)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": link, "decision": "withdraw"}); st != 200 {
		t.Fatalf("withdraw: %d %v", st, body)
	}
	if got := e.shareStatus(t, ada, c2); got != "revoked" {
		t.Fatalf("withdrawn: %s", got)
	}
}

// Erasing a client's account removes the book entries its share made, with
// their photos, whether the account is deleted or kept anonymous for an order;
// an entry the designer made by hand stays.
func TestErasingAClientAccountRemovesTheEntriesItMade(t *testing.T) {
	e := srSetup(t)
	ctx := context.Background()
	ada := e.cbDesigner(t, "ada")
	mia, nia := e.cbPerson(t, "mia"), e.cbPerson(t, "nia")
	manual := e.newClient(t, ada, "By Hand")
	linked := e.newClient(t, ada, "Linked By Ada")
	for _, p := range []*service.Principal{mia, nia} {
		e.tape(t, p, 70)
		if r := e.call(t, p, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 201 {
			t.Fatalf("share: %d %s", r.Status, r.Raw)
		}
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+linked+"/share", map[string]any{"username": mia.Username}); r.Status != 409 {
		t.Fatalf("mia is already in the book: %d", r.Status)
	}
	// Ada photographs Mia and Nia in her shop; the files sit in the store.
	for i, p := range []*service.Principal{mia, nia} {
		entry := e.text(t, `SELECT id::text FROM customer WHERE source_account_id = $1`, p.AccountID)
		r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+entry+"/sessions", map[string]any{"input_height_cm": 165})
		if r.Status != 201 {
			t.Fatalf("capture: %d %s", r.Status, r.Raw)
		}
		key := fmt.Sprintf("apparule/test/captures/shop-%d.jpg", i)
		e.store.objects[key] = []byte("jpeg")
		e.exec(t, `INSERT INTO capture_asset (session_id, workspace_id, pose, object_key, width, height) SELECT id, workspace_id, 'front', $2, 10, 10 FROM measurement_session WHERE id = $1`,
			r.json(t)["id"], key)
	}
	e.withOrder(t, mia.AccountID, "delivered") // Mia is kept anonymous; Nia is deleted outright

	e.deleteAndAge(t, mia, nia)
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	book := e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)
	if len(book) != 2 {
		t.Fatalf("the book after erasure: %v", book)
	}
	for _, c := range book {
		if c["origin"] != "manual" {
			t.Errorf("an entry derived from an erased account survived: %v", c)
		}
	}
	if e.scalar(t, `SELECT count(*) FROM customer WHERE id = $1`, manual) != 1 {
		t.Fatal("a hand-made entry went")
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_share WHERE client_account_id IN ($1, $2)`, mia.AccountID, nia.AccountID); n != 0 {
		t.Fatalf("%d shares survived", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM capture_asset WHERE object_key LIKE 'apparule/test/captures/shop-%'`); n != 0 {
		t.Fatalf("%d capture rows survived", n)
	}
	if len(e.store.objects) != 0 {
		for k := range e.store.objects {
			t.Errorf("a stored photo survived: %s", k)
		}
	}
}

func (e *srEnv) sharePeople(t *testing.T, d *service.Principal, client string) map[string]any {
	t.Helper()
	r := e.call(t, d, "GET", "/api/v1/designer/clients/"+client, nil)
	if r.Status != 200 {
		t.Fatalf("client: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["share"].(map[string]any)
}

// R51: a request to a held teen waits for the parent without telling the
// teen, shows the designer nothing of the teen, and reaches the teen only
// once the parent approves.
func TestARequestToAHeldTeenIsSilentAndShowsNothingUntilApproved(t *testing.T) {
	e := srSetup(t)
	g := e.glue()
	ada := e.cbDesigner(t, "ada")
	teen := g.teen(t, "bayo", "bayo-mum@example.com")
	cl := e.newClient(t, ada, "Bayo")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+cl+"/share", map[string]any{"username": teen.Username}); r.Status != 200 {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'measurement_share_request'`, teen.AccountID); n != 0 {
		t.Fatalf("the held teen was told: %d", n)
	}
	sh := e.sharePeople(t, ada, cl)
	if sh["status"] != "pending" || sh["username"] != "" || sh["display_name"] != "" || sh["avatar_url"] != nil {
		t.Fatalf("the designer sees the held teen: %v", sh)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "bayo-mum@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'measurement_share_request'`, teen.AccountID); n != 1 {
		t.Fatalf("the approved teen was told %d times", n)
	}
	if sh := e.sharePeople(t, ada, cl); sh["username"] != teen.Username {
		t.Fatalf("after approval: %v", sh)
	}
}

// R51: a teen whose parent declined reads as no account to a designer.
func TestADeclinedTeenReadsAsNoAccountToADesigner(t *testing.T) {
	e := srSetup(t)
	g := e.glue()
	ada := e.cbDesigner(t, "ada")
	teen := g.teen(t, "chidi", "chidi-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "chidi-mum@example.com"), "decision": "decline"}); st != 200 {
		t.Fatalf("decline: %d %v", st, body)
	}
	cl := e.newClient(t, ada, "Chidi")
	r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+cl+"/share", map[string]any{"username": teen.Username})
	none := e.call(t, ada, "POST", "/api/v1/designer/clients/"+cl+"/share", map[string]any{"username": "nobody-here"})
	if r.Status != 422 || none.Status != 422 || r.json(t)["error"].(map[string]any)["message"] != none.json(t)["error"].(map[string]any)["message"] {
		t.Fatalf("declined %d %s, unknown %d %s", r.Status, r.Raw, none.Status, none.Raw)
	}
}

// R51: shares end whenever an account becomes held: a new 13 to 17 answer
// and an expired link, not only a parent's decline.
func TestSharesEndWhenAnAccountBecomesHeld(t *testing.T) {
	e := srSetup(t)
	g := e.glue()
	ada := e.cbDesigner(t, "ada")

	adult := e.cbPerson(t, "dayo")
	if r := e.call(t, adult, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 201 {
		t.Fatalf("share: %d %s", r.Status, r.Raw)
	}
	if st, body := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "dayo-mum@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("age band: %d %v", st, body)
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_share WHERE client_account_id = $1 AND status = 'revoked'`, adult.AccountID); n != 1 {
		t.Fatalf("the new 13 to 17 answer left %d revoked", n)
	}

	waiting := g.teen(t, "efe", "efe-mum@example.com")
	cl := e.newClient(t, ada, "Efe")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+cl+"/share", map[string]any{"username": waiting.Username}); r.Status != 200 {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	g.clock.advance(service.ParentConsentTTL + time.Hour)
	if err := g.s.ParentConsentSweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := e.shareStatus(t, ada, cl); got != "declined" {
		t.Fatalf("an expired link left the request %s", got)
	}
}

// R51: the designer's reads fail closed: a running share of a held account
// shows no measurements and no orders.
func TestADesignerReadsNothingOfAHeldClient(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	mia := e.cbPerson(t, "mia")
	e.tape(t, mia, 66)
	if r := e.call(t, mia, "POST", "/api/v1/me/measurement-shares", map[string]any{"designer": ada.Username}); r.Status != 201 {
		t.Fatalf("share: %d %s", r.Status, r.Raw)
	}
	cl := e.call(t, ada, "GET", "/api/v1/designer/clients", nil).items(t)[0]["id"].(string)
	if d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+cl, nil).json(t); len(d["latest"].([]any)) == 0 {
		t.Fatalf("an adult's share reads nothing: %v", d)
	}
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'pending' WHERE id = $1`, mia.AccountID)
	d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+cl, nil).json(t)
	if len(d["latest"].([]any)) != 0 || d["session_count"].(float64) != 0 {
		t.Fatalf("a held client's measurements are read: %v", d)
	}
}
