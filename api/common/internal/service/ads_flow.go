package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// adReasons are the rejection reasons and what the advertiser reads (D79).
var adReasons = map[string]string{
	"not_fashion":        "Ads on Apparule are about fashion",
	"unsafe":             "It breaks the safety rules",
	"misleading":         "It makes a claim that isn't true",
	"prohibited_product": "It promotes a product Apparule doesn't allow",
	"text_policy":        "Its text breaks the ad policy",
	"low_quality":        "The picture is too low quality",
}

func policyUnavailable() *Error {
	return newErr(http.StatusServiceUnavailable, "moderation_unavailable", "Ads can't be reviewed right now; try again shortly")
}

// SubmitAdCampaign moves a draft to review: the text policy answers at once
// for a clear case, an unsure one waits for staff (24 h). Unreachable policy
// is a 503 and the draft stays a draft; nothing is approved unchecked.
func (s *Services) SubmitAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	id, err := adID(id)
	if err != nil {
		return nil, err
	}
	var req AdPolicyRequest
	var checked string
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, false)
		if err != nil {
			return err
		}
		if c.AccountID != p.AccountID {
			return repository.ErrNotFound
		}
		if c.Status != "draft" {
			return adNotEditable("Only a draft can be submitted")
		}
		if c.StartsAt.Before(s.Now().Add(time.Hour)) {
			return adInvalid("audience_invalid", "A campaign starts at least one hour after it is submitted", "starts_at")
		}
		if req, err = s.policyRequest(ctx, tx, c); err != nil {
			return err
		}
		checked = checkedContent(req, c)
		return nil
	}); err != nil {
		return nil, err
	}
	res, err := s.checkAdPolicy(ctx, req)
	if err != nil {
		return nil, err
	}
	var row *repository.AdCampaignRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if c.Status != "draft" {
			return adNotEditable("Only a draft can be submitted")
		}
		// The verdict belongs to the content that was checked: an edit made while
		// the policy was answering must be checked again, not approved on the old answer.
		now, err := s.policyRequest(ctx, tx, c)
		if err != nil {
			return err
		}
		if checkedContent(now, c) != checked {
			return conflict("campaign_changed", "The ad changed while it was being checked; submit it again")
		}
		c.Status = "in_review"
		if err := s.applyPolicy(ctx, tx, c, res); err != nil {
			return err
		}
		row = c
		return repository.SaveAdCampaign(ctx, tx, c)
	})
	if err != nil {
		return nil, err
	}
	return s.adOut(ctx, row), nil
}

// checkedContent is what a policy verdict is bound to: the text it read and
// the post and picture behind it.
func checkedContent(req AdPolicyRequest, c *repository.AdCampaignRow) string {
	return fmt.Sprintf("%v|%s|%s", req, deref(c.Creative.PostID), deref(c.Creative.MediaID))
}

func (s *Services) policyRequest(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow) (AdPolicyRequest, error) {
	req := AdPolicyRequest{CampaignID: c.ID, CreativeID: c.CreativeID, Kind: c.Creative.Kind, Headline: deref(c.Creative.Headline)}
	if c.Creative.PostID != nil {
		caption, err := repository.AdPostCaption(ctx, tx, *c.Creative.PostID)
		if errors.Is(err, repository.ErrNotFound) {
			return req, adInvalid("validation_failed", "The post you chose is gone; pick another", "creative.post_id")
		}
		if err != nil {
			return req, err
		}
		req.Caption = caption
	} else if c.Creative.Kind == "promoted_post" {
		return req, adInvalid("validation_failed", "The post you chose is gone; pick another", "creative.post_id")
	}
	return req, nil
}

func (s *Services) checkAdPolicy(ctx context.Context, req AdPolicyRequest) (AdPolicyResult, error) {
	if s.Ads.Policy == nil {
		return AdPolicyResult{}, policyUnavailable()
	}
	res, err := s.Ads.Policy.Check(ctx, req)
	if err != nil {
		slog.WarnContext(ctx, "ad policy unreachable", "step", "ads.review", "campaign_id", req.CampaignID, "error", err)
		return res, policyUnavailable()
	}
	return res, nil
}

