package service_test

import (
	"testing"
	"time"
)

func TestAdsAudienceSizeRoundsAndFloorsAtAThousand(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)

	// A handful of people is "under 1,000", never a number (D78).
	for range 3 {
		a.viewer(t)
	}
	r := a.must(t, a.call(t, d, "POST", "/ads/audience-size", map[string]any{"audience": map[string]any{"kind": "everyone"}}), 200)
	if r.num("under") != 1000 || r.Body["about"] != nil {
		t.Fatalf("a small audience: %s", r.Raw)
	}

	// Past 1,000 it is a figure rounded to the nearest 100.
	a.sql(t, `INSERT INTO account (id, username, email, age_band, deletion_state)
		SELECT gen_random_uuid(), 'aud' || n, 'aud' || n || '@example.com', '18_plus', 'active' FROM generate_series(1, 1234) n`)
	r = a.must(t, a.call(t, d, "POST", "/ads/audience-size", map[string]any{"audience": map[string]any{"kind": "everyone"}}), 200)
	if about := r.num("about"); about < 1000 || int64(about)%100 != 0 || r.Body["under"] != nil {
		t.Fatalf("a large audience: %s", r.Raw)
	}

	if got := a.call(t, a.viewer(t), "POST", "/ads/audience-size", map[string]any{"audience": map[string]any{"kind": "everyone"}}); got.Status != 403 {
		t.Fatalf("a shopper asked for an audience size: %d %s", got.Status, got.Raw)
	}
	if got := a.call(t, d, "POST", "/ads/audience-size", map[string]any{"audience": map[string]any{"kind": "interests"}}); got.Status != 422 {
		t.Fatalf("interests with no tags: %d %s", got.Status, got.Raw)
	}
}

func TestAdsReportCountsTheSavesOfThePromotedPostWhileItRan(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Agbada", "agbada")
	id := a.running(t, d, campaignBody(post, nil))

	// Two saves while the campaign runs; one older than its start does not count.
	for range 2 {
		fan := a.viewer(t)
		a.sql(t, `INSERT INTO post_save (post_id, account_id) VALUES ($1, $2)`, post, fan.AccountID)
	}
	early := a.viewer(t)
	a.sql(t, `INSERT INTO post_save (post_id, account_id, created_at) VALUES ($1, $2, $3)`, post, early.AccountID, time.Now().Add(-90*24*time.Hour))

	r := a.must(t, a.call(t, d, "GET", "/ads/campaigns/"+id+"/report", nil), 200)
	if got := r.num("totals", "saves"); got != 2 {
		t.Fatalf("saves = %v, want 2: %s", got, r.Raw)
	}
}
