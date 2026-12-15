-- A sender's attempts at accounts that do not follow them (flows/trust-safety.md §3, Fan-out).
-- The send that was throttled rolls back with its transaction, so each attempt is written
-- on its own after the call; more than 25 different people in an hour files a staff report.
SET LOCAL lock_timeout = '10s';

CREATE TABLE fanout_attempt (
  id        bigserial PRIMARY KEY,
  sender_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  target_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX fanout_attempt_sender_at ON fanout_attempt (sender_id, at DESC);
ALTER TABLE fanout_attempt ENABLE ROW LEVEL SECURITY;
ALTER TABLE fanout_attempt FORCE ROW LEVEL SECURITY;
CREATE POLICY fanout_attempt_system ON fanout_attempt USING (app_bypass()) WITH CHECK (app_bypass());
