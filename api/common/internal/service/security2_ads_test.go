package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// Round 2, ads: a campaign an advertiser drafts through their own session names
// their own designer profile, and its creative only their own post.
func TestSecurity2AdvertiserDraftsOnlyUnderTheirOwnProfile(t *testing.T) {
	a := adsSetup(t)
	d, other := a.designer(t), a.designer(t)
	mine, theirs := a.post(t, d, "Boubou"), a.post(t, other, "Agbada")
	exec := func(q string, args ...any) (int64, error) {
		var n int64
		err := a.db.AsAccount(context.Background(), d.AccountID, func(tx pgx.Tx) error {
			tag, err := tx.Exec(context.Background(), q, args...)
			n = tag.RowsAffected()
			return err
		})
		return n, err
	}
	const campaign = `INSERT INTO ad_campaign (id, designer_id, account_id, name, placements, audience, currency, budget_minor, starts_at, ends_at, status)
		VALUES ($1, $2, $3, 'draft', ARRAY['feed'], '{"kind":"everyone"}', 'NGN', 1000, now(), now() + interval '1 day', 'draft')`
	if n, err := exec(campaign, "00000000-0000-4000-8000-000000000001", *other.DesignerID, d.AccountID); err == nil && n > 0 {
		t.Error("an advertiser drafted a campaign under another designer's profile")
	}
	if n, err := exec(campaign, "00000000-0000-4000-8000-000000000002", *d.DesignerID, d.AccountID); err != nil || n != 1 {
		t.Fatalf("an advertiser could not draft under their own profile: %d %v", n, err)
	}
	const creative = `INSERT INTO ad_creative (campaign_id, kind, post_id) VALUES ($1, 'promoted_post', $2)`
	if n, err := exec(creative, "00000000-0000-4000-8000-000000000002", theirs); err == nil && n > 0 {
		t.Error("an advertiser promoted another designer's post")
	}
	if n, err := exec(creative, "00000000-0000-4000-8000-000000000002", mine); err != nil || n != 1 {
		t.Errorf("an advertiser could not promote their own post: %d %v", n, err)
	}
	// What the service does for an advertiser still works.
	id := a.create(t, d, campaignBody(mine, nil))
	a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+id, map[string]any{"name": "Renamed"}), 200)
}
