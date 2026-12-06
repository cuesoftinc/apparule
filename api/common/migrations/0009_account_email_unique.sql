-- An account email is a mailbox someone proved, or nothing: Sign in with Apple
-- keeps no address unless Apple vouches for a real (non-relay) one, and one
-- address names at most one account.
--
-- Rows made before this migration are resolved without losing an address:
--  * An Apple-only account (no Google subject) may hold an address nobody ever
--    proved, and nothing records which; every such address is parked in
--    account_email_conflict ('unproven_apple') and cleared from the account. A
--    used email code for the address proves nothing here: it records that the
--    mailbox's owner signed in, not into which account, and one who signed into
--    an Apple account made with their address would make it look proven.
--  * Of the accounts left sharing an address, the one that proved the mailbox
--    keeps it: a Google subject first, then the oldest (the Apple-only accounts
--    are gone by now, so the rest are email-code accounts). The others park
--    theirs ('duplicate') and lose it; one with no other way in gets a
--    deleted+<id>@invalid placeholder, as a purged account does.
-- Not reversible by an older image: once an account without an email exists, an
-- image from before this migration cannot read it (restore a backup or ship a
-- forward fix instead of rolling the image back).
ALTER TABLE account ALTER COLUMN email DROP NOT NULL;

CREATE TABLE account_email_conflict (
  account_id uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  email      text NOT NULL,
  reason     text NOT NULL CHECK (reason IN ('duplicate', 'unproven_apple')),
  kept_by    uuid REFERENCES account (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO account_email_conflict (account_id, email, reason)
SELECT id, email, 'unproven_apple' FROM account
WHERE apple_sub IS NOT NULL AND google_sub IS NULL AND email IS NOT NULL;
UPDATE account SET email = NULL WHERE id IN (SELECT account_id FROM account_email_conflict);

INSERT INTO account_email_conflict (account_id, email, reason, kept_by)
SELECT id, email, 'duplicate', keeper FROM (
  SELECT id, email,
         row_number() OVER w AS rn,
         first_value(id) OVER w AS keeper
  FROM account WHERE email IS NOT NULL
  WINDOW w AS (PARTITION BY lower(email) ORDER BY (google_sub IS NULL), created_at, id
               ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
) ranked WHERE rn > 1;
UPDATE account a SET email = CASE WHEN a.google_sub IS NULL AND a.apple_sub IS NULL
                                  THEN 'deleted+' || a.id || '@invalid' END
WHERE a.id IN (SELECT account_id FROM account_email_conflict WHERE reason = 'duplicate');

-- Row-level security comes on after the rows above are written.
ALTER TABLE account_email_conflict ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_email_conflict FORCE ROW LEVEL SECURITY;
CREATE POLICY account_email_conflict_system ON account_email_conflict USING (app_bypass()) WITH CHECK (app_bypass());

CREATE UNIQUE INDEX account_email_lower ON account (lower(email));
ALTER TABLE account ADD CONSTRAINT account_has_identity
  CHECK (google_sub IS NOT NULL OR apple_sub IS NOT NULL OR email IS NOT NULL);