// applyPolicy writes the text policy's answer for a campaign in review (or a
// live one paused for an edit): approved, rejected, or kept for staff.
func (s *Services) applyPolicy(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, res AdPolicyResult) error {
	switch res.Decision {
	case "allowed":
		return s.approveAd(ctx, tx, c, "system")
	case "refused":
		return s.rejectAd(ctx, tx, c, res.Reason, "system")
	}
	return repository.Bypass(ctx, tx, func() error {
		return repository.OpenAdReport(ctx, tx, c.CreativeID, map[string]any{
			"campaign": c.Name, "kind": c.Creative.Kind, "headline": deref(c.Creative.Headline),
		})
	})
}

// reviewCampaign runs the policy over a creative that awaits review (a live
// edit, or a submit the sweep retries) and applies the answer. A Policy that
// is away leaves it pending.
func (s *Services) reviewCampaign(ctx context.Context, id string) error {
	var req AdPolicyRequest
	var checked string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, false)
		if err != nil {
			return err
		}
		if !awaitsReview(c) {
			return errSkip
		}
		if req, err = s.policyRequest(ctx, tx, c); err != nil {
			return err
		}
		checked = checkedContent(req, c)
		return nil
	})
	if errors.Is(err, errSkip) {
		return nil
	}
	if err != nil {
		return err
	}
	res, err := s.checkAdPolicy(ctx, req)
	if err != nil {
		var e *Error
		if errors.As(err, &e) && e.Code == "moderation_unavailable" {
			return nil // stays pending; ads_schedule asks again
		}
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		c, err := repository.GetAdCampaign(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if !awaitsReview(c) {
			return nil
		}
		now, err := s.policyRequest(ctx, tx, c)
		if err != nil {
			return err
		}
		if checkedContent(now, c) != checked {
			return nil // edited meanwhile: stays pending and the sweep checks the new content
		}
		if err := s.applyPolicy(ctx, tx, c, res); err != nil {
			return err
		}
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}

var errSkip = errors.New("skip")

// awaitsReview is a creative whose answer has not been written: in review,
// or the edit of a live campaign.
func awaitsReview(c *repository.AdCampaignRow) bool {
	if c.Creative.ReviewState != "pending" {
		return false
	}
	return c.Status == "in_review" || (c.Status == "paused" && c.PausedReason != nil && *c.PausedReason == "edit_in_review")
}

func (s *Services) approveAd(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, by string) error {
	if err := repository.Bypass(ctx, tx, func() error { return repository.InsertAdReview(ctx, tx, c.CreativeID, "approved", nil, by) }); err != nil {
		return err
	}
	c.Creative.ReviewState, c.Creative.RejectionReason = "approved", nil
	text := say("n.ad_approved")
	switch c.Status {
	case "in_review":
		// The price is frozen at approval (D75): a later rate-card change never moves it.
		rates, err := adRates(ctx, tx, c.Currency)
		if err != nil {
			return err
		}
		c.CPMMinor = &model.AdCPM{}
		for _, pl := range c.Placements {
			cpm := rates[pl]
			if pl == ads.PlacementFeed {
				c.CPMMinor.Feed = &cpm
			} else {
				c.CPMMinor.Story = &cpm
			}
		}
		c.Status = "approved"
		name := c.Name
		text = func(lang string) string { return ads.ApprovedUnpaidIn(lang, name) }
	case "paused":
		c.Status = liveStatus(c, s.Now())
		c.PausedReason = nil
		text = say("n.ad_edit_approved", "name", c.Name)
	}
	return s.adNote(ctx, tx, c, "ad_review", text)
}

func (s *Services) rejectAd(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, reason, by string) error {
	if _, ok := adReasons[reason]; !ok {
		return adInvalid("validation_failed", "A rejection needs one reason", "reason")
	}
	if err := repository.Bypass(ctx, tx, func() error { return repository.InsertAdReview(ctx, tx, c.CreativeID, "rejected", &reason, by) }); err != nil {
		return err
	}
	c.Creative.ReviewState, c.Creative.RejectionReason = "rejected", &reason
	if c.Status == "in_review" {
		c.Status = "rejected"
	}
	name := c.Name
	return s.adNote(ctx, tx, c, "ad_review", func(lang string) string {
		why := i18n.T(lang, "ad.reason."+reason)
		return i18n.T(lang, "n.ad_rejected", "name", name, "reason", strings.ToLower(why[:1])+why[1:])
	})
}

// liveStatus is where a paid, approved campaign sits by the clock.
func liveStatus(c *repository.AdCampaignRow, now time.Time) string {
	if c.StartsAt.After(now) {
		return "scheduled"
	}
	return "active"
}

func (s *Services) adNote(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, kind string, text func(string) string) error {
	return notify(ctx, tx, note{To: c.AccountID, Kind: kind, PayloadRef: c.ID, RefKind: "campaign", Msg: text})
}

// DecideAd is POST /moderation/ads/{creative_id}/decision: staff settle an ad
// the policy was unsure about, or one that was appealed.
func (s *Services) DecideAd(ctx context.Context, p *Principal, creativeID, outcome, reason string) (*model.AdCampaign, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	creativeID, err := adID(creativeID)
	if err != nil {
		return nil, err
	}
	if outcome != "approve" && outcome != "reject" {
		return nil, invalid("outcome is approve or reject")
	}
	if outcome == "reject" {
		if _, ok := adReasons[reason]; !ok {
			return nil, invalid("a rejection needs one reason")
		}
	}
	var row *repository.AdCampaignRow
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		c, err := repository.AdCampaignByCreative(ctx, tx, creativeID, true)
		if err != nil {
			return err
		}
		if err := refuseOwnCase(p, c.AccountID); err != nil {
			return err
		}
		if !awaitsReview(c) {
			return adNotEditable("This ad isn't waiting for a decision")
		}
		action := "dismiss"
		if outcome == "approve" {
			err = s.approveAd(ctx, tx, c, p.AccountID)
		} else {
			action = "pause_ad"
			err = s.rejectAd(ctx, tx, c, reason, p.AccountID)
		}
		if err != nil {
			return err
		}
		if err := repository.CloseAdReports(ctx, tx, creativeID, p.AccountID, action); err != nil {
			return err
		}
		row = c
		return repository.SaveAdCampaign(ctx, tx, c)
	})
	if err != nil {
		return nil, err
	}
	return s.adOut(ctx, row), nil
}

