package service_test

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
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

// putFrames stores n scored live frames the way api/media does: one object per
// frame under live/<stream>/frames/, numbered in the order they were scored.
func (g *glue) putFrames(stream string, n int) {
	for i := 1; i <= n; i++ {
		g.store.objects[fmt.Sprintf("apparule/test/live/%s/frames/%06d.jpg", stream, i)] = []byte(fmt.Sprintf("frame-%d", i))
	}
}

// queueRow reads the staff queue for the subject kind and returns the row of the subject.
func (g *glue) queueRow(t *testing.T, staff *service.Principal, kind, id string) map[string]any {
	t.Helper()
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind="+kind+"&limit=50", nil)
	for _, r := range glueItems(t, q) {
		if r["subject_id"] == id {
			return r
		}
	}
	return nil
}

func frameURLs(t *testing.T, row map[string]any) []string {
	t.Helper()
	preview, _ := row["preview"].(map[string]any)
	var out []string
	frames, _ := preview["frames"].([]any)
	for _, f := range frames {
		out = append(out, f.(string))
	}
	return out
}

// flows/trust-safety.md §1, §5: a live report's evidence is the last three
// frames the gate scored, held for 30 days beside the recording.
func TestALiveReportCarriesTheLastThreeScoredFramesToTheQueue(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	staff := g.staff(t)
	stream := g.liveStream(t, ada, "live")
	g.putFrames(stream, 5)

	if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "live", "subject_id": stream, "reason": "harassment"}); st != 201 {
		t.Fatalf("report: %d %v", st, b)
	}
	row := g.queueRow(t, staff, "live", stream)
	if row == nil {
		t.Fatal("the live report is not in the queue")
	}
	if row["evidence_hold_until"] == nil {
		t.Errorf("the live report holds no evidence: %v", row)
	}
	urls := frameURLs(t, row)
	if len(urls) != 3 {
		t.Fatalf("staff see %d frames, want the last 3: %v", len(urls), urls)
	}
	// Held copies of frames 3, 4 and 5 in order, never the live objects (which expire with the stream).
	held := 0
	for k, v := range g.store.objects {
		if strings.Contains(k, "/evidence/") {
			held++
			if !strings.HasPrefix(string(v), "frame-") || string(v) < "frame-3" {
				t.Errorf("held %s: %s", k, v)
			}
		}
	}
	if held != 3 {
		t.Errorf("%d held copies, want 3", held)
	}
	for _, u := range urls {
		if !strings.Contains(u, "/evidence/") {
			t.Errorf("a frame shown to staff is not the held copy: %s", u)
		}
	}
}

// flows/trust-safety.md §5: media cuts a stream on an unsafe frame; the cut
// files a staff report that holds the last three frames with the recording.
func TestAnUnsafeFrameCutFilesAReportWithItsFramesInTheQueue(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	staff := g.staff(t)
	stream := g.liveStream(t, ada, "live")
	g.putFrames(stream, 4)

	raw, _ := json.Marshal(map[string]any{"stream_id": stream, "state": "cut", "at": time.Now().UTC().Format(time.RFC3339Nano),
		"reason": "unsafe_frame", "frame_decision_id": "11111111-1111-4111-8111-111111111111"})
	if err := g.s.OnLiveState(context.Background(), raw); err != nil {
		t.Fatal(err)
	}
	row := g.queueRow(t, staff, "live", stream)
	if row == nil {
		t.Fatal("the cut stream is not in the queue")
	}
	if row["source"] != "system" || row["reason"] != "other" || row["evidence_hold_until"] == nil {
		t.Fatalf("the cut's report: %v", row)
	}
	if n := len(frameURLs(t, row)); n != 3 {
		t.Fatalf("staff see %d frames of the cut, want 3", n)
	}
	// A staff cut files no such report: the host did nothing a frame showed.
	other := g.liveStream(t, ada, "live")
	if st, b := g.call(t, staff, "POST", "/moderation/live/"+other+"/cut", map[string]any{"reason": "unsafe_frame"}); st != 204 {
		t.Fatalf("staff cut: %d %v", st, b)
	}
	if g.queueRow(t, staff, "live", other) != nil {
		t.Fatal("a staff cut filed a report")
	}
}
