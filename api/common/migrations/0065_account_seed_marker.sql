-- Marks the synthetic accounts the international seed writes (ruling C47, C76), so they can be listed and removed.
-- A marked account has no Google or Apple link and an address on the reserved .test domain, so nobody can sign in as it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN seed_set text;
ALTER TABLE account ADD CONSTRAINT account_seed_is_inert
  CHECK (seed_set IS NULL OR (google_sub IS NULL AND apple_sub IS NULL AND email IS NOT NULL AND lower(email) LIKE '%@apparule.test'));
CREATE INDEX account_seed_set ON account (seed_set) WHERE seed_set IS NOT NULL;
