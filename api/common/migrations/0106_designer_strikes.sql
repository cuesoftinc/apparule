-- Designer strikes (flows/designer.md §3): an escrow-timeout refund records one;
-- three uncleared in 90 days pause the designer until staff clear them. Apart
-- from account_strike, which counts live-stream cuts only.
SET LOCAL lock_timeout = '10s';

CREATE TABLE designer_strike (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  designer_id uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  request_id  uuid NOT NULL UNIQUE REFERENCES request (id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  cleared_at  timestamptz
);
CREATE INDEX designer_strike_designer ON designer_strike (designer_id, created_at DESC);
ALTER TABLE designer_strike ENABLE ROW LEVEL SECURITY;
ALTER TABLE designer_strike FORCE ROW LEVEL SECURITY;
CREATE POLICY designer_strike_system ON designer_strike USING (app_bypass()) WITH CHECK (app_bypass());

-- One open row per paused designer; a request to a paused designer reads it as the shopper.
CREATE TABLE designer_pause (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  designer_id uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  paused_at   timestamptz NOT NULL DEFAULT now(),
  cleared_at  timestamptz,
  cleared_by  uuid REFERENCES account (id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX designer_pause_open ON designer_pause (designer_id) WHERE cleared_at IS NULL;
ALTER TABLE designer_pause ENABLE ROW LEVEL SECURITY;
ALTER TABLE designer_pause FORCE ROW LEVEL SECURITY;
CREATE POLICY designer_pause_read ON designer_pause FOR SELECT USING (true);
CREATE POLICY designer_pause_system ON designer_pause USING (app_bypass()) WITH CHECK (app_bypass());
