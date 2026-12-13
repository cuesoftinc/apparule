package service_test

import (
	"context"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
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
	if !strings.Contains(msg.Subject, "ada Atelier") {
		t.Fatalf("the subject names the designer's brand, not their sign-in name: %q", msg.Subject)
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
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 409 || r.errCode(t) != "copy_unavailable" {
		t.Fatalf("a copy after opting out: %d %s", r.Status, r.Raw)
	}
}

// The link serves what the copy was sent with: values taken afterwards stay out, a changed contact or a revoke closes
// it, and the designer can still send a new copy.
func TestClientCopyLinkShowsOnlyWhatWasSentAndCanBeRevoked(t *testing.T) {
	e := srSetup(t)
	_, clientID, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	token := copyToken.FindStringSubmatch(e.mail.sent[0].Text)[1]
	ada := e.cbDesigner(t, "ada")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 99}, map[string]any{"name": "hip", "value_cm": 101}}}); r.Status != 201 {
		t.Fatalf("measure again: %d %s", r.Status, r.Raw)
	}
	view := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}).json(t)
	if got := view["measurements"].([]any); len(got) != 2 || got[0].(map[string]any)["value_cm"] == 99.0 {
		t.Fatalf("the link shows values taken after it was sent: %v", got)
	}
	if r := e.call(t, ada, "PATCH", "/api/v1/designer/clients/"+clientID, map[string]any{"contact": "other@client.example.com"}); r.Status != 200 {
		t.Fatalf("change contact: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}); r.json(t)["state"] != "expired" || len(r.json(t)["measurements"].([]any)) != 0 {
		t.Fatalf("a link to the old contact still shows values: %s", r.Raw)
	}
	e.clock.advance(time.Hour)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 200 {
		t.Fatalf("a new copy: %d %s", r.Status, r.Raw)
	}
	fresh := copyToken.FindStringSubmatch(e.mail.sent[1].Text)[1]
	if r := e.call(t, ada, "DELETE", "/api/v1/designer/clients/"+clientID+"/copy", nil); r.Status != 204 {
		t.Fatalf("revoke: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": fresh}); r.json(t)["state"] != "expired" {
		t.Fatalf("a revoked link still shows values: %s", r.Raw)
	}
}

// The checks and the insert of a copy run under advisory locks on the client entry and the recipient, so two sends to
// one address cannot both pass the per-address limit or the opt-out check. (The test pool holds one connection, so a
// race itself cannot be staged; this proves the locks are taken, held to the end of the transaction.)
func TestClientCopyTakesItsLocksBeforeTheChecks(t *testing.T) {
	e := srSetup(t)
	var held int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := repository.LockClientCopyActors(ctx, tx, "client-1", "recipient-1"); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid() AND granted`).Scan(&held)
	})
	if held != 2 {
		t.Fatalf("holds %d advisory locks, want the client's and the recipient's", held)
	}
}

// A designer cannot tell an address that opted out from one that already got its day's copies: the answers are the same.
func TestClientCopyRefusalsDoNotSayWhy(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	newClient := func(contact string) string {
		r := e.call(t, ada, "POST", "/api/v1/designer/clients", map[string]any{"name": "C", "contact": contact})
		id := r.json(t)["id"].(string)
		e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", map[string]any{"method": "manual",
			"measurements": []any{map[string]any{"name": "waist", "value_cm": 70}}})
		return id
	}
	send := func(id string) srReply {
		e.clock.advance(3 * time.Minute)
		return e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/copy", map[string]any{"consent_confirmed": true})
	}
	for i := 0; i < 3; i++ {
		if r := send(newClient("busy@client.example.com")); r.Status != 200 {
			t.Fatalf("send %d: %d %s", i, r.Status, r.Raw)
		}
	}
	limited := send(newClient("busy@client.example.com"))

	send(newClient("quiet@client.example.com"))
	e.call(t, nil, "POST", "/api/v1/client-copy/opt-out", map[string]any{"token": copyToken.FindStringSubmatch(e.mail.sent[len(e.mail.sent)-1].Text)[1]})
	optedOut := send(newClient("quiet@client.example.com"))

	if limited.Status != optedOut.Status || limited.errCode(t) != optedOut.errCode(t) || string(limited.Raw) != string(optedOut.Raw) {
		t.Fatalf("the refusals differ:\n limit    %d %s\n opted out %d %s", limited.Status, limited.Raw, optedOut.Status, optedOut.Raw)
	}
}

// A member of the workspace stops a copy another member sent: the check is on the client entry the caller can read,
// the revoke reaches every member's copies.
func TestClientCopyRevokeReachesAnotherMembersCopies(t *testing.T) {
	e := srSetup(t)
	_, clientID, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	token := copyToken.FindStringSubmatch(e.mail.sent[0].Text)[1]

	ada := e.cbDesigner(t, "ada")
	bob := e.cbDesigner(t, "bob")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO workspace_member (workspace_id, account_id, role) VALUES ($1, $2, 'member')`, ada.WorkspaceID, bob.AccountID)
		return err
	})
	member := *bob
	member.WorkspaceID = ada.WorkspaceID
	if err := e.s.RevokeClientCopies(context.Background(), &member, clientID); err != nil {
		t.Fatalf("member revoke: %v", err)
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/open", map[string]any{"token": token}); r.json(t)["state"] != "expired" {
		t.Fatalf("the sender's link still opens after a member revoked it: %s", r.Raw)
	}
}

