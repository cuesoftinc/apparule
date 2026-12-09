-- A 13 to 17 account waits for a parent or guardian to approve it from an
-- emailed link (D72, flows/trust-safety.md §3). Until then it is held: it can
-- reach only its Parent Approval screen, and nothing of its own is shown to
-- anyone.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN parent_consent_state text
  CHECK (parent_consent_state IN ('pending', 'approved', 'declined'));

-- An account that declared 13 to 17 before the email existed has no approval yet.
UPDATE account SET parent_consent_state = 'pending' WHERE age_band = '13_17';

-- Held: 13 to 17 and not approved. Every query that hides a suspended account
-- hides a held one with it (repository.TestEveryVisibilityFilterHidesHeldAccounts).
ALTER TABLE account ADD COLUMN parent_held boolean NOT NULL
  GENERATED ALWAYS AS (coalesce(age_band = '13_17' AND parent_consent_state IS DISTINCT FROM 'approved', false)) STORED;

CREATE TABLE parent_consent_request (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  parent_email  text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  reminded_at   timestamptz,
  -- Set once the email was accepted for delivery; an unsent request decides nothing.
  sent_at       timestamptz,
  decided_at    timestamptz,
  decision      text CHECK (decision IN ('approved', 'declined', 'expired', 'replaced')),
  CHECK ((decision IS NULL) = (decided_at IS NULL))
);
CREATE INDEX parent_consent_request_account ON parent_consent_request (account_id, created_at DESC);
CREATE INDEX parent_consent_request_open ON parent_consent_request (expires_at) WHERE decided_at IS NULL;

ALTER TABLE parent_consent_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE parent_consent_request FORCE ROW LEVEL SECURITY;
CREATE POLICY parent_consent_request_owner ON parent_consent_request FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY parent_consent_request_system ON parent_consent_request USING (app_bypass()) WITH CHECK (app_bypass());
