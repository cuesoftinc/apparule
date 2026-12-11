package service_test

import (
	"regexp"
	"strings"
	"testing"
	"time"
)

var copyToken = regexp.MustCompile(`/client-copy#([A-Za-z0-9_-]+)`)

// sendCopy makes a designer's client with the contact, measures them and sends their copy.
func (e *srEnv) sendCopy(t *testing.T, contact string) (designerID, clientID string, reply srReply) {
	t.Helper()
	ada := e.cbDesigner(t, "ada")
	r := e.call(t, ada, "POST", "/api/v1/designer/clients", map[string]any{"name": "Zed Client", "contact": contact, "template": "women"})
	if r.Status != 201 {
		t.Fatalf("create client: %d %s", r.Status, r.Raw)
	}
	clientID = r.json(t)["id"].(string)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 72.4}, map[string]any{"name": "bust", "value_cm": 88}}}); r.Status != 201 {
		t.Fatalf("measure: %d %s", r.Status, r.Raw)
	}
	return ada.AccountID, clientID, e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/copy", map[string]any{"consent_confirmed": true})
}

// The designer sends a client their copy by email: it needs the client's agreement ticked, carries the values and
// a link, and a second send inside the gap waits.
func TestClientCopyIsEmailedWithItsLink(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	r := e.call(t, ada, "POST", "/api/v1/designer/clients", map[string]any{"name": "Zed Client", "contact": "zed@client.example.com"})
	id := r.json(t)["id"].(string)
	e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 72.4}}})

	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{}); r.Status != 422 {
		t.Fatalf("without the client's agreement: %d %s", r.Status, r.Raw)
	}
	r = e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true})
	if r.Status != 200 || r.json(t)["channel"] != "email" || r.json(t)["sent_to"] != "z***@client.example.com" {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	if e.mail.count() != 1 {
		t.Fatalf("sent %d emails", e.mail.count())
	}
	msg := e.mail.sent[0]
	if msg.To != "zed@client.example.com" || !strings.Contains(msg.Text, "72.4 cm") || !copyToken.MatchString(msg.Text) {
		t.Fatalf("the email lacks its recipient, values or link: %+v", msg)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 429 {
		t.Fatalf("a second send in the gap: %d %s", r.Status, r.Raw)
	}
}

// A contact that is a phone number gets a text, and a client nobody measured has nothing to send.
func TestClientCopyIsTextedToAPhoneContact(t *testing.T) {
	e := srSetup(t)
	box := &textbox{}
	e.s.SMS = box
	_, _, r := e.sendCopy(t, "+234 800 000 0000")
	if r.Status != 200 || r.json(t)["channel"] != "sms" {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	if len(box.sent) != 1 || box.sent[0].to != "+2348000000000" || !copyToken.MatchString(box.sent[0].text) || !strings.Contains(box.sent[0].text, "Stop Receiving Copies") {
		t.Fatalf("text: %+v", box.sent)
	}

	bob := e.cbDesigner(t, "bob")
	id := e.newClient(t, bob, "Unmeasured")
	if r := e.call(t, bob, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 409 || r.errCode(t) != "nothing_to_send" {
		t.Fatalf("an unmeasured client: %d %s", r.Status, r.Raw)
	}
}

// The link shows the client's values with no session, only to a link this server signed, and not after it expires.
func TestClientCopyLinkOpensWithoutAnAccountUntilItExpires(t *testing.T) {
	e := srSetup(t)
	_, _, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	token := copyToken.FindStringSubmatch(e.mail.sent[0].Text)[1]

	open := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token})
	view := open.json(t)
	if open.Status != 200 || view["state"] != "open" || view["client_name"] != "Zed Client" || len(view["measurements"].([]any)) != 2 {
		t.Fatalf("open: %d %s", open.Status, open.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token[:len(token)-2] + "AA"}); r.Status != 404 {
		t.Fatalf("a forged link: %d %s", r.Status, r.Raw)
	}
	e.clock.advance(15 * 24 * time.Hour)
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}); r.json(t)["state"] != "expired" || len(r.json(t)["measurements"].([]any)) != 0 {
		t.Fatalf("an expired link still shows values: %s", r.Raw)
	}
}

// Opting out closes the link and stops every designer's copies to that address.
func TestClientCopyOptOutStopsFurtherCopies(t *testing.T) {
	e := srSetup(t)
	_, clientID, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	token := copyToken.FindStringSubmatch(e.mail.sent[0].Text)[1]

	if r := e.call(t, nil, "POST", "/api/v1/client-copy/opt-out", map[string]any{"token": token}); r.Status != 200 || r.json(t)["state"] != "stopped" {
		t.Fatalf("opt out: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}); r.json(t)["state"] != "stopped" {
		t.Fatalf("the link after opting out: %s", r.Raw)
	}
	e.clock.advance(time.Hour)
	ada := e.cbDesigner(t, "ada")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 409 || r.errCode(t) != "copy_opted_out" {
		t.Fatalf("a copy after opting out: %d %s", r.Status, r.Raw)
	}
}