// Deleting or editing a client's measurements ends the copies sent before and empties what they held.
func TestClientCopyEndsWhenTheMeasurementsAreDeletedOrEdited(t *testing.T) {
	e := srSetup(t)
	_, clientID, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	ada := e.cbDesigner(t, "ada")
	session := func() string {
		d := e.call(t, ada, "GET", "/api/v1/designer/clients/"+clientID, nil).json(t)
		return d["sessions"].([]any)[0].(map[string]any)["id"].(string)
	}
	held := func() (n int) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*) FROM client_copy WHERE customer_id = $1 AND (measurements <> '[]'::jsonb OR measured_at IS NOT NULL OR revoked_at IS NULL)`, clientID).Scan(&n)
		})
		return n
	}
	if held() != 1 {
		t.Fatal("the sent copy does not hold its values")
	}
	if r := e.call(t, ada, "PATCH", "/api/v1/sessions/"+session()+"/measurements", map[string]any{"measurements": []any{map[string]any{"name": "waist", "value_cm": 75}}}); r.Status != 200 {
		t.Fatalf("edit: %d %s", r.Status, r.Raw)
	}
	if held() != 0 {
		t.Fatal("an edit left the copy open or holding its values")
	}

	e.clock.advance(time.Hour)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+clientID+"/copy", map[string]any{"consent_confirmed": true}); r.Status != 200 {
		t.Fatalf("send again: %d %s", r.Status, r.Raw)
	}
	if held() != 1 {
		t.Fatal("the new copy does not hold its values")
	}
	if r := e.call(t, ada, "DELETE", "/api/v1/sessions/"+session(), nil); r.Status != 204 {
		t.Fatalf("delete: %d %s", r.Status, r.Raw)
	}
	if held() != 0 {
		t.Fatal("deleting the session left the copy open or holding its values")
	}
}

// The delivery's last check reads a copy as closed once it is revoked or its recipient opted out, and a copy that
// was never closed as open. (The test pool holds one connection, so the race itself cannot be staged.)
func TestClientCopyDeliveryCheckReadsRevokeAndOptOut(t *testing.T) {
	e := srSetup(t)
	_, clientID, r := e.sendCopy(t, "zed@client.example.com")
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Raw)
	}
	token := copyToken.FindStringSubmatch(e.mail.sent[0].Text)[1]
	closed := func() (c bool) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			var id string
			if err := tx.QueryRow(ctx, `SELECT id FROM client_copy WHERE customer_id = $1`, clientID).Scan(&id); err != nil {
				return err
			}
			var err error
			c, err = repository.ClientCopyClosed(ctx, tx, id)
			return err
		})
		return c
	}
	if closed() {
		t.Fatal("an open copy reads closed")
	}
	if r := e.call(t, nil, "POST", "/api/v1/client-copy/opt-out", map[string]any{"token": token}); r.Status != 200 {
		t.Fatalf("opt out: %d %s", r.Status, r.Raw)
	}
	if !closed() {
		t.Fatal("a copy whose recipient opted out reads open")
	}
}
