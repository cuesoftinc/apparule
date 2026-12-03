-- Wrong email-code guesses are counted per address and per source across all
-- codes, so a lockout bounds guessing however many codes are asked for. A new
-- request no longer ends the earlier codes, so the per-code attempt count goes.
CREATE TABLE email_login_failure (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email       text NOT NULL,
  source_hash text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX email_login_failure_email ON email_login_failure (email, created_at DESC);
CREATE INDEX email_login_failure_source ON email_login_failure (source_hash, created_at DESC);
CREATE INDEX email_login_failure_created ON email_login_failure (created_at);
ALTER TABLE email_login_failure ENABLE ROW LEVEL SECURITY;
ALTER TABLE email_login_failure FORCE ROW LEVEL SECURITY;
CREATE POLICY email_login_failure_system ON email_login_failure USING (app_bypass()) WITH CHECK (app_bypass());

ALTER TABLE email_login_code DROP COLUMN attempts;
