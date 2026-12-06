-- Apple App Attest: a device key the server verified from an attestation. The
-- counter only rises, so an assertion replayed from an earlier call is refused.
-- Only the server reads this table.
CREATE TABLE app_attest_key (
  key_id       text PRIMARY KEY,
  public_key   bytea NOT NULL,
  counter      bigint NOT NULL DEFAULT 0 CHECK (counter >= 0 AND counter <= 4294967295),
  environment  text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX app_attest_key_last_used ON app_attest_key (last_used_at);
ALTER TABLE app_attest_key ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_attest_key FORCE ROW LEVEL SECURITY;
CREATE POLICY app_attest_key_system ON app_attest_key USING (app_bypass()) WITH CHECK (app_bypass());
