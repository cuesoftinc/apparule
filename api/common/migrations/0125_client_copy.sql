-- Tailor client book: send a client their copy (R21). A copy is one email or
-- text to the contact on the client's entry, with a signed link that shows the
-- client's measurements for 14 days without an account. The designer confirms
-- the client agreed to receive it (consent_confirmed_at); the recipient is kept
-- only as a keyed hash, which the per-address limit and the opt-out list read.
-- A person who opts out stops every designer's copies to that address.
SET LOCAL lock_timeout = '10s';

CREATE TABLE client_copy (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id          uuid NOT NULL REFERENCES customer (id) ON DELETE CASCADE,
  designer_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  channel              text NOT NULL CHECK (channel IN ('email', 'sms')),
  recipient_hash       text NOT NULL,
  -- The values the copy was sent with: [{name, value_cm}], and when the newest was taken.
  measurements         jsonb NOT NULL,
  measured_at          timestamptz,
  consent_confirmed_at timestamptz NOT NULL,
  created_at           timestamptz NOT NULL DEFAULT now(),
  expires_at           timestamptz NOT NULL,
  -- Set once the provider accepted the message; an unsent copy opens nothing.
  sent_at              timestamptz,
  opened_at            timestamptz,
  revoked_at           timestamptz,
  CHECK (expires_at > created_at)
);
CREATE INDEX client_copy_customer ON client_copy (customer_id, created_at DESC);
CREATE INDEX client_copy_designer ON client_copy (designer_account_id, created_at DESC);
CREATE INDEX client_copy_recipient ON client_copy (recipient_hash, created_at DESC);

ALTER TABLE client_copy ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_copy FORCE ROW LEVEL SECURITY;
CREATE POLICY client_copy_designer ON client_copy
  USING (app_account_visible(designer_account_id)) WITH CHECK (app_account_visible(designer_account_id));
CREATE POLICY client_copy_system ON client_copy USING (app_bypass()) WITH CHECK (app_bypass());

CREATE TABLE client_copy_optout (
  recipient_hash text PRIMARY KEY,
  created_at     timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE client_copy_optout ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_copy_optout FORCE ROW LEVEL SECURITY;
CREATE POLICY client_copy_optout_system ON client_copy_optout USING (app_bypass()) WITH CHECK (app_bypass());
