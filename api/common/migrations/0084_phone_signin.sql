-- Phone sign-in: a number names an account, and a texted code proves it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN phone text CHECK (phone ~ '^\+[1-9][0-9]{7,14}$');
CREATE UNIQUE INDEX account_phone ON account (phone);
ALTER TABLE account DROP CONSTRAINT account_has_identity;
ALTER TABLE account ADD CONSTRAINT account_has_identity
  CHECK (google_sub IS NOT NULL OR apple_sub IS NOT NULL OR email IS NOT NULL OR phone IS NOT NULL);

CREATE TABLE phone_login_code (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone        text NOT NULL,
  code_hash    text NOT NULL,
  binding_hash text NOT NULL,
  source_hash  text NOT NULL,
  attempts     integer NOT NULL DEFAULT 0,
  expires_at   timestamptz NOT NULL,
  consumed_at  timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX phone_login_code_phone ON phone_login_code (phone, created_at DESC);
CREATE INDEX phone_login_code_source ON phone_login_code (source_hash, created_at DESC);
ALTER TABLE phone_login_code ENABLE ROW LEVEL SECURITY;
ALTER TABLE phone_login_code FORCE ROW LEVEL SECURITY;
CREATE POLICY phone_login_code_system ON phone_login_code USING (app_bypass()) WITH CHECK (app_bypass());
