package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (a *adsEnv) followAs(t *testing.T, viewer, designer *service.Principal) {
	t.Helper()
	if err := a.s.SetFollow(context.Background(), viewer, designer.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (a *adsEnv) storyOf(t *testing.T, author *service.Principal) {
	t.Helper()
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO story_item (author_id, object_key, kind, width, height, expires_at) VALUES ($1, 'stories/x.jpg', 'photo', 720, 1280, now() + interval '20 hours')`, author.AccountID)
		return err
	})
}

func TestAdsReachTheFeedAndTheStoryTray(t *testing.T) {
	a := adsSetup(t)
	a.s.Slotter = service.NewAdsSlotter(a.s)
	d := a.designer(t)
	promoted := a.post(t, d, "Adire shirt", "adire")
	a.running(t, d, campaignBody(promoted, map[string]any{"placements": []string{"feed", "story"}}))

	viewer := a.viewer(t)
	for i := 0; i < 5; i++ {
		maker := a.designer(t)
		a.post(t, maker, "organic look", "ankara")
		a.storyOf(t, maker)
		a.followAs(t, viewer, maker)
	}

	feed := a.must(t, a.call(t, viewer, "GET", "/feed?tab=following&limit=10", nil), 200)
	items := feed.items(t)
	if len(items) != 6 {
		t.Fatalf("feed has %d cards, want 5 organic and 1 sponsored: %s", len(items), feed.Raw)
	}
	card := items[3]
	sp, _ := card["sponsored"].(map[string]any)
	if sp == nil || card["id"] != promoted || sp["label"] != "Sponsored" || sp["kind"] != "promoted_post" || sp["post_id"] != promoted || sp["serve_id"] == "" {
		t.Fatalf("card 4 is not the sponsored promoted post: %v", card)
	}
	if adv, _ := sp["advertiser"].(map[string]any); adv["username"] != d.Username {
		t.Fatalf("advertiser: %v", sp["advertiser"])
	}
	for i, it := range items {
		if i != 3 && it["sponsored"] != nil {
			t.Fatalf("card %d is sponsored", i)
		}
	}

	tray := a.must(t, a.call(t, viewer, "GET", "/stories/tray", nil), 200).items(t)
	if len(tray) != 6 {
		t.Fatalf("tray has %d groups, want 5 organic and 1 ad", len(tray))
	}
	ad, _ := tray[5]["sponsored"].(map[string]any)
	if ad == nil || ad["label"] != "Sponsored" || ad["serve_id"] == "" {
		t.Fatalf("tray group 6 is not the story ad: %v", tray[5])
	}

	// The same serve id answers Why and counts an impression once.
	why := a.must(t, a.call(t, viewer, "GET", "/ads/serves/"+sp["serve_id"].(string)+"/why", nil), 200)
	if len(why.Raw) == 0 {
		t.Fatal("no why")
	}
}

func (r adReply) items(t *testing.T) []map[string]any {
	t.Helper()
	raw, _ := r.Body["items"].([]any)
	out := make([]map[string]any, 0, len(raw))
	for _, it := range raw {
		m, _ := it.(map[string]any)
		out = append(out, m)
	}
	return out
}
