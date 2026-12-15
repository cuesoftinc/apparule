package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Round 3, the social domains.

// #18: a comment cannot be reported, and its text read back in the preview,
// when the list, like and reply routes hide it: a reply under a thread top by
// someone the viewer blocked, or by a suspended account.
func TestSecurity3ReportOfAHiddenReplyIsNotFound(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam, rita, viewer, other := g.person(t, "sam"), g.person(t, "rita"), g.person(t, "viewer"), g.person(t, "other")
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	reply := g.comment(t, rita, post, "same here", top)
	report := func(who *service.Principal) int {
		st, _ := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": "comment", "subject_id": reply, "reason": "spam"})
		return st
	}
	g.blockPair(t, viewer, sam)
	if st := report(viewer); st != 404 {
		t.Errorf("reporting a reply under a blocked thread top: %d, want 404", st)
	}
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, sam.AccountID)
	if st := report(other); st != 404 {
		t.Errorf("reporting a reply under a suspended thread top: %d, want 404", st)
	}
	g.exec(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, sam.AccountID)
	if st := report(other); st != 201 {
		t.Errorf("an unaffected viewer reports the reply: %d, want 201", st)
	}
}

// Same class as #7: the media consumers take a stored object only from this
// environment's tmp/ in its own bucket.
func TestSecurity3MediaUploadedTrustsOnlyTmpKeys(t *testing.T) {
	e := setup(t)
	ctx := t.Context()
	designer := e.signIn(t, "uid-ada", "ada@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Ada Designs", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	victim := "apparule/test/captures/someone/front.jpg"
	e.store.objects[victim] = []byte("private")
	forged := map[string]map[string]any{
		"a key outside tmp": image(victim),
		"another bucket":    {"object": map[string]any{"bucket": "other", "key": "apparule/test/tmp/post_media/x/0.jpg", "size": 600_000}, "width": 1536, "height": 2048},
	}
	for name, img := range forged {
		batch, err := e.s.StartPostMedia(ctx, designer, 1)
		if err != nil {
			t.Fatal(err)
		}
		e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, batch.Upload.Ticket).JTI, "account_id": designer.AccountID,
			"target": map[string]string{"kind": "post_media", "id": batch.ID}, "images": []any{img}}, e.s.OnMediaUploaded)
		got, err := e.s.MediaBatch(ctx, designer, batch.ID)
		if err != nil || got.Status == "ready" || len(got.Items) != 0 {
			t.Errorf("%s: the batch took a forged object: %v %+v", name, err, got)
		}
	}
	if _, ok := e.store.objects[victim]; !ok {
		t.Error("the private object was removed")
	}
}

func TestSecurity3CaptureUploadedTrustsOnlyTmpKeys(t *testing.T) {
	e := setup(t)
	ctx := t.Context()
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
	ready(e, t, kiki)
	victim := "apparule/test/captures/someone/front.jpg"
	e.store.objects[victim] = []byte("private")
	started, err := e.s.CreateCapture(ctx, kiki, 168, nil, "key-forged")
	if err != nil {
		t.Fatal(err)
	}
	front, side := "apparule/test/tmp/capture/s/1/front.jpg", "apparule/test/tmp/capture/s/1/side.jpg"
	e.store.objects[front], e.store.objects[side] = []byte("f"), []byte("s")
	e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI, "account_id": kiki.AccountID,
		"session_id": started.ID, "poses": map[string]any{"front": image(victim), "side": image(side)}}, e.s.OnCaptureUploaded)
	if n := len(e.outbox(t, kafka.EventCaptureReady)); n != 0 {
		t.Fatalf("a capture with a forged pose key was handed to measuring (%d messages)", n)
	}
	if s, err := e.s.Session(ctx, kiki, started.ID); err != nil || s.Status != "awaiting_upload" {
		t.Fatalf("the session after a forged upload: %v %+v", err, s)
	}
}

func srAdults(t *testing.T, e *srEnv, designers bool, names ...string) []*service.Principal {
	t.Helper()
	out := make([]*service.Principal, len(names))
	for i, n := range names {
		if designers {
			out[i] = e.designer(t, n)
		} else {
			out[i] = e.user(t, n)
		}
		e.adult(t, out[i])
	}
	return out
}

func srStrangerGroup(t *testing.T, e *srEnv, owner *service.Principal, title string, members ...*service.Principal) srReply {
	t.Helper()
	ids := make([]string, len(members))
	for i, m := range members {
		ids[i] = m.AccountID
	}
	return e.call(t, owner, "POST", "/api/v1/conversations", map[string]any{"members": ids, "title": title})
}

// #13, the story-reply path to a new conversation: someone already in the
// sender's group request gets no second Requests row from a story reply.
func TestSecurity3StoryReplyHonoursAnOpenRequest(t *testing.T) {
	e := srSetup(t)
	u := srAdults(t, e, true, "sender", "ada")
	sender, ada := u[0], u[1]
	friend := srAdults(t, e, false, "friend")[0]
	e.follow(t, friend, sender)
	story := e.story(t, ada, "everyone", 0)
	if r := srStrangerGroup(t, e, sender, "G", ada, friend); r.Status != 201 {
		t.Fatalf("group: %d %s", r.Status, r.Raw)
	}
	got := e.call(t, sender, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "love it"})
	if got.Status != 409 || got.errCode(t) != "request_pending" {
		t.Fatalf("a story reply to someone already in a request of the sender's: %d %s, want 409 request_pending", got.Status, got.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM conversation_member WHERE account_id = $1 AND state = 'requested'`, ada.AccountID); n != 1 {
		t.Fatalf("the recipient holds %d requests from one sender, want 1", n)
	}
}

// #13: story replies to strangers share the one cap of 10 an hour with groups and direct messages.
func TestSecurity3StoryRepliesShareTheStrangerCap(t *testing.T) {
	e := srSetup(t)
	sender := srAdults(t, e, true, "sender")[0]
	crowd := srAdults(t, e, false, "c0", "c1", "c2", "c3", "c4", "c5")
	if r := srStrangerGroup(t, e, sender, "Six", crowd...); r.Status != 201 {
		t.Fatalf("group: %d %s", r.Status, r.Raw)
	}
	opened := 0
	for _, a := range srAdults(t, e, true, "d0", "d1", "d2", "d3", "d4") {
		story := e.story(t, a, "everyone", 0)
		got := e.call(t, sender, "POST", "/api/v1/stories/"+story+"/reply", map[string]any{"body": "hi"})
		switch got.Status {
		case 201:
			opened++
		case 429:
		default:
			t.Fatalf("story reply: %d %s", got.Status, got.Raw)
		}
	}
	if opened != 4 {
		t.Fatalf("%d story replies opened after 6 group strangers, want 4 (one cap of 10 an hour)", opened)
	}
}
