package service_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

var consentToken = regexp.MustCompile(`/client-consent#([A-Za-z0-9_-]+)`)

const consentSecret = "test-session-secret"

func (e *srEnv) consentClient(t *testing.T, d *service.Principal, contact string) string {
	t.Helper()
	r := e.call(t, d, "POST", "/api/v1/designer/clients", map[string]any{"name": "Zed Client", "contact": contact, "template": "women"})
	if r.Status != 201 {
		t.Fatalf("create client: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["id"].(string)
}

// askConsent asks the client for consent and returns the token of the link that went out.
func (e *srEnv) askConsent(t *testing.T, d *service.Principal, clientID string) string {
	t.Helper()
	before := e.mail.count()
	r := e.call(t, d, "POST", "/api/v1/designer/clients/"+clientID+"/consent", map[string]any{"measures": []string{"bust", "waist", "hip"}})
	if r.Status != 200 {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	if e.mail.count() != before+1 {
		t.Fatalf("the ask sent %d emails", e.mail.count()-before)
	}
	return consentToken.FindStringSubmatch(e.mail.sent[before].Text)[1]
}

func (e *srEnv) answer(t *testing.T, token, decision string) srReply {
	t.Helper()
	body := map[string]any{"token": token, "decision": decision, "text_version": service.ClientConsentTextVersion, "age_band": "18_plus", "answered_by": "self"}
	return e.call(t, nil, "POST", "/api/v1/client-consent/decision", body)
}

func (e *srEnv) consentOf(t *testing.T, d *service.Principal, clientID string) map[string]any {
	t.Helper()
	c, _ := e.call(t, d, "GET", "/api/v1/designer/clients/"+clientID, nil).json(t)["consent"].(map[string]any)
	return c
}

func (e *srEnv) measure(t *testing.T, d *service.Principal, clientID string) srReply {
	t.Helper()
	return e.call(t, d, "POST", "/api/v1/designer/clients/"+clientID+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 72.4}, map[string]any{"name": "bust", "value_cm": 88}}})
}

// The designer asks by email; the customer opens the link with no account, sees the designer, the purposes and the
// measures, and agrees. The designer sees Consented with the answer's record, and is told.
func TestClientConsentIsAskedAndAgreedFromItsLink(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	if c := e.consentOf(t, ada, id); c != nil {
		t.Fatalf("a client nobody asked has a consent: %v", c)
	}
	r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust", "waist"}})
	if r.Status != 200 || r.json(t)["channel"] != "email" || r.json(t)["sent_to"] != "z***@client.example.com" {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	msg := e.mail.sent[0]
	if msg.To != "zed@client.example.com" || !consentToken.MatchString(msg.Text) || !strings.Contains(msg.Text, "Bust, Waist") || !strings.Contains(msg.Subject, "ada Atelier") {
		t.Fatalf("the email lacks its recipient, measures, link or designer: %+v", msg)
	}
	token := consentToken.FindStringSubmatch(msg.Text)[1]
	if c := e.consentOf(t, ada, id); c["state"] != "pending" || c["channel"] != "email" {
		t.Fatalf("designer's view while pending: %v", c)
	}

	open := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": token})
	view := open.json(t)
	if open.Status != 200 || view["state"] != "open" || view["client_name"] != "Zed Client" || view["text_version"] != service.ClientConsentTextVersion ||
		len(view["measures"].([]any)) != 2 || len(view["purposes"].([]any)) != 3 || view["designer"].(map[string]any)["username"] == "" {
		t.Fatalf("open: %d %s", open.Status, open.Raw)
	}
	if open.Header.Get("Cache-Control") != "no-store" {
		t.Fatalf("the page may be cached: %q", open.Header.Get("Cache-Control"))
	}

	r = e.answer(t, token, "agree")
	if r.Status != 200 || r.json(t)["state"] != "granted" || r.json(t)["answered_by"] != "self" {
		t.Fatalf("agree: %d %s", r.Status, r.Raw)
	}
	c := e.consentOf(t, ada, id)
	if c["state"] != "granted" || c["text_version"] != service.ClientConsentTextVersion || c["decided_at"] == nil || c["answered_by"] != "self" {
		t.Fatalf("designer's view once agreed: %v", c)
	}
	var age, by string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT age_band, answered_by FROM client_consent WHERE customer_id = $1`, id).Scan(&age, &by)
	})
	if age != "18_plus" || by != "self" {
		t.Fatalf("record: %s %s", age, by)
	}
	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'client_consent'`, ada.AccountID); n != 1 {
		t.Fatalf("the designer got %d notices", n)
	}
}

