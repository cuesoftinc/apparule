package service_test

import "testing"

func TestDismissingANotificationIsOwnOnlyAndIdempotent(t *testing.T) {
	e := srSetup(t)
	amara := e.designer(t, "amara")
	kiki, bob := e.user(t, "kiki"), e.user(t, "bob")
	e.follow(t, kiki, amara)
	e.follow(t, bob, amara)

	ids := func() []string {
		var out []string
		for _, n := range e.call(t, amara, "GET", "/api/v1/notifications", nil).items(t) {
			out = append(out, n["id"].(string))
		}
		return out
	}
	rows := ids()
	if len(rows) != 2 {
		t.Fatalf("two followers leave two notifications: %v", rows)
	}

	if r := e.call(t, amara, "DELETE", "/api/v1/notifications/"+rows[0], nil); r.Status != 204 {
		t.Fatalf("dismiss: %d %s", r.Status, r.Raw)
	}
	if left := ids(); len(left) != 1 || left[0] != rows[1] {
		t.Fatalf("the dismissed row is gone and the other stays: %v", left)
	}
	if r := e.call(t, amara, "DELETE", "/api/v1/notifications/"+rows[0], nil); r.Status != 204 {
		t.Fatalf("a repeat dismiss is idempotent: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, amara, "DELETE", "/api/v1/notifications/not-an-id", nil); r.Status != 204 {
		t.Fatalf("an id that is not a row is idempotent too: %d %s", r.Status, r.Raw)
	}

	// Someone else's row answers 204 and is never touched.
	if r := e.call(t, kiki, "DELETE", "/api/v1/notifications/"+rows[1], nil); r.Status != 204 {
		t.Fatalf("another account's dismiss: %d %s", r.Status, r.Raw)
	}
	if left := ids(); len(left) != 1 || left[0] != rows[1] {
		t.Fatalf("a stranger deleted a row that is not theirs: %v", left)
	}

	if r := e.call(t, nil, "DELETE", "/api/v1/notifications/"+rows[1], nil); r.Status != 401 {
		t.Fatalf("signed out: %d %s", r.Status, r.Raw)
	}
}
