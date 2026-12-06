-- Social set, block 0050-0059: impression and click rollups and the spend
-- hand-off to commerce (D77, D80). Written only by the one-minute counters_flush;
-- a lost Redis minute under-bills, never over-bills. Each ads.spend_batch carries
-- the campaign's cumulative totals, so a replayed or duplicated batch changes nothing.
SET LOCAL lock_timeout = '10s';

CREATE TABLE ad_rollup (
  campaign_id  uuid NOT NULL REFERENCES ad_campaign (id) ON DELETE CASCADE,
  day          date NOT NULL,
  placement    text NOT NULL CHECK (placement IN ('feed', 'story')),
  impressions  bigint NOT NULL DEFAULT 0 CHECK (impressions >= 0),
  -- Distinct viewers, estimated.
  reach_est    bigint NOT NULL DEFAULT 0 CHECK (reach_est >= 0),
  clicks       bigint NOT NULL DEFAULT 0 CHECK (clicks >= 0),
  -- Recognised by commerce at the frozen rate-card price and written back from ads.campaign_state.
  spend_minor  bigint NOT NULL DEFAULT 0 CHECK (spend_minor >= 0),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (campaign_id, day, placement)
);
ALTER TABLE ad_rollup ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_rollup FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_rollup_owner ON ad_rollup USING (app_campaign_visible(campaign_id)) WITH CHECK (app_bypass());

-- One row per ads.spend_batch sent (its id is the request_id commerce deduplicates on).
CREATE TABLE ad_spend_batch (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id          uuid NOT NULL REFERENCES ad_campaign (id) ON DELETE CASCADE,
  impressions_feed     bigint NOT NULL CHECK (impressions_feed >= 0),
  impressions_story    bigint NOT NULL CHECK (impressions_story >= 0),
  created_at           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ad_spend_batch_campaign ON ad_spend_batch (campaign_id, created_at DESC);
ALTER TABLE ad_spend_batch ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_spend_batch FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_spend_batch_system ON ad_spend_batch USING (app_bypass()) WITH CHECK (app_bypass());