// A link that was forged, signed for another purpose, unsent, or already used gets nothing, and an answer decides once.
func TestClientConsentLinkSecurity(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	token := e.askConsent(t, ada, id)

	for name, bad := range map[string]string{
		"a forged signature": token[:len(token)-2] + "AA",
		"garbage":            "not-a-token",
		"empty":              "",
		"too long":           strings.Repeat("A", 500),
	} {
		for _, path := range []string{"open", "decision"} {
			r := e.call(t, nil, "POST", "/api/v1/client-consent/"+path, map[string]any{"token": bad, "decision": "agree"})
			if r.Status != 404 {
				t.Fatalf("%s on %s: %d %s", name, path, r.Status, r.Raw)
			}
		}
	}

	// Another purpose's token, signed with the same secret for an id that exists here.
	var askID string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id::text FROM client_consent WHERE customer_id = $1`, id).Scan(&askID)
	})
	expires := e.clock.now().Add(7 * 24 * time.Hour).Truncate(time.Second)
	parent, _ := auth.SignConsentLink(consentSecret, askID, expires)
	copyLink, _ := auth.SignCopyLink(consentSecret, askID, expires)
	for name, other := range map[string]string{"a parent link": parent, "a copy link": copyLink} {
		if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": other}); r.Status != 404 {
			t.Fatalf("%s opened a consent: %d %s", name, r.Status, r.Raw)
		}
		if r := e.answer(t, other, "agree"); r.Status != 404 {
			t.Fatalf("%s answered a consent: %d %s", name, r.Status, r.Raw)
		}
	}
	// A consent token does not open a copy or a parent link either.
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}); r.Status != 404 {
		t.Fatalf("a consent link opened a copy: %d", r.Status)
	}
	if r := e.call(t, nil, "POST", "/api/v1/parent-consent/open", map[string]any{"token": token}); r.Status != 404 {
		t.Fatalf("a consent link opened a parent approval: %d", r.Status)
	}

	// A well-signed link whose message never went out (sent_at unset) is as unknown as a forged one.
	var unsent string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var newID string
		if err := tx.QueryRow(ctx, `INSERT INTO client_consent (customer_id, designer_account_id, workspace_id, channel, recipient_hash, copy_hash, measures, created_at, expires_at)
			VALUES ($1, $2, $5, 'email', 'x', 'y', '["bust"]', $3, $4) RETURNING id::text`, id, ada.AccountID, e.clock.now(), expires, ada.WorkspaceID).Scan(&newID); err != nil {
			return err
		}
		var err error
		unsent, err = auth.SignClientConsentLink(consentSecret, newID, expires)
		return err
	})
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": unsent}); r.Status != 404 {
		t.Fatalf("an unsent link opened: %d %s", r.Status, r.Raw)
	}
	// A signature for another expiry than the row's is refused.
	other, _ := auth.SignClientConsentLink(consentSecret, askID, expires.Add(time.Hour))
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": other}); r.Status != 404 {
		t.Fatalf("a link with another expiry opened: %d", r.Status)
	}

	// Decide once, and withdraw only after agreeing.
	if r := e.answer(t, token, "withdraw"); r.Status != 409 || r.errCode(t) != "consent_not_granted" {
		t.Fatalf("withdraw before agreeing: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/decision", map[string]any{"token": token, "decision": "maybe"}); r.Status != 422 {
		t.Fatalf("an unknown decision: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, token, "agree"); r.Status != 200 {
		t.Fatalf("agree: %d %s", r.Status, r.Raw)
	}
	for _, d := range []string{"agree", "decline"} {
		if r := e.answer(t, token, d); r.Status != 409 || r.errCode(t) != "consent_already_decided" {
			t.Fatalf("replay of %s: %d %s", d, r.Status, r.Raw)
		}
	}
	if c := e.consentOf(t, ada, id); c["state"] != "granted" {
		t.Fatalf("a replay changed the answer: %v", c)
	}
}

// An unanswered link runs out after 7 days: it opens as expired and answers nothing.
func TestClientConsentLinkExpires(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	token := e.askConsent(t, ada, id)
	e.clock.advance(8 * 24 * time.Hour)
	view := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": token}).json(t)
	if view["state"] != "expired" || len(view["measures"].([]any)) != 0 {
		t.Fatalf("an expired link: %v", view)
	}
	if r := e.answer(t, token, "agree"); r.Status != 410 || r.errCode(t) != "consent_link_expired" {
		t.Fatalf("agree after expiry: %d %s", r.Status, r.Raw)
	}
	if c := e.consentOf(t, ada, id); c["state"] != "expired" {
		t.Fatalf("designer's view: %v", c)
	}
	// Asking again is allowed, and the new link works while the old one stays dead.
	fresh := e.askConsent(t, ada, id)
	if r := e.answer(t, fresh, "agree"); r.Status != 200 {
		t.Fatalf("agree on the new link: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, token, "agree"); r.Status == 200 {
		t.Fatal("the expired link answered")
	}
}

// Another designer's client is invisible: no ask, no cancel, and no status.
func TestClientConsentBelongsToTheClientsDesigner(t *testing.T) {
	e := srSetup(t)
	ada, bob := e.cbDesigner(t, "ada"), e.cbDesigner(t, "bob")
	id := e.consentClient(t, ada, "zed@client.example.com")
	if r := e.call(t, bob, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 404 {
		t.Fatalf("another designer asked: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, bob, "DELETE", "/api/v1/designer/clients/"+id+"/consent", nil); r.Status != 404 {
		t.Fatalf("another designer cancelled: %d %s", r.Status, r.Raw)
	}
	if e.mail.count() != 0 {
		t.Fatal("a refused ask sent an email")
	}
	token := e.askConsent(t, ada, id)
	if r := e.call(t, bob, "DELETE", "/api/v1/designer/clients/"+id+"/consent", nil); r.Status != 404 {
		t.Fatalf("another designer cancelled an open link: %d", r.Status)
	}
	if r := e.call(t, nil, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": token}); r.json(t)["state"] != "open" {
		t.Fatal("another designer's attempts closed the link")
	}
}

// One ask per client every 2 minutes, 20 a day per designer, 3 a day to one address from every designer (one generic
// answer), and a week's wait after a no.
func TestClientConsentLimits(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.askConsent(t, ada, id)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 429 {
		t.Fatalf("a second ask in the gap: %d %s", r.Status, r.Raw)
	}

	// Three asks to one address from different entries pass; the fourth is refused without saying why.
	send := func(who *service.Principal, contact string) srReply {
		e.clock.advance(3 * time.Minute)
		cid := e.consentClient(t, who, contact)
		return e.call(t, who, "POST", "/api/v1/designer/clients/"+cid+"/consent", map[string]any{"measures": []string{"bust"}})
	}
	for i := 0; i < 2; i++ {
		if r := send(ada, "zed@client.example.com"); r.Status != 200 {
			t.Fatalf("ask %d to the shared address: %d %s", i, r.Status, r.Raw)
		}
	}
	bob := e.cbDesigner(t, "bob")
	limited := send(bob, "zed@client.example.com")
	if limited.Status != 409 || limited.errCode(t) != "consent_unavailable" {
		t.Fatalf("the fourth ask to one address: %d %s", limited.Status, limited.Raw)
	}

	// A designer's day: 20 in all.
	for i := 0; i < 20; i++ {
		r := send(ada, fmt.Sprintf("c%d@client.example.com", i))
		if i < 20-3 && r.Status != 200 {
			t.Fatalf("ask %d: %d %s", i, r.Status, r.Raw)
		}
		if r.Status == 429 {
			if !strings.Contains(string(r.Raw), "client_consent_daily_limit") {
				t.Fatalf("limit body: %s", r.Raw)
			}
			return
		}
	}
	t.Fatal("a designer sent more than 20 in a day")
}

// Once asked, the latest answer decides whether the client may be measured or sent a copy; a client nobody asked is as
// before. Declining deletes what the designer held and keeps the ask closed for a week.
func TestClientConsentGatesMeasuringAndCopies(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("a client nobody asked: %d %s", r.Status, r.Raw)
	}
	token := e.askConsent(t, ada, id)

	// Pending: nothing new is measured and no copy goes out, tick or not.
	for name, r := range map[string]srReply{
		"tape":    e.measure(t, ada, id),
		"capture": e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", map[string]any{"input_height_cm": 170}),
		"copy":    e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true}),
	} {
		if r.Status != 409 || r.errCode(t) != "client_consent_required" || !strings.Contains(string(r.Raw), "pending") {
			t.Fatalf("%s while pending: %d %s", name, r.Status, r.Raw)
		}
	}

	if r := e.answer(t, token, "agree"); r.Status != 200 {
		t.Fatalf("agree: %d %s", r.Status, r.Raw)
	}
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure once agreed: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(3 * time.Minute)
	// The designer's own tick is no longer needed.
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{}); r.Status != 200 {
		t.Fatalf("copy once agreed: %d %s", r.Status, r.Raw)
	}
	copyMail := e.mail.sent[len(e.mail.sent)-1].Text
	copyLink := regexp.MustCompile(`/client-copy#([A-Za-z0-9_-]+)`).FindStringSubmatch(copyMail)[1]
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 409 || r.errCode(t) != "consent_already_granted" {
		t.Fatalf("asking a client who agreed: %d %s", r.Status, r.Raw)
	}

	// Withdrawing stops use at once and deletes the sessions and the copy links.
	if r := e.answer(t, token, "withdraw"); r.Status != 200 || r.json(t)["state"] != "withdrawn" {
		t.Fatalf("withdraw: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 0 {
		t.Fatalf("%d sessions survive a withdrawal", n)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": copyLink}); r.json(t)["state"] != "expired" || len(r.json(t)["measurements"].([]any)) != 0 {
		t.Fatalf("the copy link after a withdrawal: %s", r.Raw)
	}
	if c := e.consentOf(t, ada, id); c["state"] != "withdrawn" || c["withdrawn_at"] == nil {
		t.Fatalf("designer's view: %v", c)
	}
	if r := e.measure(t, ada, id); r.Status != 409 || r.errCode(t) != "client_consent_required" {
		t.Fatalf("measure after a withdrawal: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(3 * time.Minute)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 409 || r.errCode(t) != "consent_cooling_off" {
		t.Fatalf("asking again at once: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(8 * 24 * time.Hour)
	again := e.askConsent(t, ada, id)
	if r := e.answer(t, again, "decline"); r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("decline: %d %s", r.Status, r.Raw)
	}
	if r := e.measure(t, ada, id); r.Status != 409 {
		t.Fatalf("measure after a decline: %d %s", r.Status, r.Raw)
	}
	// The record of both answers stays.
	if n := e.scalar(t, `SELECT count(*) FROM client_consent WHERE customer_id = $1 AND decision IN ('granted', 'declined')`, id); n != 2 {
		t.Fatalf("%d answers kept", n)
	}
}

// A decline before anything is saved leaves an empty entry the designer can delete; saved photos go from storage.
func TestClientConsentDeclineDeletesWhatWasHeld(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure: %d %s", r.Status, r.Raw)
	}
	token := e.askConsent(t, ada, id)
	if r := e.answer(t, token, "decline"); r.Status != 200 {
		t.Fatalf("decline: %d %s", r.Status, r.Raw)
	}
	d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil).json(t)
	if len(d["sessions"].([]any)) != 0 || d["name"] != "Zed Client" {
		t.Fatalf("the entry after a decline: %v", d)
	}
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil); r.Status != 204 {
		t.Fatalf("delete the entry: %d %s", r.Status, r.Raw)
	}
}

