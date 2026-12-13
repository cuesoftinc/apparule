package service_test

import (
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (g *glue) evidenceCopies() int {
	n := 0
	for k := range g.store.objects {
		if strings.Contains(k, "/evidence/") {
			n++
		}
	}
	return n
}

// Finding 8: a second reporter on a held subject leaves no orphaned copy.
func TestSecurityReportOnAHeldSubjectLeavesNoOrphanCopy(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	sam := g.person(t, "sam")
	story, _ := g.story(t, ada, "everyone", 20)
	for _, who := range []*service.Principal{rita, sam} {
		if st, b := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"}); st != 201 {
			t.Fatalf("report: %d %v", st, b)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold`); n != 1 {
		t.Fatalf("one hold per subject: %d", n)
	}
	if n := g.evidenceCopies(); n != 1 {
		t.Fatalf("%d evidence copies in storage, want the 1 the hold names", n)
	}
}

// Finding 9: dismissing a report drops only the hold of the dismissed reports,
// and keeps the proof behind a report that was actioned.
func TestSecurityDismissKeepsTheHoldOfAnActionedReport(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	sam := g.person(t, "sam")
	staff := g.staff(t)
	story, _ := g.story(t, ada, "everyone", 20)

	st, first := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "harassment"})
	if st != 201 {
		t.Fatalf("report: %d %v", st, first)
	}
	if st, b := g.call(t, staff, "POST", "/moderation/reports/"+first["id"].(string)+"/action", map[string]any{"action": "restrict_messaging", "days": 7}); st != 200 {
		t.Fatalf("action: %d %v", st, b)
	}
	st, second := g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "spam"})
	if st != 201 {
		t.Fatalf("second report: %d %v", st, second)
	}
	if st, b := g.call(t, staff, "POST", "/moderation/reports/"+second["id"].(string)+"/action", map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatalf("dismiss: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM evidence_hold WHERE subject_kind = 'story'`); n != 1 {
		t.Fatalf("dismissing a later report dropped the hold behind the actioned one: %d holds", n)
	}
	if n := g.evidenceCopies(); n != 1 {
		t.Fatalf("the actioned report's copy is gone from storage: %d", n)
	}
}
