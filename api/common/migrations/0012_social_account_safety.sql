-- Social set, block 0012-0019: safety and feed glue (docs/social-contract.md).
-- Applies before every other social block, so nothing here references a table
-- the later blocks create. Age band: data-model.md §7.0, flows/trust-safety.md §3.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account
  ADD COLUMN age_band text CHECK (age_band IN ('13_17', '18_plus')),
  ADD COLUMN age_checked_at timestamptz,
  ADD COLUMN messaging_restricted_until timestamptz,
  ADD COLUMN live_suspended_until timestamptz;

-- A stream cut for safety records a strike (D85); a second within 90 days goes
-- to staff review. Strikes never touch orders, posts or payouts.
CREATE TABLE account_strike (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('live_cut')),
  reason      text NOT NULL,
  subject_id  text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX account_strike_account ON account_strike (account_id, created_at DESC);
ALTER TABLE account_strike ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_strike FORCE ROW LEVEL SECURITY;
CREATE POLICY account_strike_system ON account_strike USING (app_bypass()) WITH CHECK (app_bypass());
