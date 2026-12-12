package service_test

import (
	"context"
	"testing"
)

// Delete Account promises "You will be signed out everywhere": the request ends
// every session issued before it and drops the account's push tokens, and
// signing in again inside the grace is a fresh session that cancels it.
func TestDeletingAnAccountEndsEverySessionAndPushToken(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	ada := g.person(t, "ada")
	if err := g.s.SetDevice(ctx, ada, "push-token-ada-1", "ios"); err != nil {
		t.Fatal(err)
	}
	if st, body := g.call(t, ada, "GET", "/me", nil); st != 200 {
		t.Fatalf("before the request the session works: %d %v", st, body)
	}
	other := g.tokens[ada.AccountID]
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE account_id = $1`, ada.AccountID); n != 1 {
		t.Fatalf("a push token is held before the request, got %d", n)
	}

	if st, body := g.call(t, ada, "POST", "/me/deletion", nil); st != 200 {
		t.Fatalf("deletion request: %d %v", st, body)
	}
	if st, body := g.call(t, ada, "GET", "/me", nil); st != 401 {
		t.Fatalf("the session that asked is ended: %d %v", st, body)
	}
	if other == "" || g.tokens[ada.AccountID] != other {
		t.Fatalf("the test reuses the session that asked")
	}
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE account_id = $1`, ada.AccountID); n != 0 {
		t.Fatalf("the account's push tokens are dropped, got %d", n)
	}

	// A new sign-in inside the grace is a new session and cancels the deletion.
	delete(g.tokens, ada.AccountID)
	st, me := g.call(t, ada, "GET", "/me", nil)
	if st != 200 || me["deletion_state"] != "active" {
		t.Fatalf("a fresh sign-in works and cancels the deletion: %d %v", st, me)
	}
}