// AppealAdCampaign is POST /ads/campaigns/{id}/appeal: Ask for Another Look.
// An ad the system rejected goes to the staff queue (24 h) unchanged; a person
// settles it with the same decision as an unsure ad. An ad a person rejected
// is edited and submitted again instead.
func (s *Services) AppealAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if c.Status != "rejected" {
			return adNotEditable("Only a rejected ad can be sent for another look")
		}
		var by string
		if err := repository.Bypass(ctx, tx, func() (err error) {
			by, err = repository.AdLastReviewBy(ctx, tx, c.CreativeID)
			return err
		}); err != nil {
			return err
		}
		if by != "system" {
			return adNotEditable("A person has already looked at this ad. Edit it and send it again")
		}
		c.Status, c.Creative.ReviewState, c.Creative.RejectionReason = "in_review", "pending", nil
		if err := repository.Bypass(ctx, tx, func() error {
			return repository.OpenAdReport(ctx, tx, c.CreativeID, map[string]any{
				"campaign": c.Name, "kind": c.Creative.Kind, "headline": deref(c.Creative.Headline), "appeal": true,
			})
		}); err != nil {
			return err
		}
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}

// ── Pause, resume, end, cancel ──────────────────────────────────────────

func (s *Services) PauseAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if c.Status != "active" && c.Status != "scheduled" {
			return adNotEditable("Only a running or scheduled campaign can be paused")
		}
		reason := "advertiser"
		c.Status, c.PausedReason = "paused", &reason
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}

