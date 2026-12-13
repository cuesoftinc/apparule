package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// racingPolicy edits the campaign while the policy is answering, as an advertiser
// editing in another tab would.
type racingPolicy struct {
	inner service.AdPolicy
	hook  func()
}

func (r *racingPolicy) Check(ctx context.Context, in service.AdPolicyRequest) (service.AdPolicyResult, error) {
	res, err := r.inner.Check(ctx, in)
	if r.hook != nil {
		h := r.hook
		r.hook = nil
		h()
	}
	return res, err
}

// Finding 16: the policy's verdict binds the content it checked.
func TestSecurityAdVerdictIsBoundToTheCheckedContent(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Boubou")
	bad := a.post(t, d, "guaranteed returns on every order")
	id := a.create(t, d, campaignBody(post, nil))
	a.s.Ads.Policy = &racingPolicy{inner: a.policy, hook: func() {
		a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+id, map[string]any{"creative": map[string]any{"kind": "promoted_post", "post_id": bad}}), 200)
	}}
	r := a.call(t, d, "POST", "/ads/campaigns/"+id+"/submit", nil)
	if r.Status != 409 || r.errCode() != "campaign_changed" {
		t.Fatalf("submit over an edit made while checking: %d %s", r.Status, r.Raw)
	}
	status, _, _, _, _ := a.campaignRow(t, id)
	if status != "draft" {
		t.Fatalf("the draft is %q, want draft", status)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_review`); n != 0 {
		t.Fatalf("%d verdicts were stored for content nobody checked", n)
	}
	// The same campaign submitted again is checked on what it now says.
	a.s.Ads.Policy = a.policy
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/submit", nil), 200)
	if r.str("status") != "rejected" {
		t.Fatalf("the edited headline was approved: %s", r.Raw)
	}
}

// Finding 3: an advertiser's own session cannot write the money, state or
// review columns of a campaign, a creative or a charge, only draft a clean one.
func TestSecurityAdvertiserSessionCannotWriteMoneyOrState(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Boubou")
	id := a.running(t, d, campaignBody(post, nil))
	draft := a.create(t, d, campaignBody(post, map[string]any{"name": "Draft"}))

	exec := func(q string, args ...any) (int64, error) {
		var n int64
		err := a.db.AsAccount(context.Background(), d.AccountID, func(tx pgx.Tx) error {
			tag, err := tx.Exec(context.Background(), q, args...)
			n = tag.RowsAffected()
			return err
		})
		return n, err
	}
	for name, q := range map[string]string{
		"commerce_state": `UPDATE ad_campaign SET commerce_state = 'budget_used' WHERE id = $1`,
		"spent":          `UPDATE ad_campaign SET spent_minor = 1 WHERE id = $1`,
		"cpm":            `UPDATE ad_campaign SET cpm_feed_minor = 1 WHERE id = $1`,
		"paid_at":        `UPDATE ad_campaign SET paid_at = NULL WHERE id = $1`,
		"status":         `UPDATE ad_campaign SET status = 'active' WHERE id = $1`,
		"budget":         `UPDATE ad_campaign SET budget_minor = budget_minor + 1 WHERE id = $1`,
	} {
		if n, err := exec(q, id); err == nil && n > 0 {
			t.Errorf("an advertiser changed %s through their own session", name)
		}
	}
	if n, err := exec(`UPDATE ad_creative SET review_state = 'approved' WHERE campaign_id = $1`, draft); err == nil && n > 0 {
		t.Error("an advertiser approved their own creative")
	}
	if n, err := exec(`UPDATE ad_charge SET state = 'held' WHERE campaign_id = $1`, id); err == nil && n > 0 {
		t.Error("an advertiser settled their own charge")
	}
	if n, err := exec(`DELETE FROM ad_campaign WHERE id = $1`, id); err == nil && n > 0 {
		t.Error("an advertiser deleted a live campaign through their own session")
	}
	if _, err := exec(`INSERT INTO ad_campaign (designer_id, account_id, name, placements, audience, currency, budget_minor, starts_at, ends_at, status, spent_minor, commerce_state)
		VALUES ($1, $2, 'sneaky', ARRAY['feed'], '{"kind":"everyone"}', 'NGN', 1000, now(), now() + interval '1 day', 'active', 500, 'active')`, *d.DesignerID, d.AccountID); err == nil {
		t.Error("an advertiser inserted a campaign that is already active and funded")
	}
	// What the service does still works: a clean draft, an edit, a pause.
	a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+draft, map[string]any{"name": "Renamed"}), 200)
	a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pause", nil), 200)
}
