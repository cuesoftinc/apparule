package service_test

import "testing"

// TestAnAdultNeverReachesAnUnknownAgeAccountWithARequest: flows/trust-safety.md
// §3 and §8. An account that has not answered the age question is held to the
// 13 to 17 rule: a first message or a group add from an adult it does not
// follow is refused, and nothing lands in its Requests.
func TestAnAdultNeverReachesAnUnknownAgeAccountWithARequest(t *testing.T) {
	c := newChat(t)
	adult, adult2, unknown := c.user(t, "adult"), c.user(t, "adult2"), c.user(t, "unknown")
	c.adult(t, adult, adult2)
	if status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{unknown.AccountID},
		"message": map[string]any{"kind": "text", "body": "hello"}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("adult to an unknown-age account: %d %v", status, out)
	}
	if status, out := c.do(t, adult, "POST", "/conversations", map[string]any{"members": []string{unknown.AccountID, adult2.AccountID}}); status != 409 || errCode(out) != "messaging_unavailable" {
		t.Fatalf("a group add of an unknown-age account: %d %v", status, out)
	}
	if _, out := c.do(t, unknown, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 0 {
		t.Fatalf("the refused message still reached Requests: %v", out)
	}
	// The account may write to the adult first: that is a request, as for a 13 to 17 account.
	c.open(t, unknown, adult, "hi")
	if _, out := c.do(t, adult, "GET", "/inbox?folder=requests", nil); len(items(t, out)) != 1 {
		t.Fatalf("an unknown-age account's first message is a request: %v", out)
	}
}
