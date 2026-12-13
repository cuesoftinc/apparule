-- Log Out ends only the device's own session (a token id), not every session
-- of the account; the account's session epoch still ends them all.
SET LOCAL lock_timeout = '10s';

CREATE TABLE revoked_session (
  jti        text PRIMARY KEY,
  expires_at timestamptz NOT NULL
);
CREATE INDEX revoked_session_expires_at ON revoked_session (expires_at);
ALTER TABLE revoked_session ENABLE ROW LEVEL SECURITY;
ALTER TABLE revoked_session FORCE ROW LEVEL SECURITY;
CREATE POLICY revoked_session_system ON revoked_session USING (app_bypass()) WITH CHECK (app_bypass());
