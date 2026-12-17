package service_test

import (
	"context"
	"reflect"
	"testing"
)

// refusal is the whole answer a messaging call gives: its status and error body.
type refusal struct {
	status  int
	code    string
	message string
}

func refusalOf(status int, out map[string]any) refusal {
	r := refusal{status: status, code: errCode(out)}
	if e, ok := out["error"].(map[string]any); ok {
		r.message, _ = e["message"].(string)
	}
	return r
}

// TestABlockAnswersEveryMessagingEndpointLikeARestriction: flows/trust-safety.md
// §8. Every call of the messaging group that can reach another account (start a
// chat, start a group with them, send, ask for an attachment ticket, add them to
// a group) answers a blocked account with the exact answer a restricted account
// gets, on either side of the block, so a block is never revealed.
func TestABlockAnswersEveryMessagingEndpointLikeARestriction(t *testing.T) {
	c := newChat(t)

	// The restricted side: amara may not reach people who do not follow her.
	amara, tolu, fan, fan2, other := c.designer(t, "amara"), c.user(t, "tolu"), c.user(t, "fan"), c.user(t, "fan2"), c.user(t, "other")
	c.follow(t, fan, amara)
	c.follow(t, fan2, amara)
	talk := c.open(t, amara, tolu, "hello")
	c.do(t, tolu, "POST", "/conversations/"+talk+"/accept", nil)
	_, g := c.do(t, amara, "POST", "/conversations", map[string]any{"members": []string{fan.AccountID, fan2.AccountID}, "title": "crew"})
	if str(g, "kind") != "group" {
		t.Fatalf("restricted side's group: %v", g)
	}
	restrictedGroup := str(g, "id")
	c.sql(t, `UPDATE account SET messaging_restricted_until = now() + interval '7 days' WHERE id = $1`, amara.AccountID)
	restricted := map[string]refusal{}
	probe := func(into map[string]refusal, name string, u *chatUser, method, path string, body any) {
		t.Helper()
		status, out := c.do(t, u, method, path, body)
		into[name] = refusalOf(status, out)
	}
	probe(restricted, "start a chat", amara, "POST", "/conversations", map[string]any{"members": []string{other.AccountID}})
	probe(restricted, "start a group", amara, "POST", "/conversations", map[string]any{"members": []string{other.AccountID, tolu.AccountID}, "title": "x"})
	probe(restricted, "send", amara, "POST", "/conversations/"+talk+"/messages", map[string]any{"kind": "text", "body": "x"})
	probe(restricted, "add to a group", amara, "POST", "/conversations/"+restrictedGroup+"/members", map[string]any{"members": []string{other.AccountID}})

	// The blocked side: nneka blocks kiki after they talked.
	kiki, nneka, mia, zoe := c.designer(t, "kiki"), c.designer(t, "nneka"), c.user(t, "mia"), c.user(t, "zoe")
	for _, f := range []*chatUser{mia, zoe} {
		c.follow(t, f, kiki)
		c.follow(t, f, nneka)
	}
	conv := c.open(t, kiki, nneka, "hi")
	c.do(t, nneka, "POST", "/conversations/"+conv+"/accept", nil)
	_, kg := c.do(t, kiki, "POST", "/conversations", map[string]any{"members": []string{mia.AccountID, zoe.AccountID}, "title": "kiki's"})
	_, ng := c.do(t, nneka, "POST", "/conversations", map[string]any{"members": []string{mia.AccountID, zoe.AccountID}, "title": "nneka's"})
	if str(kg, "kind") != "group" || str(ng, "kind") != "group" {
		t.Fatalf("groups: %v %v", kg, ng)
	}
	kikiGroup, nnekaGroup := str(kg, "id"), str(ng, "id")
	if err := c.s.SetBlock(context.Background(), nneka.Principal, kiki.Username, true); err != nil {
		t.Fatal(err)
	}
	blocked := map[string]refusal{}
	for side, calls := range map[string]struct {
		from, to *chatUser
		group    string
	}{
		"blocked": {kiki, nneka, kikiGroup},
		"blocker": {nneka, kiki, nnekaGroup},
	} {
		got := map[string]refusal{}
		probe(got, "start a chat", calls.from, "POST", "/conversations", map[string]any{"members": []string{calls.to.AccountID}})
		probe(got, "start a group", calls.from, "POST", "/conversations", map[string]any{"members": []string{calls.to.AccountID, mia.AccountID}, "title": "x"})
		if side == "blocked" {
			// The blocker no longer has the direct chat, so only the blocked side can still try it.
			probe(got, "send", calls.from, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "x"})
			probe(got, "attachment ticket", calls.from, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": 1})
		}
		probe(got, "add to a group", calls.from, "POST", "/conversations/"+calls.group+"/members", map[string]any{"members": []string{calls.to.AccountID}})
		for name, r := range got {
			want, ok := restricted[name]
			if !ok { // a restriction does not touch attachment tickets; a block still refuses them
				want = restricted["send"]
			}
			if r.status != 409 || r.code != "messaging_unavailable" || !reflect.DeepEqual(r, want) {
				t.Errorf("%s side, %s: %+v, want the restricted answer %+v", side, name, r, want)
			}
			blocked[side+" "+name] = r
		}
	}
	for _, name := range []string{"start a chat", "start a group", "send", "attachment ticket", "add to a group"} {
		if _, ok := blocked["blocked "+name]; !ok {
			t.Errorf("the blocked side never tried %q", name)
		}
	}
	for _, name := range []string{"start a chat", "start a group", "send", "add to a group"} {
		if restricted[name].code != "messaging_unavailable" {
			t.Errorf("restricted %q: %+v", name, restricted[name])
		}
	}
}