// An adult answers for themselves, a 13 to 17 customer is answered for by a parent or guardian, and under 13 can only
// decline; an answer on an older version of the text is refused.
func TestClientConsentAgeRules(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	token := e.askConsent(t, ada, id)
	send := func(decision, age, by, version string) srReply {
		return e.call(t, nil, "POST", "/api/v1/client-consent/decision", map[string]any{"token": token, "decision": decision, "text_version": version, "age_band": age, "answered_by": by})
	}
	v := service.ClientConsentTextVersion
	for name, c := range map[string]struct {
		age, by string
		status  int
		code    string
	}{
		"a teen answering themselves": {"13_17", "self", 422, ""},
		"an adult via a parent":       {"18_plus", "parent", 422, ""},
		"under 13 agreeing":           {"under_13", "self", 422, "consent_age_not_allowed"},
		"under 13 via a parent":       {"under_13", "parent", 422, "consent_age_not_allowed"},
		"no age":                      {"", "self", 422, ""},
	} {
		r := send("agree", c.age, c.by, v)
		if r.Status != c.status || (c.code != "" && r.errCode(t) != c.code) {
			t.Fatalf("%s: %d %s", name, r.Status, r.Raw)
		}
	}
	if r := send("agree", "18_plus", "self", "0"); r.Status != 409 || r.errCode(t) != "consent_text_changed" {
		t.Fatalf("an old text: %d %s", r.Status, r.Raw)
	}
	if c := e.consentOf(t, ada, id); c["state"] != "pending" {
		t.Fatalf("a refused answer changed the state: %v", c)
	}
	if r := send("agree", "13_17", "parent", v); r.Status != 200 || r.json(t)["answered_by"] != "parent" {
		t.Fatalf("a parent agreeing for a teen: %d %s", r.Status, r.Raw)
	}

	// Under 13 declines.
	e.clock.advance(3 * time.Minute)
	other := e.consentClient(t, ada, "kid@client.example.com")
	kid := e.askConsent(t, ada, other)
	r := e.call(t, nil, "POST", "/api/v1/client-consent/decision", map[string]any{"token": kid, "decision": "decline", "text_version": v, "age_band": "under_13", "answered_by": "self"})
	if r.Status != 200 || r.json(t)["state"] != "declined" {
		t.Fatalf("under 13 declining: %d %s", r.Status, r.Raw)
	}
}

