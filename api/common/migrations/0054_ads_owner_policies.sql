-- Social set, block 0050-0059: an advertiser reads their own campaigns,
-- creatives and charges and drafts a clean new campaign; the money, state and
-- review columns change only under the bypass (security review 3). The service
-- writes them after applying its rules to a row it loaded as the advertiser.
SET LOCAL lock_timeout = '10s';

DROP POLICY ad_campaign_owner ON ad_campaign;
CREATE POLICY ad_campaign_read ON ad_campaign FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY ad_campaign_draft ON ad_campaign FOR INSERT WITH CHECK (app_bypass() OR (
  account_id = app_account() AND status = 'draft' AND commerce_state = 'none' AND commerce_state_at IS NULL
  AND spent_minor = 0 AND paid_at IS NULL AND refund_requested_at IS NULL AND pending_budget_minor IS NULL AND ended_reason IS NULL
  AND cpm_feed_minor IS NULL AND cpm_story_minor IS NULL AND paused_reason IS NULL));
-- A session may lock its own row (SELECT ... FOR UPDATE passes through this policy) but not change it.
CREATE POLICY ad_campaign_update ON ad_campaign FOR UPDATE USING (app_account_visible(account_id)) WITH CHECK (app_bypass());
CREATE POLICY ad_campaign_delete ON ad_campaign FOR DELETE USING (app_bypass());

DROP POLICY ad_creative_owner ON ad_creative;
CREATE POLICY ad_creative_read ON ad_creative FOR SELECT USING (app_campaign_visible(campaign_id));
CREATE POLICY ad_creative_draft ON ad_creative FOR INSERT WITH CHECK (app_bypass() OR (
  review_state = 'pending' AND rejection_reason IS NULL AND app_campaign_visible(campaign_id)));
CREATE POLICY ad_creative_update ON ad_creative FOR UPDATE USING (app_campaign_visible(campaign_id)) WITH CHECK (app_bypass());
CREATE POLICY ad_creative_delete ON ad_creative FOR DELETE USING (app_bypass());

DROP POLICY ad_charge_owner ON ad_charge;
CREATE POLICY ad_charge_read ON ad_charge FOR SELECT USING (app_campaign_visible(campaign_id));
CREATE POLICY ad_charge_write ON ad_charge FOR INSERT WITH CHECK (app_bypass());
CREATE POLICY ad_charge_update ON ad_charge FOR UPDATE USING (app_campaign_visible(campaign_id)) WITH CHECK (app_bypass());
CREATE POLICY ad_charge_delete ON ad_charge FOR DELETE USING (app_bypass());
