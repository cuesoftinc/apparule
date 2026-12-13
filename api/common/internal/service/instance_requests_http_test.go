package service_test

import (
	"context"
	"slices"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// instanceRequester signs in, records both consents and files one instance request.
func (s *socialEnv) instanceRequester(t *testing.T, name string) (*service.Principal, string) {
	t.Helper()
	p := s.shopper(t, name)
	for _, document := range []string{"tos", "privacy"} {
		if _, err := s.s.RecordConsent(context.Background(), p, document, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	r := s.call(t, p, "POST", "/instance-requests", map[string]any{"notes": "a dedicated instance for our studio"})
	if r.Status != 201 {
		t.Fatalf("request: %d %s", r.Status, r.Body)
	}
	return p, r.json(t)["id"].(string)
}

func queueIDs(t *testing.T, r reply) []string {
	t.Helper()
	var ids []string
	for _, v := range r.json(t)["items"].([]any) {
		ids = append(ids, v.(map[string]any)["id"].(string))
	}
	return ids
}

// Only staff list the queue and move a request; every change tells the
// requester once, and the status enum's moves are the only ones allowed.
func TestStaffInstanceRequestQueueAndStatus(t *testing.T) {
	e := socialSetup(t)
	ada, adaReq := e.instanceRequester(t, "ada")
	_, bolaReq := e.instanceRequester(t, "bola")
	staff := e.staffUser(t, "staff")
	stranger := e.shopper(t, "stranger")

	// Everyone but staff is refused; a signed-out call has no account.
	for _, who := range []*service.Principal{ada, stranger} {
		if r := e.call(t, who, "GET", "/moderation/instance-requests", nil); r.Status != 403 {
			t.Fatalf("a non-staff list: %d %s", r.Status, r.Body)
		}
		if r := e.call(t, who, "POST", "/moderation/instance-requests/"+adaReq+"/status", map[string]any{"status": "provisioning"}); r.Status != 403 {
			t.Fatalf("a non-staff status change: %d %s", r.Status, r.Body)
		}
	}
	if r := e.call(t, nil, "GET", "/moderation/instance-requests", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := e.call(t, ada, "GET", "/instance-requests", nil); r.Status != 200 || len(queueIDs(t, r)) != 1 {
		t.Fatalf("the requester's own list holds only their request: %d %s", r.Status, r.Body)
	}

	// The queue spans workspaces and names who asked.
	list := e.call(t, staff, "GET", "/moderation/instance-requests", nil)
	if list.Status != 200 || !slices.Contains(queueIDs(t, list), adaReq) || !slices.Contains(queueIDs(t, list), bolaReq) {
		t.Fatalf("staff queue: %d %s", list.Status, list.Body)
	}
	for _, v := range list.json(t)["items"].([]any) {
		item := v.(map[string]any)
		if item["id"] == adaReq {
			who := item["requester"].(map[string]any)
			if who["email"] != "ada@example.com" || who["account_id"] != ada.AccountID || item["status"] != "queued" {
				t.Fatalf("queue row: %v", item)
			}
		}
	}
	if r := e.call(t, staff, "GET", "/moderation/instance-requests?status=active", nil); r.Status != 200 || len(queueIDs(t, r)) != 0 {
		t.Fatalf("an empty status filter: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, staff, "GET", "/moderation/instance-requests?status=bogus", nil); r.Status != 422 {
		t.Fatalf("an unknown status filter: %d", r.Status)
	}

	status := func(id string, body map[string]any) reply {
		return e.call(t, staff, "POST", "/moderation/instance-requests/"+id+"/status", body)
	}

	// Bad input and a missing request.
	for name, c := range map[string]struct {
		id   string
		body map[string]any
		want int
	}{
		"queued is not a move":  {adaReq, map[string]any{"status": "queued"}, 422},
		"unknown status":        {adaReq, map[string]any{"status": "done"}, 422},
		"queued to active":      {adaReq, map[string]any{"status": "active", "instance_url": "https://ada.example.com"}, 409},
		"reject without reason": {adaReq, map[string]any{"status": "rejected"}, 422},
		"not a request":         {"00000000-0000-0000-0000-000000000000", map[string]any{"status": "provisioning"}, 404},
		"not an id":             {"nope", map[string]any{"status": "provisioning"}, 404},
	} {
		if r := status(c.id, c.body); r.Status != c.want {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}

	// queued -> provisioning tells the requester.
	if r := status(adaReq, map[string]any{"status": "provisioning"}); r.Status != 200 || r.json(t)["status"] != "provisioning" {
		t.Fatalf("provisioning: %d %s", r.Status, r.Body)
	}
	if r := status(adaReq, map[string]any{"status": "provisioning"}); r.Status != 409 {
		t.Fatalf("the same status twice: %d", r.Status)
	}
	// Active needs the address.
	if r := status(adaReq, map[string]any{"status": "active"}); r.Status != 422 {
		t.Fatalf("active without an address: %d", r.Status)
	}
	if r := status(adaReq, map[string]any{"status": "active", "instance_url": "ftp://ada.example.com"}); r.Status != 422 {
		t.Fatalf("active with a bad address: %d", r.Status)
	}
	r := status(adaReq, map[string]any{"status": "active", "instance_url": "https://ada.example.com", "note": "Ask us for the admin login"})
	if r.Status != 200 || r.json(t)["instance_url"] != "https://ada.example.com" || r.json(t)["staff_note"] != "Ask us for the admin login" {
		t.Fatalf("active: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, ada, "GET", "/instance-requests", nil); r.Status != 200 {
		t.Fatalf("own list: %d", r.Status)
	} else if item := r.json(t)["items"].([]any)[0].(map[string]any); item["status"] != "active" || item["instance_url"] != "https://ada.example.com" {
		t.Fatalf("the requester reads the status and the address: %v", item)
	}

	// Active can only be deprovisioned, and a final status stays final; the address stays.
	if r := status(adaReq, map[string]any{"status": "rejected", "note": "no"}); r.Status != 409 {
		t.Fatalf("active to rejected: %d", r.Status)
	}
	if r := status(adaReq, map[string]any{"status": "deprovisioned"}); r.Status != 200 || r.json(t)["instance_url"] != "https://ada.example.com" {
		t.Fatalf("deprovisioned: %d %s", r.Status, r.Body)
	}
	if r := status(adaReq, map[string]any{"status": "provisioning"}); r.Status != 409 {
		t.Fatalf("a deprovisioned request moves again: %d", r.Status)
	}

	// A rejection says why; a cancelled request is final.
	if r := status(bolaReq, map[string]any{"status": "rejected", "note": "Not available for this plan"}); r.Status != 200 || r.json(t)["status"] != "rejected" {
		t.Fatalf("rejected: %d %s", r.Status, r.Body)
	}
	if r := status(bolaReq, map[string]any{"status": "cancelled"}); r.Status != 409 {
		t.Fatalf("rejected to cancelled: %d", r.Status)
	}

	// Each change wrote one notification for its requester, and none for anyone else.
	notes := string(e.call(t, ada, "GET", "/notifications", nil).Body)
	for _, line := range []string{"Your cloud instance is being set up", "Your cloud instance is ready at https://ada.example.com", "Your cloud instance was shut down"} {
		if strings.Count(notes, line) != 1 {
			t.Fatalf("ada's notifications lack %q once: %s", line, notes)
		}
	}
	if strings.Count(notes, `"kind":"instance_request"`) != 3 || strings.Contains(notes, "not approved") {
		t.Fatalf("ada's notifications: %s", notes)
	}
	if strangerNotes := string(e.call(t, stranger, "GET", "/notifications", nil).Body); strings.Contains(strangerNotes, "cloud instance") {
		t.Fatalf("a stranger was told: %s", strangerNotes)
	}
	if r := e.call(t, staff, "GET", "/moderation/instance-requests?status=rejected", nil); !slices.Contains(queueIDs(t, r), bolaReq) || slices.Contains(queueIDs(t, r), adaReq) {
		t.Fatalf("the rejected filter: %s", r.Body)
	}
	if first := queueIDs(t, e.call(t, staff, "GET", "/moderation/instance-requests", nil)); len(first) != 2 {
		t.Fatalf("queue after changes: %v", first)
	}
}