// The contact on the entry decides the channel (a phone gets a text), a changed contact closes a link nobody answered,
// and the designer can cancel one so the entry reads as never asked.
func TestClientConsentTextCancelAndContactChange(t *testing.T) {
	e := srSetup(t)
	box := &textbox{}
	e.s.SMS = box
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "+234 800 000 0000")
	r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}})
	if r.Status != 200 || r.json(t)["channel"] != "sms" {
		t.Fatalf("ask: %d %s", r.Status, r.Raw)
	}
	if len(box.sent) != 1 || box.sent[0].to != "+2348000000000" || !consentToken.MatchString(box.sent[0].text) {
		t.Fatalf("text: %+v", box.sent)
	}
	token := consentToken.FindStringSubmatch(box.sent[0].text)[1]

	if r := e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"contact": "new@client.example.com"}); r.Status != 200 {
		t.Fatalf("change the contact: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, token, "agree"); r.Status != 404 {
		t.Fatalf("a link to the old contact answered: %d %s", r.Status, r.Raw)
	}
	if c := e.consentOf(t, ada, id); c != nil {
		t.Fatalf("a cancelled ask still shows: %v", c)
	}
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("a client whose ask was cancelled works as before: %d %s", r.Status, r.Raw)
	}

	e.clock.advance(3 * time.Minute)
	live := e.askConsent(t, ada, id)
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id+"/consent", nil); r.Status != 204 {
		t.Fatalf("cancel: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": live}); r.json(t)["state"] != "expired" {
		t.Fatalf("a cancelled link: %s", r.Raw)
	}
	// An answer is the customer's: cancelling does not undo it.
	e.clock.advance(3 * time.Minute)
	last := e.askConsent(t, ada, id)
	e.answer(t, last, "agree")
	e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id+"/consent", nil)
	if c := e.consentOf(t, ada, id); c["state"] != "granted" {
		t.Fatalf("cancel undid an answer: %v", c)
	}
}

