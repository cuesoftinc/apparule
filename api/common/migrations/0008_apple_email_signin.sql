-- Sign in with Apple and email one-time codes: an account may have no Google
-- subject, an Apple subject keys the Apple sign-in, the sealed Apple refresh
-- token is kept so deletion can revoke it, and one-time email codes are stored
-- only as keyed hashes. A code can be tried only with the binding of the client
-- that asked for it (also a keyed hash), so nobody else can guess it or use up
-- its attempts.
-- Not reversible by an older image: once an account without a Google subject
-- exists, an image from before this migration cannot read it (restore a
-- backup or ship a forward fix instead of rolling the image back).
ALTER TABLE account ALTER COLUMN google_sub DROP NOT NULL;
ALTER TABLE account ADD COLUMN apple_sub text UNIQUE;
ALTER TABLE account ADD COLUMN apple_refresh_ciphertext bytea;

CREATE TABLE email_login_code (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email        text NOT NULL,
  code_hash    text NOT NULL,
  binding_hash text NOT NULL,
  source_hash  text NOT NULL,
  attempts     integer NOT NULL DEFAULT 0,
  expires_at   timestamptz NOT NULL,
  consumed_at  timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX email_login_code_email ON email_login_code (email, created_at DESC);
CREATE INDEX email_login_code_source ON email_login_code (source_hash, created_at DESC);
CREATE INDEX email_login_code_created ON email_login_code (created_at);
ALTER TABLE email_login_code ENABLE ROW LEVEL SECURITY;
ALTER TABLE email_login_code FORCE ROW LEVEL SECURITY;
CREATE POLICY email_login_code_system ON email_login_code USING (app_bypass()) WITH CHECK (app_bypass());
