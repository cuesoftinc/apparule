-- Wrong email-code guesses are bounded where they cannot be aimed at one
-- person: each wrong guess counts against every live code it was tried on (the
-- code is spent at its attempt cap), and against its source and overall, so a
-- source or a flood is refused for an hour. There is no per-address lockout: a
-- caller who types the right code from a source with room left always gets in.
CREATE TABLE email_login_failure (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_hash text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX email_login_failure_source ON email_login_failure (source_hash, created_at DESC);
CREATE INDEX email_login_failure_created ON email_login_failure (created_at);
ALTER TABLE email_login_failure ENABLE ROW LEVEL SECURITY;
ALTER TABLE email_login_failure FORCE ROW LEVEL SECURITY;
CREATE POLICY email_login_failure_system ON email_login_failure USING (app_bypass()) WITH CHECK (app_bypass());
