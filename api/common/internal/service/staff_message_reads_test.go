package service_test

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// TestNoStaffEndpointReadsAMessageOutsideAnEvidenceHold: flows/trust-safety.md
// §2 and §8. Two conversations hold 30 lines each; one line of the first is
// reported, so only that line and the 10 either side (00 to 20) are in a hold.
// Staff then call every read route they have, with the conversation and
// message ids, and no body carries a line outside the hold; the hold's own
// lines appear only in the queue row; and a conversation nobody reported
// shows nothing anywhere, even to a call that names it.
func TestNoStaffEndpointReadsAMessageOutsideAnEvidenceHold(t *testing.T) {
	g := glueSetup(t)
	bob, rita, dee := g.person(t, "bob"), g.person(t, "rita"), g.person(t, "dee")
	conv, msgs := g.conversation(t, "direct", []*service.Principal{bob, rita}, 30)
	quiet, _ := g.conversation(t, "direct", []*service.Principal{bob, dee}, 30)
	if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "message", "subject_id": msgs[10], "reason": "harassment"}); st != 201 {
		t.Fatalf("report: %d %v", st, b)
	}
	staff := g.staff(t)

	reads := []string{
		"/moderation/queue", "/moderation/queue?subject_kind=message", "/moderation/queue?subject_kind=conversation",
		"/moderation/queue?subject_kind=account", "/moderation/disputes", "/moderation/money", "/moderation/paused-designers",
		"/moderation/instance-requests", "/staff/verifications", "/staff/shipping-variance",
		"/moderation/requests/" + conv, "/moderation/requests/" + conv + "/messages",
		"/moderation/requests/" + quiet + "/messages",
		"/conversations/" + conv, "/conversations/" + conv + "/messages", "/conversations/" + quiet,
		"/conversations/" + quiet + "/messages", "/inbox",
	}
	held := func(body string) bool {
		for i := 0; i <= 20; i++ {
			if strings.Contains(body, "line "+twoDigits(i)) {
				return true
			}
		}
		return false
	}
	for _, path := range reads {
		_, out := g.call(t, staff, "GET", path, nil)
		raw, _ := json.Marshal(out)
		body := string(raw)
		for i := 21; i < 30; i++ {
			if strings.Contains(body, "line "+twoDigits(i)) {
				t.Errorf("GET %s shows line %d, which no hold keeps: %s", path, i, body)
			}
		}
		inQueue := strings.HasPrefix(path, "/moderation/queue")
		if !inQueue && held(body) {
			t.Errorf("GET %s shows a message outside the queue's hold: %s", path, body)
		}
	}
	// The hold's lines are in the queue row and nowhere else.
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=message", nil)
	row := glueItems(t, q)[0]
	if lines := row["preview"].(map[string]any)["messages"].([]any); len(lines) != 21 {
		t.Fatalf("the hold's 21 lines: %d", len(lines))
	}
}

func twoDigits(i int) string { return string(rune('0'+i/10)) + string(rune('0'+i%10)) }
