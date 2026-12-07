package service_test

import "testing"

func reactionsOn(t *testing.T, c *chat, u *chatUser, conv, id string) (map[string]any, bool) {
	t.Helper()
	_, out := c.do(t, u, "GET", "/conversations/"+conv+"/messages", nil)
	for _, m := range items(t, out) {
		if str(m, "id") == id {
			return m, true
		}
	}
	return nil, false
}

func TestAMessageTakesOneReactionPerMember(t *testing.T) {
	c := newChat(t)
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "ivory works")
	_, list := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	id := str(items(t, list)[0], "id")
	path := "/conversations/" + conv + "/messages/" + id + "/reaction"

	if status, out := c.do(t, kiki, "PUT", path, map[string]any{"emoji": "🔥"}); status != 204 {
		t.Fatalf("react: %d %v", status, out)
	}
	if status, _ := c.do(t, kiki, "PUT", path, map[string]any{"emoji": "❤️"}); status != 204 {
		t.Fatalf("change reaction: %d", status)
	}
	if status, _ := c.do(t, amara, "PUT", path, map[string]any{"emoji": "❤️"}); status != 204 {
		t.Fatalf("second member reacts: %d", status)
	}
	m, ok := reactionsOn(t, c, kiki, conv, id)
	if !ok || str(m, "my_reaction") != "❤️" {
		t.Fatalf("kiki reads her own reaction: %v", m)
	}
	rs, _ := m["reactions"].([]any)
	if len(rs) != 1 || rs[0].(map[string]any)["count"] != float64(2) {
		t.Fatalf("two members left the same emoji: %v", m["reactions"])
	}

	if status, _ := c.do(t, kiki, "DELETE", path, nil); status != 204 {
		t.Fatalf("take it back: %d", status)
	}
	m, _ = reactionsOn(t, c, kiki, conv, id)
	if m["my_reaction"] != nil {
		t.Fatalf("a taken back reaction stays: %v", m)
	}
	if rs, _ := m["reactions"].([]any); len(rs) != 1 {
		t.Fatalf("amara's reaction remains: %v", m["reactions"])
	}
	if got := c.pings.take(); len(got) == 0 {
		t.Fatal("a reaction pings the other members")
	}
}

func TestReactionRulesHoldBehindTheRoute(t *testing.T) {
	c := newChat(t)
	kiki, amara, mallory := c.user(t, "kiki"), c.designer(t, "amara"), c.user(t, "mallory")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "ivory works")
	_, list := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages", nil)
	id := str(items(t, list)[0], "id")
	path := "/conversations/" + conv + "/messages/" + id + "/reaction"

	if status, out := c.do(t, kiki, "PUT", path, map[string]any{"emoji": "🤖"}); status != 422 {
		t.Fatalf("an emoji outside the eight: %d %v", status, out)
	}
	if status, _ := c.do(t, mallory, "PUT", path, map[string]any{"emoji": "🔥"}); status != 404 {
		t.Fatalf("a stranger reacts: %d", status)
	}
	if status, _ := c.do(t, kiki, "PUT", "/conversations/"+conv+"/messages/00000000-0000-4000-8000-000000000000/reaction", map[string]any{"emoji": "🔥"}); status != 404 {
		t.Fatalf("an unknown message: %d", status)
	}
	c.do(t, amara, "DELETE", "/conversations/"+conv+"/messages/"+id, nil)
	if status, _ := c.do(t, kiki, "PUT", path, map[string]any{"emoji": "🔥"}); status != 404 {
		t.Fatalf("a deleted message takes no reaction: %d", status)
	}
}
