-- Social set, block 0050-0059: ads (data-model.md §7.6, flows/ads.md, D75-D80).
-- Campaigns, creatives, review, the rate card and hides. Advertisers are
-- designer profiles (D65). Money is an integer in minor units with an ISO 4217
-- currency on every amount (C37). Serving and the dashboard are common's;
-- the charge, spend recognition and refunds are commerce's (D77, D5).
SET LOCAL lock_timeout = '10s';

CREATE TABLE ad_campaign (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  designer_id            uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  account_id             uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  name                   text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
  placements             text[] NOT NULL CHECK (cardinality(placements) BETWEEN 1 AND 2 AND placements <@ ARRAY['feed', 'story']),
  -- {kind: everyone|followers|interests, regions: [{country, state?, city?}], style_tags: []}: a rule, never a list of people (D78).
  audience               jsonb NOT NULL,
  currency               char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  budget_minor           bigint NOT NULL CHECK (budget_minor > 0),
  spent_minor            bigint NOT NULL DEFAULT 0 CHECK (spent_minor >= 0 AND spent_minor <= budget_minor),
  daily_cap_minor        bigint CHECK (daily_cap_minor > 0 AND daily_cap_minor <= budget_minor),
  -- The rate-card price per 1,000 for each placement, frozen at approval (D75).
  cpm_feed_minor         bigint CHECK (cpm_feed_minor > 0),
  cpm_story_minor        bigint CHECK (cpm_story_minor > 0),
  frequency_cap_per_day  smallint NOT NULL DEFAULT 3 CHECK (frequency_cap_per_day BETWEEN 1 AND 3),
  starts_at              timestamptz NOT NULL,
  ends_at                timestamptz NOT NULL,
  status                 text NOT NULL DEFAULT 'draft' CHECK (status IN
                         ('draft', 'in_review', 'rejected', 'approved', 'scheduled', 'active', 'paused', 'budget_used', 'ended', 'cancelled')),
  paused_reason          text CHECK (paused_reason IN ('advertiser', 'edit_in_review', 'reports', 'staff', 'dispute')),
  -- The last state commerce published (ads.campaign_state); serving reads only this, and no state means no ad (D77).
  commerce_state         text NOT NULL DEFAULT 'none' CHECK (commerce_state IN ('none', 'active', 'budget_used')),
  commerce_state_at      timestamptz,
  paid_at                timestamptz,
  refund_requested_at    timestamptz,
  idempotency_key        text,
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at AND ends_at <= starts_at + interval '30 days'),
  CHECK (cpm_feed_minor IS NOT NULL OR NOT 'feed' = ANY (placements) OR status IN ('draft', 'in_review', 'rejected', 'cancelled')),
  CHECK (cpm_story_minor IS NOT NULL OR NOT 'story' = ANY (placements) OR status IN ('draft', 'in_review', 'rejected', 'cancelled'))
);
CREATE UNIQUE INDEX ad_campaign_idem ON ad_campaign (account_id, idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE INDEX ad_campaign_designer ON ad_campaign (designer_id, created_at DESC);
-- Serving and the ads_schedule sweep read these.
CREATE INDEX ad_campaign_live ON ad_campaign (starts_at, ends_at) WHERE status IN ('approved', 'scheduled', 'active');
CREATE INDEX ad_campaign_status ON ad_campaign (status, ends_at);

ALTER TABLE ad_campaign ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_campaign FORCE ROW LEVEL SECURITY;
-- The advertiser reads their own; serving, sweeps and staff use the bypass.
CREATE POLICY ad_campaign_owner ON ad_campaign USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

CREATE FUNCTION app_campaign_visible(row_campaign uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT app_bypass() OR EXISTS (SELECT 1 FROM ad_campaign c WHERE c.id = row_campaign)
$$;

-- One creative per campaign in the first release.
CREATE TABLE ad_creative (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id       uuid NOT NULL UNIQUE REFERENCES ad_campaign (id) ON DELETE CASCADE,
  kind              text NOT NULL CHECK (kind IN ('promoted_post', 'story_ad')),
  -- Promoted post: one of the advertiser's own posts or Reels. Deleting it ends the campaign (flows/ads.md §4).
  post_id           uuid REFERENCES post (id) ON DELETE SET NULL,
  media_id          uuid REFERENCES media (id) ON DELETE SET NULL,
  headline          text CHECK (char_length(headline) BETWEEN 1 AND 40),
  cta               text CHECK (cta IN ('view_look', 'request_look', 'view_profile')),
  review_state      text NOT NULL DEFAULT 'pending' CHECK (review_state IN ('pending', 'approved', 'rejected')),
  rejection_reason  text CHECK (rejection_reason IN
                    ('not_fashion', 'unsafe', 'misleading', 'prohibited_product', 'text_policy', 'low_quality')),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  CHECK (kind <> 'story_ad' OR post_id IS NULL),
  CHECK (kind = 'promoted_post' OR (media_id IS NOT NULL AND headline IS NOT NULL AND cta IS NOT NULL)),
  CHECK ((review_state = 'rejected') = (rejection_reason IS NOT NULL))
);
ALTER TABLE ad_creative ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_creative FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_creative_owner ON ad_creative USING (app_campaign_visible(campaign_id)) WITH CHECK (app_campaign_visible(campaign_id));

CREATE TABLE ad_review (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  creative_id       uuid NOT NULL REFERENCES ad_creative (id) ON DELETE CASCADE,
  outcome           text NOT NULL CHECK (outcome IN ('approved', 'rejected')),
  reason            text CHECK (reason IN ('not_fashion', 'unsafe', 'misleading', 'prohibited_product', 'text_policy', 'low_quality')),
  -- 'system' (gate and text policy) or a staff account id.
  decided_by        text NOT NULL,
  gate_decision_id  uuid,
  created_at        timestamptz NOT NULL DEFAULT now(),
  CHECK ((outcome = 'rejected') = (reason IS NOT NULL))
);
CREATE INDEX ad_review_creative ON ad_review (creative_id, created_at DESC);
ALTER TABLE ad_review ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_review FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_review_system ON ad_review USING (app_bypass()) WITH CHECK (app_bypass());

-- The price list (D75). Other currencies derive from the daily rate and are
-- rounded up to the smallest unit; a row per currency, region_tier 'all'.
CREATE TABLE ad_rate_card (
  placement       text NOT NULL CHECK (placement IN ('feed', 'story')),
  region_tier     text NOT NULL DEFAULT 'all',
  currency        char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  cpm_minor       bigint NOT NULL CHECK (cpm_minor > 0),
  effective_from  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (placement, region_tier, currency, effective_from)
);
INSERT INTO ad_rate_card (placement, currency, cpm_minor) VALUES
  ('feed', 'NGN', 250000), ('feed', 'USD', 200), ('feed', 'GBP', 160), ('feed', 'EUR', 190),
  ('story', 'NGN', 300000), ('story', 'USD', 240), ('story', 'GBP', 190), ('story', 'EUR', 230);

-- A hidden campaign never returns to that account (D77).
CREATE TABLE ad_hide (
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  campaign_id  uuid NOT NULL REFERENCES ad_campaign (id) ON DELETE CASCADE,
  reason       text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, campaign_id)
);
ALTER TABLE ad_hide ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_hide FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_hide_owner ON ad_hide USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
