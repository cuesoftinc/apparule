package service_test

import (
	"context"
	"github.com/jackc/pgx/v5"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// flows/trust-safety.md §2: a reported story's media stays readable by staff
// after the story is purged, and goes 30 days after the report.
func TestAReportedStoryOutlivesItsPurgeInTheHoldAndGoesAfterThirtyDays(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita")
	story, key := g.story(t, ada, "everyone", 20)
	if st, b := g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": story, "reason": "inappropriate"}); st != 201 {
		t.Fatalf("report: %d %v", st, b)
	}
	var copyKey string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT object_keys[1] FROM evidence_hold WHERE subject_kind = 'story'`).Scan(&copyKey)
	})

	// The story expires and the real purge runs.
	g.exec(t, `UPDATE story_item SET created_at = now() - interval '26 hours', expires_at = now() - interval '2 hours' WHERE id = $1`, story)
	job := &sweep.Sweeper{DB: g.db, Store: g.store, Services: g.s, Now: time.Now}
	if err := job.Stories(ctx); err != nil {
		t.Fatal(err)
	}
	if n := g.count(t, `SELECT count(*) FROM story_item WHERE id = $1`, story); n != 0 {
		t.Fatal("the story was not purged")
	}
	if _, ok := g.store.objects[key]; ok {
		t.Fatal("the purge left the story's own media")
	}
	if _, ok := g.store.objects[copyKey]; !ok {
		t.Fatal("the purge took the evidence copy")
	}

	// Staff still read the report, with the held media behind it.
	staff := g.staff(t)
	_, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=story", nil)
	rows := glueItems(t, q)
	if len(rows) != 1 || rows[0]["evidence_hold_until"] == nil {
		t.Fatalf("the purged story's report stays in the queue with its hold: %v", rows)
	}
	thumb, _ := rows[0]["preview"].(map[string]any)["thumb_url"].(string)
	if !strings.Contains(thumb, "/evidence/") {
		t.Fatalf("staff are shown the held copy once the story is gone, got %q", thumb)
	}

	// 30 days on, the hold and its copy go.
	g.exec(t, `UPDATE evidence_hold SET held_until = now() - interval '1 minute'`)
	if err := job.SocialRetention(ctx); err != nil {
		t.Fatal(err)
	}
	if _, ok := g.store.objects[copyKey]; ok {
		t.Fatal("the copy outlived its 30 days")
	}
}