func (s *Services) ResumeAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if c.Status != "paused" || c.PausedReason == nil || *c.PausedReason != "advertiser" {
			return adNotEditable("This campaign can't be resumed by you right now")
		}
		if !c.EndsAt.After(s.Now()) {
			return adNotEditable("This campaign's dates have passed")
		}
		c.Status, c.PausedReason = liveStatus(c, s.Now()), nil
		return repository.SaveAdCampaign(ctx, tx, c)
	})
}

// EndAdCampaign stops delivery now; what was paid and not spent is refunded
// through ads.refund_requested (D76).
func (s *Services) EndAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if !isPaidLive(c.Status) {
			return adNotEditable("Only a running campaign can be ended")
		}
		return s.finishAd(ctx, tx, c, "ended", "advertiser")
	})
}

// CancelAdCampaign is for an approved campaign that has not run: nothing paid
// is cancelled with no refund; a payment made is refunded in full.
func (s *Services) CancelAdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		switch c.Status {
		case "approved", "scheduled":
		case "paused":
			if c.PaidAt == nil || c.SpentMinor > 0 {
				return adNotEditable("This campaign has run; end it instead")
			}
		default:
			return adNotEditable("Only an approved campaign that has not run can be cancelled")
		}
		if c.SpentMinor > 0 || (c.Status == "scheduled" && c.StartsAt.Before(s.Now())) {
			return adNotEditable("This campaign has run; end it instead")
		}
		return s.finishAd(ctx, tx, c, "cancelled", "advertiser")
	})
}

// finishAd ends or cancels a campaign. A paid one sends its last durable
// totals and asks commerce for the refund of the remainder.
func (s *Services) finishAd(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, status, why string) error {
	c.Status, c.PausedReason, c.PendingBudgetMinor = status, nil, nil
	if err := repository.SaveAdCampaign(ctx, tx, c); err != nil {
		return err
	}
	if err := repository.SetAdEndedReason(ctx, tx, c.ID, why); err != nil {
		return err
	}
	text := say("n.ad_ended", "name", c.Name)
	if c.PaidAt != nil && c.RefundRequestedAt == nil {
		if err := s.sendSpendBatch(ctx, tx, c); err != nil {
			return err
		}
		reason := status
		if why == "post_deleted" {
			reason = "post_deleted"
		} else if why == "staff" {
			reason = "staff"
		}
		now := s.Now()
		c.RefundRequestedAt = &now
		if err := repository.SaveAdCampaign(ctx, tx, c); err != nil {
			return err
		}
		refund, err := s.refundRequestOf(ctx, tx, c, reason)
		if err != nil {
			return err
		}
		if err := repository.EnqueueRequest(ctx, tx, kafka.EventAdsRefundRequested, c.ID, c.ID+":refund:"+reason, refund); err != nil {
			return err
		}
		text = say("n.ad_ended_refund", "name", c.Name)
		if c.PaidVia != nil {
			switch {
			case creditOnly(*c.PaidVia):
				text = say("n.ad_ended_credit", "name", c.Name)
			case appleOnly(*c.PaidVia):
				text = say("n.ad_ended_store", "name", c.Name)
			}
		}
	} else if c.PaidAt == nil {
		text = say("n.ad_cancelled", "name", c.Name)
	}
	return s.adNote(ctx, tx, c, "ad_ended", text)
}