// A sent link replaces an older unanswered one, and a member of the designer's workspace can ask and cancel for the
// entry.
func TestClientConsentNewestLinkWinsAndMembersAct(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	first := e.askConsent(t, ada, id)
	e.clock.advance(3 * time.Minute)
	second := e.askConsent(t, ada, id)
	if r := e.answer(t, first, "agree"); r.Status != 410 {
		t.Fatalf("the replaced link answered: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, second, "agree"); r.Status != 200 {
		t.Fatalf("the newest link: %d %s", r.Status, r.Raw)
	}

	bob := e.cbDesigner(t, "bob")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO workspace_member (workspace_id, account_id, role) VALUES ($1, $2, 'member')`, ada.WorkspaceID, bob.AccountID)
		return err
	})
	member := *bob
	member.WorkspaceID = ada.WorkspaceID
	other := e.consentClient(t, ada, "m@client.example.com")
	if _, err := e.s.AskClientConsent(context.Background(), &member, other, service.ClientConsentInput{Measures: []string{"bust"}}); err != nil {
		t.Fatalf("member ask: %v", err)
	}
	if err := e.s.CancelClientConsent(context.Background(), &member, other); err != nil {
		t.Fatalf("member cancel: %v", err)
	}
	if c := e.consentOf(t, ada, other); c != nil {
		t.Fatalf("the member's cancel left %v", c)
	}
}

// A client linked to an Apparule account is under its share; asking measures nobody who was not named.
func TestClientConsentAskNeedsAContactAndMeasures(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	noContact := e.call(t, ada, "POST", "/api/v1/designer/clients", map[string]any{"name": "No Contact"}).json(t)["id"].(string)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+noContact+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 422 {
		t.Fatalf("no contact: %d %s", r.Status, r.Raw)
	}
	id := e.consentClient(t, ada, "zed@client.example.com")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{}); r.Status != 422 {
		t.Fatalf("no measures to name: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"Not Snake"}}); r.Status != 422 {
		t.Fatalf("a bad measure name: %d %s", r.Status, r.Raw)
	}
	// With nothing named, the client's saved measures are listed.
	e.measure(t, ada, id)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{}); r.Status != 200 {
		t.Fatalf("saved measures stand in: %d %s", r.Status, r.Raw)
	}
	if !strings.Contains(e.mail.sent[0].Text, "Waist") {
		t.Fatalf("the email lacks the saved measures: %s", e.mail.sent[0].Text)
	}
}

// A withdrawal that lands while a measurement is being written must not let the measurement through: the write takes
// the client's consent lock and reads the answer under it, so a request that waited on the lock sees the new answer.
func TestClientConsentIsCheckedUnderTheLockThatTheWriteHolds(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	token := e.askConsent(t, ada, id)
	if r := e.answer(t, token, "agree"); r.Status != 200 {
		t.Fatalf("agree: %d %s", r.Status, r.Raw)
	}
	ctx := context.Background()
	for name, send := range map[string]func() srReply{
		"tape": func() srReply { return e.measure(t, ada, id) },
		"capture": func() srReply {
			return e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", map[string]any{"input_height_cm": 170})
		},
	} {
		held := make(chan struct{})
		release := make(chan struct{})
		done := make(chan error, 1)
		go func() {
			done <- e.db.AsSystem(ctx, func(tx pgx.Tx) error {
				if err := repository.LockClientConsentCustomer(ctx, tx, id); err != nil {
					return err
				}
				close(held)
				<-release
				// The customer withdraws while the designer's request waits on the lock.
				_, err := tx.Exec(ctx, `UPDATE client_consent SET revoked_at = now() WHERE customer_id = $1 AND decision = 'granted'`, id)
				if err != nil {
					return err
				}
				_, err = tx.Exec(ctx, `DELETE FROM measurement_session WHERE customer_id = $1`, id)
				return err
			})
		}()
		<-held
		reply := make(chan srReply, 1)
		go func() { reply <- send() }()
		select {
		case r := <-reply:
			t.Fatalf("%s did not wait for the consent lock: %d %s", name, r.Status, r.Raw)
		case <-time.After(400 * time.Millisecond):
		}
		close(release)
		if err := <-done; err != nil {
			t.Fatal(err)
		}
		if r := <-reply; r.Status != 409 || r.errCode(t) != "client_consent_required" {
			t.Fatalf("%s after the withdrawal: %d %s", name, r.Status, r.Raw)
		}
		if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 0 {
			t.Fatalf("%s left %d sessions behind", name, n)
		}
		// Back to agreed for the next round.
		e.exec(t, `UPDATE client_consent SET revoked_at = NULL WHERE customer_id = $1 AND decision = 'granted'`, id)
	}
}

// A capture result that arrives after the client was asked again, or withdrew, is dropped with its photos.
func TestClientConsentDropsACaptureResultOnceConsentIsGone(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	token := e.askConsent(t, ada, id)
	e.answer(t, token, "agree")
	var session string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
			SELECT workspace_id, id, 'mediapipe_2d_v2', 'processing', 'women', 1 FROM customer WHERE id = $1 RETURNING id`, id).Scan(&session)
	})
	// The customer withdraws: the withdrawal erases sessions, then a new ask is pending, so a straggling result finds none
	// to write to. Put one back, as the pipeline would have it in flight, to prove the check itself.
	e.answer(t, token, "withdraw")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
			SELECT workspace_id, id, 'mediapipe_2d_v2', 'processing', 'women', 1 FROM customer WHERE id = $1 RETURNING id`, id).Scan(&session)
	})
	raw, _ := json.Marshal(map[string]any{"session_id": session, "attempt": 1, "status": "measured", "method": "mediapipe_2d_v2",
		"thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
		"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.74}}, "meta": map[string]any{}})
	if err := e.s.OnCaptureMeasured(context.Background(), raw); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE id = $1`, session); n != 0 {
		t.Fatal("a result for a client who withdrew was kept")
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement WHERE session_id = $1`, session); n != 0 {
		t.Fatal("measurements of a dropped result remain")
	}
}

// A link sent to a contact the designer has since replaced shows nothing of the client or the designer, takes no new
// answer, and can still withdraw an agreement. The agreement stops counting: the designer's measuring is refused until
// the new contact agrees.
func TestClientConsentLinkToAnOldContactOnlyWithdraws(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "old@client.example.com")
	oldLink := e.askConsent(t, ada, id)
	if r := e.answer(t, oldLink, "agree"); r.Status != 200 {
		t.Fatalf("agree: %d %s", r.Status, r.Raw)
	}
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure once agreed: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"contact": "new@client.example.com"}); r.Status != 200 {
		t.Fatalf("change the contact: %d %s", r.Status, r.Raw)
	}
	// The agreement is superseded: no consent until the new contact agrees.
	if r := e.measure(t, ada, id); r.Status != 409 || r.errCode(t) != "client_consent_required" {
		t.Fatalf("measuring on the old contact's agreement: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 409 {
		t.Fatalf("a copy on the old contact's agreement: %d %s", r.Status, r.Raw)
	}
	// The old link shows no details, takes no new answer, but can withdraw.
	r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": oldLink})
	if r.Status != 200 || r.json(t)["state"] != "granted" || strings.Contains(string(r.Raw), "Zed") || strings.Contains(string(r.Raw), "ada") ||
		len(r.json(t)["measures"].([]any)) != 0 {
		t.Fatalf("the old link shows the client: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, oldLink, "decline"); r.Status != 404 {
		t.Fatalf("the old link took a new answer: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, oldLink, "withdraw"); r.Status != 200 || r.json(t)["state"] != "withdrawn" || strings.Contains(string(r.Raw), "Zed") {
		t.Fatalf("the old link could not withdraw: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 0 {
		t.Fatalf("a withdrawal left %d sessions", n)
	}
	// The designer reads the grant as superseded until a new link to the new contact is answered.
	if c := e.consentOf(t, ada, id); c["state"] != "withdrawn" {
		t.Fatalf("designer's view: %v", c)
	}
}

func TestClientConsentSupersededAgreementNeedsANewLink(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "old@client.example.com")
	oldLink := e.askConsent(t, ada, id)
	e.answer(t, oldLink, "agree")
	e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"contact": "new@client.example.com"})
	if c := e.consentOf(t, ada, id); c["state"] != "expired" {
		t.Fatalf("a superseded agreement reads %v", c)
	}
	e.clock.advance(3 * time.Minute)
	newLink := e.askConsent(t, ada, id) // not consent_already_granted
	if r := e.measure(t, ada, id); r.Status != 409 {
		t.Fatalf("measuring while the new contact has not answered: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": newLink}); r.Status != 200 || r.json(t)["client_name"] != "Zed Client" {
		t.Fatalf("the new link: %d %s", r.Status, r.Raw)
	}
	if r := e.answer(t, newLink, "agree"); r.Status != 200 {
		t.Fatalf("agree on the new contact: %d %s", r.Status, r.Raw)
	}
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure once the new contact agreed: %d %s", r.Status, r.Raw)
	}
	e.exec(t, `UPDATE measurement_session SET created_at = $2 WHERE customer_id = $1`, id, e.clock.now().Add(time.Minute))
	// The old contact's link can still be used to withdraw. The agreement it gave was replaced by one to another address:
	// the withdrawal erases what that agreement covered (nothing was recorded in that period here) and tells the person so.
	// The current contact's agreement is suspended for staff, with its data kept.
	r := e.answer(t, oldLink, "withdraw")
	if r.Status != 200 || r.json(t)["state"] != "withdrawn" || strings.Contains(string(r.Raw), "Zed") {
		t.Fatalf("the old link after a newer agreement: %d %s", r.Status, r.Raw)
	}
	if c := e.consentOf(t, ada, id); c["state"] != "suspended" {
		t.Fatalf("the current contact's agreement after the old link withdrew: %v", c)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 1 {
		t.Fatalf("the current contact's data was touched: %d sessions", n)
	}
	if r := e.measure(t, ada, id); r.Status != 409 {
		t.Fatalf("measuring while suspended: %d %s", r.Status, r.Raw)
	}
}

// A result for an older attempt, or one that lands on a saved session, never deletes it because consent is pending.
func TestClientConsentStaleResultKeepsASavedSession(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	var session string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
			SELECT workspace_id, id, 'mediapipe_2d_v2', 'complete', 'women', 2 FROM customer WHERE id = $1 RETURNING id`, id).Scan(&session)
	})
	e.askConsent(t, ada, id) // pending
	raw, _ := json.Marshal(map[string]any{"session_id": session, "attempt": 1, "status": "measured", "method": "mediapipe_2d_v2",
		"thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
		"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.74}}, "meta": map[string]any{}})
	if err := e.s.OnCaptureMeasured(context.Background(), raw); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE id = $1`, session); n != 1 {
		t.Fatal("a stale result deleted a saved session")
	}
}

// Deleting the entry and making it again does not reset the gap, the cooling-off or the daily count.
func TestClientConsentRecordOutlivesTheEntry(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	link := e.askConsent(t, ada, id)
	if r := e.answer(t, link, "decline"); r.Status != 200 {
		t.Fatalf("decline: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil); r.Status != 204 {
		t.Fatalf("delete: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_consent WHERE customer_id IS NULL AND decision = 'declined'`); n != 1 {
		t.Fatalf("the decline did not outlive the entry: %d", n)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": link}); r.Status != 404 {
		t.Fatalf("a link of a deleted entry opened: %d %s", r.Status, r.Raw)
	}
	again := e.consentClient(t, ada, "ZED@client.example.com")
	e.clock.advance(3 * time.Minute)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+again+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 409 || r.errCode(t) != "consent_cooling_off" {
		t.Fatalf("a re-created entry reset the cooling-off: %d %s", r.Status, r.Raw)
	}
}

