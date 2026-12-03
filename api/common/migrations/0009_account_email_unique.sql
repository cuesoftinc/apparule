-- An account email is a mailbox someone proved, or nothing: Sign in with Apple
-- keeps no address unless Apple vouches for a real (non-relay) one, and one
-- address names at most one account. A duplicate made before the index keeps
-- its address on the oldest account; the newer accounts move theirs to
-- account_email_conflict for review instead of losing it.
ALTER TABLE account ALTER COLUMN email DROP NOT NULL;

UPDATE account SET email = NULL
WHERE apple_sub IS NOT NULL AND lower(email) LIKE '%@privaterelay.appleid.com';

CREATE TABLE account_email_conflict (
  account_id uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  email      text NOT NULL,
  kept_by    uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO account_email_conflict (account_id, email, kept_by)
SELECT a.id, a.email, k.id
FROM account a
CROSS JOIN LATERAL (
  SELECT b.id FROM account b WHERE lower(b.email) = lower(a.email) ORDER BY b.created_at, b.id LIMIT 1
) k
WHERE a.email IS NOT NULL AND k.id <> a.id;
UPDATE account SET email = NULL WHERE id IN (SELECT account_id FROM account_email_conflict);
ALTER TABLE account_email_conflict ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_email_conflict FORCE ROW LEVEL SECURITY;
CREATE POLICY account_email_conflict_system ON account_email_conflict USING (app_bypass()) WITH CHECK (app_bypass());

CREATE UNIQUE INDEX account_email_lower ON account (lower(email));
ALTER TABLE account ADD CONSTRAINT account_has_identity
  CHECK (google_sub IS NOT NULL OR apple_sub IS NOT NULL OR email IS NOT NULL);