// PauseAdForSafety is the glue domain's pause_ad action and the dispute path:
// the campaign stops serving at once with its reason, and only staff resume it.
func (s *Services) PauseAdForSafety(ctx context.Context, tx pgx.Tx, creativeID, reason string) error {
	if reason != "reports" && reason != "staff" && reason != "dispute" {
		return fmt.Errorf("unknown ad pause reason %q", reason)
	}
	c, err := repository.AdCampaignByCreative(ctx, tx, creativeID, true)
	if err != nil {
		return err
	}
	if c.Status != "active" && c.Status != "scheduled" && c.Status != "paused" {
		return nil
	}
	c.Status, c.PausedReason = "paused", &reason
	return repository.SaveAdCampaign(ctx, tx, c)
}

// refundRequestOf is ads.refund_requested with what commerce needs to work the
// remainder out: the settled charges (budget and VAT each paid, and how to find
// them at the provider), the impressions served and the frozen prices.
func (s *Services) refundRequestOf(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, reason string) (map[string]any, error) {
	out := map[string]any{"campaign_id": c.ID, "reason": reason, "currency": c.Currency}
	var charges []map[string]any
	err := repository.Bypass(ctx, tx, func() error {
		rows, err := repository.SettledAdCharges(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		for _, ch := range rows {
			entry := map[string]any{"reference": ch.Reference, "provider": ch.Provider, "budget_minor": ch.AmountMinor,
				"vat_minor": ch.VatMinor, "refunded_minor": ch.RefundedMinor}
			if ch.ProviderRef != nil {
				entry["provider_ref"] = *ch.ProviderRef
			}
			charges = append(charges, entry)
		}
		feed, story, err := repository.AdImpressionTotals(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		out["impressions"] = map[string]int64{"feed": feed, "story": story}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if charges == nil {
		charges = []map[string]any{}
	}
	out["charges"] = charges
	if c.CPMMinor != nil {
		cpm := map[string]int64{}
		if c.CPMMinor.Feed != nil {
			cpm["feed"] = *c.CPMMinor.Feed
		}
		if c.CPMMinor.Story != nil {
			cpm["story"] = *c.CPMMinor.Story
		}
		out["cpm_minor"] = cpm
	}
	return out, nil
}

// ── Final spend batch and money text ────────────────────────────────────

// sendSpendBatch queues ads.spend_batch with the campaign's cumulative
// durable impressions when they grew since the last batch (D80). Each batch
// is cumulative, so a replay recognises nothing twice.
func (s *Services) sendSpendBatch(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow) error {
	return repository.Bypass(ctx, tx, func() error { return s.sendSpendBatchSystem(ctx, tx, c) })
}

func (s *Services) sendSpendBatchSystem(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow) error {
	feed, story, err := repository.AdImpressionTotals(ctx, tx, c.ID)
	if err != nil {
		return err
	}
	lastFeed, lastStory, err := repository.LastAdSpendTotals(ctx, tx, c.ID)
	if err != nil {
		return err
	}
	if feed <= lastFeed && story <= lastStory {
		return nil
	}
	feed, story = max(feed, lastFeed), max(story, lastStory)
	id, err := repository.InsertAdSpendBatch(ctx, tx, c.ID, feed, story)
	if err != nil {
		return err
	}
	cpm := map[string]any{}
	if c.CPMMinor != nil {
		if c.CPMMinor.Feed != nil {
			cpm["feed"] = *c.CPMMinor.Feed
		}
		if c.CPMMinor.Story != nil {
			cpm["story"] = *c.CPMMinor.Story
		}
	}
	data := map[string]any{"batch_id": id, "campaign_id": c.ID, "currency": c.Currency, "impressions": map[string]int64{"feed": feed, "story": story},
		"budget_minor": c.BudgetMinor}
	if len(cpm) > 0 {
		data["cpm_minor"] = cpm
	}
	return repository.EnqueueRequest(ctx, tx, kafka.EventAdsSpendBatch, c.ID, id, data)
}

// adMoney writes an amount for a person (C60).
func adMoney(minor int64, cur string) string { return currency.Format(minor, cur) }
