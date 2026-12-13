-- Social set, block 0050-0059: a campaign an advertiser drafts through their own
-- session names their own designer profile, and its creative names only a post
-- of that designer and an upload of that account (security review round 2).
-- The service checks the same; the database now does too.
SET LOCAL lock_timeout = '10s';

DROP POLICY ad_campaign_draft ON ad_campaign;
CREATE POLICY ad_campaign_draft ON ad_campaign FOR INSERT WITH CHECK (app_bypass() OR (
  account_id = app_account()
  AND EXISTS (SELECT 1 FROM designer_profile d WHERE d.id = designer_id AND d.account_id = app_account())
  AND status = 'draft' AND commerce_state = 'none' AND commerce_state_at IS NULL
  AND spent_minor = 0 AND paid_at IS NULL AND refund_requested_at IS NULL AND pending_budget_minor IS NULL AND ended_reason IS NULL
  AND cpm_feed_minor IS NULL AND cpm_story_minor IS NULL AND paused_reason IS NULL));

DROP POLICY ad_creative_draft ON ad_creative;
CREATE POLICY ad_creative_draft ON ad_creative FOR INSERT WITH CHECK (app_bypass() OR (
  review_state = 'pending' AND rejection_reason IS NULL AND app_campaign_visible(campaign_id)
  AND (post_id IS NULL OR EXISTS (SELECT 1 FROM post p JOIN ad_campaign c ON c.designer_id = p.designer_id
        WHERE p.id = post_id AND c.id = campaign_id))
  AND (media_id IS NULL OR EXISTS (SELECT 1 FROM media m WHERE m.id = media_id AND m.account_id = app_account()))));