// The gap and the cooling-off hold for the workspace: another member asking a re-created entry is refused too.
func TestClientConsentCoolingOffHoldsForEveryMemberAfterADelete(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	bob := e.cbDesigner(t, "bob")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO workspace_member (workspace_id, account_id, role) VALUES ($1, $2, 'member')`, ada.WorkspaceID, bob.AccountID)
		return err
	})
	member := *bob
	member.WorkspaceID = ada.WorkspaceID
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "decline")
	e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil)
	again := e.consentClient(t, ada, "zed@client.example.com")
	e.clock.advance(3 * time.Minute)
	_, err := e.s.AskClientConsent(context.Background(), &member, again, service.ClientConsentInput{Measures: []string{"bust"}})
	var ae *service.Error
	if !errors.As(err, &ae) || ae.Code != "consent_cooling_off" {
		t.Fatalf("another member asked a re-created entry: %v", err)
	}
}

// conflictSetup builds the case the withdrawal rule is about: a client agrees from a real contact and is measured, the
// designer changes the contact, the new contact agrees and the client is measured again. It returns the old link, the
// standing (current contact's) agreement and when the first session was recorded.
type conflictCase struct {
	oldLink, standing string
	firstAt           time.Time
}

func (e *srEnv) conflictSetup(t *testing.T, ada *service.Principal, id string) conflictCase {
	t.Helper()
	var c conflictCase
	c.oldLink = e.askConsent(t, ada, id)
	e.answer(t, c.oldLink, "agree")
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure: %d %s", r.Status, r.Raw)
	}
	// Sessions are stamped by the database; put them on the test clock so each period is exact.
	c.firstAt = e.clock.now()
	e.exec(t, `UPDATE measurement_session SET created_at = $2 WHERE customer_id = $1`, id, c.firstAt)
	e.clock.advance(time.Minute)
	e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"contact": "designer-owned@example.com"})
	e.clock.advance(3 * time.Minute)
	e.answer(t, e.askConsent(t, ada, id), "agree")
	e.clock.advance(time.Minute)
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure after the new agreement: %d %s", r.Status, r.Raw)
	}
	e.exec(t, `UPDATE measurement_session SET created_at = $2 WHERE customer_id = $1 AND created_at <> $3`, id, e.clock.now(), c.firstAt)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id::text FROM client_consent WHERE customer_id = $1 AND decision = 'granted' AND superseded_at IS NULL`, id).Scan(&c.standing)
	})
	return c
}

