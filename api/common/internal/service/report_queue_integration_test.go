package service_test

import (
	"context"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"testing"
)

// flows/trust-safety.md §6: every report subject reaches the staff queue with
// what staff need to decide it, the subject's text or its held evidence.
func TestEveryReportedSubjectAppearsInTheQueueWithItsEvidence(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	sam := g.person(t, "sam")
	g.follow(t, sam, ada)
	staff := g.staff(t)

	post := g.post(t, ada, "ankara dress", 2)
	reelID := g.post(t, ada, "ada reel", 1)
	g.reel(t, reelID, "ready")
	cm, err := g.s.AddComment(context.Background(), sam, post, "love this", nil)
	if err != nil {
		t.Fatal(err)
	}
	story, _ := g.story(t, ada, "everyone", 20)
	bob := g.person(t, "bob")
	_, msgs := g.conversation(t, "direct", []*service.Principal{bob, rita}, 30)

	stream := g.liveStream(t, ada, "live")
	chat := g.liveComment(t, stream, sam, "buy from my page")
	event := g.event(t, ada, "published")
	campaign, creative := g.campaign(t, ada, post, "active")
	conv, _ := g.conversation(t, "group", []*service.Principal{bob, rita, sam}, 25)

	cases := []struct {
		kind, subject, id string
		held              bool // the evidence is the 30-day hold, not the live subject
	}{
		{"post", post, post, false},
		{"reel", reelID, reelID, false},
		{"comment", cm.ID, cm.ID, false},
		{"account", ada.Username, ada.AccountID, false},
		{"story", story, story, true},
		{"message", msgs[10], msgs[10], true},
		{"conversation", conv, conv, true},
		{"live", stream, stream, false},
		{"live", "live_comment:" + chat, "live_comment:" + chat, false},
		{"event", event, event, false},
		{"ad", creative, campaign, false},
	}
	for _, c := range cases {
		reason := "harassment"
		if c.kind == "ad" {
			reason = "misleading_ad"
		}
		if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": c.kind, "subject_id": c.subject, "reason": reason}); st != 201 {
			t.Fatalf("%s: report %d %v", c.kind, st, b)
		}
	}
	for _, c := range cases {
		_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind="+c.kind+"&limit=50", nil)
		var row map[string]any
		for _, r := range glueItems(t, q) {
			if r["subject_id"] == c.id {
				row = r
			}
		}
		if row == nil {
			t.Fatalf("%s: the report is not in the queue: %v", c.kind, q)
		}
		preview, _ := row["preview"].(map[string]any)
		if c.held {
			if row["evidence_hold_until"] == nil {
				t.Errorf("%s: the report carries no evidence hold: %v", c.kind, row)
			}
			continue
		}
		if text, _ := preview["text"].(string); text == "" {
			t.Errorf("%s: staff are shown nothing of the subject: %v", c.kind, row)
		}
	}
}