// The old contact's link withdraws after a later agreement to another address. What was recorded under the withdrawn
// agreement is erased, staff get a report, and the current agreement is suspended, not revoked and not erased: nothing is
// processed under it until staff uphold or void it.
func TestClientConsentConflictSuspendsTheStandingAgreement(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "real@client.example.com")
	c := e.conflictSetup(t, ada, id)

	r := e.answer(t, c.oldLink, "withdraw")
	if r.Status != 200 || r.json(t)["state"] != "withdrawn" || strings.Contains(string(r.Raw), "Zed") {
		t.Fatalf("the real person's withdrawal: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1 AND created_at = $2`, id, c.firstAt); n != 0 {
		t.Fatal("what the withdrawn agreement covered was kept")
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 1 {
		t.Fatalf("what the current agreement covers was erased: %d sessions", n)
	}
	// Suspended: the designer's writes and reads of what is held are refused, and nothing is revoked.
	if cs := e.consentOf(t, ada, id); cs["state"] != "suspended" {
		t.Fatalf("the current agreement: %v", cs)
	}
	if r := e.measure(t, ada, id); r.Status != 409 || r.errCode(t) != "client_consent_required" || !strings.Contains(string(r.Raw), "suspended") {
		t.Fatalf("a write while suspended: %d %s", r.Status, r.Raw)
	}
	detail := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil).json(t)
	if s, _ := detail["sessions"].([]any); len(s) != 0 {
		t.Fatalf("a suspended client's sessions are shown: %v", s)
	}
	var kept string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id::text FROM measurement_session WHERE customer_id = $1`, id).Scan(&kept)
	})
	if r := e.call(t, ada, "GET", "/api/v1/sessions/"+kept, nil); r.Status != 409 {
		t.Fatalf("a session read while suspended: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_consent WHERE customer_id = $1 AND decision = 'granted' AND revoked_at IS NOT NULL`, id); n != 1 {
		t.Fatalf("only the withdrawn agreement is revoked: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM report WHERE source = 'system' AND subject_kind = 'account' AND detail LIKE 'Consent conflict:%Consent id: `+c.standing+`%'`); n != 1 {
		t.Fatalf("staff reports: %d", n)
	}
	if again := e.answer(t, c.oldLink, "withdraw"); again.Status != 200 {
		t.Fatalf("a repeat: %d %s", again.Status, again.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM report WHERE source = 'system' AND detail LIKE 'Consent conflict:%'`); n != 1 {
		t.Fatalf("a repeat filed another report: %d", n)
	}
}

func (e *srEnv) staff(t *testing.T) *service.Principal {
	t.Helper()
	st := e.cbPerson(t, "staffer")
	e.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, st.AccountID)
	return st
}

// Staff uphold a suspended agreement and it counts again; or void it and it is withdrawn and its data erased. Both close
// the report, need the staff capability, and answer 409 once the agreement is not waiting.
func TestClientConsentStaffUpholdOrVoidASuspendedAgreement(t *testing.T) {
	for _, outcome := range []string{"uphold", "void"} {
		t.Run(outcome, func(t *testing.T) {
			e := srSetup(t)
			ada := e.cbDesigner(t, "ada")
			id := e.consentClient(t, ada, "real@client.example.com")
			c := e.conflictSetup(t, ada, id)
			e.answer(t, c.oldLink, "withdraw")
			path := "/api/v1/moderation/consents/" + c.standing + "/" + outcome
			if r := e.call(t, ada, "POST", path, nil); r.Status != 403 {
				t.Fatalf("a designer settled it: %d %s", r.Status, r.Raw)
			}
			st := e.staff(t)
			if r := e.call(t, st, "POST", "/api/v1/moderation/consents/00000000-0000-4000-8000-000000000000/"+outcome, nil); r.Status != 404 {
				t.Fatalf("an unknown agreement: %d %s", r.Status, r.Raw)
			}
			if r := e.call(t, st, "POST", path, nil); r.Status != 200 {
				t.Fatalf("%s: %d %s", outcome, r.Status, r.Raw)
			}
			if r := e.call(t, st, "POST", path, nil); r.Status != 409 || r.errCode(t) != "consent_not_suspended" {
				t.Fatalf("a second %s: %d %s", outcome, r.Status, r.Raw)
			}
			if n := e.scalar(t, `SELECT count(*) FROM report WHERE detail LIKE 'Consent conflict:%' AND status = 'actioned' AND actioned_by IS NOT NULL`); n != 1 {
				t.Fatalf("the report was not closed with the staff account: %d", n)
			}
			if outcome == "uphold" {
				if cs := e.consentOf(t, ada, id); cs["state"] != "granted" {
					t.Fatalf("after uphold: %v", cs)
				}
				if r := e.measure(t, ada, id); r.Status != 201 {
					t.Fatalf("measuring after uphold: %d %s", r.Status, r.Raw)
				}
				if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 2 {
					t.Fatalf("uphold changed the data: %d sessions", n)
				}
				return
			}
			if cs := e.consentOf(t, ada, id); cs["state"] != "withdrawn" {
				t.Fatalf("after void: %v", cs)
			}
			if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 0 {
				t.Fatalf("void left %d sessions", n)
			}
			if r := e.measure(t, ada, id); r.Status != 409 {
				t.Fatalf("measuring after void: %d %s", r.Status, r.Raw)
			}
		})
	}
}

// The erasure window starts at the earliest agreement of the unbroken run to the withdrawer's recipient, and copies are
// matched by when their measurements were taken, plus every copy sent to that recipient.
func TestClientConsentWindowStartsAtTheUnbrokenRunAndCopiesFollowMeasuredAt(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "real@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "agree") // R1, at t0
	t0 := e.clock.now()
	// R2: the same recipient agrees again an hour later; it replaces R1.
	e.exec(t, `INSERT INTO client_consent (customer_id, designer_account_id, workspace_id, channel, recipient_hash, copy_hash, measures, created_at, expires_at, sent_at,
			decision, decided_at, text_version, age_band, answered_by)
		SELECT customer_id, designer_account_id, workspace_id, channel, recipient_hash, 'copy-real', measures, created_at + interval '1 hour', expires_at + interval '1 hour', sent_at,
			'granted', decided_at + interval '1 hour', text_version, age_band, answered_by FROM client_consent WHERE customer_id = $1`, id)
	e.clock.advance(5 * time.Hour)
	e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+id, map[string]any{"contact": "designer-owned@example.com"})
	e.clock.advance(3 * time.Minute)
	e.answer(t, e.askConsent(t, ada, id), "agree") // G, at about t0 + 5h; it supersedes R1 and R2

	session := func(at time.Time) {
		e.exec(t, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt, created_at)
			SELECT workspace_id, id, 'mediapipe_2d_v2', 'complete', 'women', 1, $2 FROM customer WHERE id = $1`, id, at)
	}
	session(t0.Add(-time.Hour))                   // before the run: kept
	session(t0.Add(10 * time.Minute))             // under R1: erased
	session(t0.Add(2 * time.Hour))                // under R2: erased, because the run starts at R1
	session(t0.Add(5*time.Hour + 10*time.Minute)) // under G: kept
	copyAt := func(measured time.Time, hash string) {
		e.exec(t, `INSERT INTO client_copy (customer_id, designer_account_id, channel, recipient_hash, measurements, measured_at, consent_confirmed_at, created_at, expires_at, sent_at)
			SELECT id, $4, 'email', $3, '[{"name":"bust","value_cm":90}]', $2, now(), now(), now() + interval '7 days', now() FROM customer WHERE id = $1`, id, measured, hash, ada.AccountID)
	}
	copyAt(t0.Add(30*time.Minute), "copy-other") // measured in the window: revoked
	copyAt(t0.Add(-2*time.Hour), "copy-real")    // sent to the withdrawer's recipient: revoked
	copyAt(t0.Add(6*time.Hour), "copy-other")    // measured after the conflicting agreement: kept

	// The link of R2, the newest agreement to the real recipient.
	var r2Link string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var rid string
		var expires time.Time
		if err := tx.QueryRow(ctx, `SELECT id::text, expires_at FROM client_consent WHERE customer_id = $1 AND copy_hash = 'copy-real'`, id).Scan(&rid, &expires); err != nil {
			return err
		}
		var err error
		r2Link, err = auth.SignClientConsentLink(consentSecret, rid, expires)
		return err
	})
	if r := e.answer(t, r2Link, "withdraw"); r.Status != 200 || r.json(t)["state"] != "withdrawn" {
		t.Fatalf("withdraw from the second agreement: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 2 {
		t.Fatalf("the window should erase the two sessions under the run and keep the other two: %d remain", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1 AND created_at < $2`, id, t0); n != 1 {
		t.Fatal("the session before the run was erased")
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_copy WHERE customer_id = $1 AND revoked_at IS NOT NULL AND measurements = '[]'::jsonb`, id); n != 2 {
		t.Fatalf("copies revoked and cleared: %d, want the one measured in the window and the one sent to the recipient", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_copy WHERE customer_id = $1 AND revoked_at IS NULL`, id); n != 1 {
		t.Fatalf("the copy measured after the conflicting agreement was touched: %d live", n)
	}
}

// The same person agreed again, so withdrawing the older agreement revokes that row only.
func TestClientConsentWithdrawFromAReplacedAgreementToTheSameRecipient(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	oldLink := e.askConsent(t, ada, id)
	e.answer(t, oldLink, "agree")
	if r := e.measure(t, ada, id); r.Status != 201 {
		t.Fatalf("measure: %d %s", r.Status, r.Raw)
	}
	// A later agreement to the same recipient hash replaces the first.
	e.exec(t, `INSERT INTO client_consent (customer_id, designer_account_id, workspace_id, channel, recipient_hash, copy_hash, measures, created_at, expires_at, sent_at,
			decision, decided_at, text_version, age_band, answered_by)
		SELECT customer_id, designer_account_id, workspace_id, channel, recipient_hash, copy_hash, measures, created_at + interval '1 hour', expires_at + interval '1 hour', sent_at,
			'granted', decided_at + interval '1 hour', text_version, age_band, answered_by FROM client_consent WHERE customer_id = $1`, id)
	e.exec(t, `UPDATE client_consent SET superseded_at = now() WHERE customer_id = $1 AND created_at = (SELECT min(created_at) FROM client_consent WHERE customer_id = $1)`, id)
	open := e.call(t, nil, "POST", "/api/v1/client-consent/open", map[string]any{"token": oldLink})
	if open.Status != 200 || open.json(t)["state"] != "replaced" || open.json(t)["withdrawn_at"] != nil || open.json(t)["client_name"] != "" {
		t.Fatalf("the replaced link before withdrawing (state replaced, no details, nothing withdrawn yet): %d %s", open.Status, open.Raw)
	}
	r := e.answer(t, oldLink, "withdraw")
	if r.Status != 200 || r.json(t)["state"] != "replaced" || r.json(t)["withdrawn_at"] == nil || r.json(t)["client_name"] != "" {
		t.Fatalf("withdraw from a replaced agreement to the same recipient: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 1 {
		t.Fatalf("the same person agreed again, yet %d sessions remain", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM client_consent WHERE customer_id = $1 AND revoked_at IS NOT NULL`, id); n != 1 {
		t.Fatalf("%d agreements revoked", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM report WHERE source = 'system' AND detail LIKE 'Consent conflict:%'`); n != 0 {
		t.Fatalf("a report was filed: %d", n)
	}
}

// A client whose contact was cleared after they agreed still reads: the contact is nullable, and the agreement is
// superseded because it no longer matches.
func TestClientConsentSurvivesAClearedContact(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "agree")
	e.exec(t, `UPDATE customer SET contact = NULL WHERE id = $1`, id)
	if r := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil); r.Status != 200 {
		t.Fatalf("detail with no contact: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "GET", "/api/v1/designer/clients", nil); r.Status != 200 {
		t.Fatalf("list with no contact: %d %s", r.Status, r.Raw)
	}
	if r := e.measure(t, ada, id); r.Status != 409 || r.errCode(t) != "client_consent_required" {
		t.Fatalf("measuring with no contact: %d %s", r.Status, r.Raw)
	}
}

// Deleting a client who said no, and making the entry again with the same contact, does not lift the gate: the new entry
// inherits the answer given for that contact in the workspace, and cannot be measured until it has agreed.
func TestClientConsentGateSurvivesDeletingAndRecreatingTheEntry(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "decline")
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil); r.Status != 204 {
		t.Fatalf("delete: %d %s", r.Status, r.Raw)
	}
	again := e.consentClient(t, ada, "ZED@client.example.com")
	if r := e.measure(t, ada, again); r.Status != 409 || r.errCode(t) != "client_consent_required" || !strings.Contains(string(r.Raw), "declined") {
		t.Fatalf("measuring a re-created entry after a decline: %d %s", r.Status, r.Raw)
	}
	// The screen says what the gate says: the entry reads Declined, inherited, with the date asking opens again.
	c := e.consentOf(t, ada, again)
	if c["state"] != "declined" || c["inherited"] != true || c["ask_again_after"] == nil {
		t.Fatalf("the re-created entry reads %v", c)
	}
	var listed map[string]any
	for _, it := range e.call(t, ada, "GET", "/api/v1/designer/clients", nil).json(t)["items"].([]any) {
		if row := it.(map[string]any); row["id"] == again {
			listed, _ = row["consent"].(map[string]any)
		}
	}
	if listed["state"] != "declined" || listed["inherited"] != true {
		t.Fatalf("the book lists the re-created entry as %v", listed)
	}
	// The cooling-off holds too, and a new agreement lifts the gate.
	e.clock.advance(3 * time.Minute)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+again+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 409 || r.errCode(t) != "consent_cooling_off" {
		t.Fatalf("asking inside the cooling-off: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(8 * 24 * time.Hour)
	if c := e.consentOf(t, ada, again); c["state"] != "declined" || c["ask_again_after"] != nil {
		t.Fatalf("after the cooling-off the entry reads %v", c)
	}
	e.answer(t, e.askConsent(t, ada, again), "agree")
	if r := e.measure(t, ada, again); r.Status != 201 {
		t.Fatalf("measuring once the new entry agreed: %d %s", r.Status, r.Raw)
	}
	// A contact nobody asked about is not gated.
	fresh := e.consentClient(t, ada, "someone@else.example.com")
	if r := e.measure(t, ada, fresh); r.Status != 201 {
		t.Fatalf("a contact never asked: %d %s", r.Status, r.Raw)
	}
}

// An agreement does not carry over to a re-created entry: it reads "needs a new agreement" and can be asked at once.
func TestClientConsentRecreatedEntryAfterAnAgreementNeedsANewOne(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "agree")
	e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil)
	again := e.consentClient(t, ada, "zed@client.example.com")
	if c := e.consentOf(t, ada, again); c["state"] != "needs_agreement" || c["inherited"] != true || c["ask_again_after"] != nil {
		t.Fatalf("a re-created entry after an agreement reads %v", c)
	}
	if r := e.measure(t, ada, again); r.Status != 409 || r.errCode(t) != "client_consent_required" {
		t.Fatalf("measuring: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(3 * time.Minute)
	e.askConsent(t, ada, again)
}

// The book reads each entry's inherited answer in the same few queries however many entries there are: no query per client.
func TestClientListInheritedConsentCostsTheSameQueriesForOneEntryOrMany(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	made := 0
	remake := func(n int) {
		for i := 0; i < n; i++ {
			made++
			contact := fmt.Sprintf("remade%d@client.example.com", made)
			id := e.consentClient(t, ada, contact)
			e.answer(t, e.askConsent(t, ada, id), "decline")
			e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+id, nil)
			e.consentClient(t, ada, contact)
			e.clock.advance(3 * time.Minute)
		}
	}
	cfg := e.s.DB.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	list := func(want int) int64 {
		t.Helper()
		e.call(t, ada, "GET", "/api/v1/designer/clients", nil) // the first call prepares its statements
		count.n.Store(0)
		r := e.call(t, ada, "GET", "/api/v1/designer/clients", nil)
		inherited := 0
		for _, it := range r.json(t)["items"].([]any) {
			if c, _ := it.(map[string]any)["consent"].(map[string]any); c != nil && c["inherited"] == true {
				inherited++
			}
		}
		if inherited != want {
			t.Fatalf("the book lists %d inherited entries, want %d: %s", inherited, want, r.Raw)
		}
		return count.n.Load()
	}
	e.s.DB = &repository.DB{Pool: pool}
	remake(1)
	one := list(1)
	remake(5)
	many := list(6)
	if one != many {
		t.Fatalf("the book made %d round trips with one inherited entry and %d with six", one, many)
	}
}
