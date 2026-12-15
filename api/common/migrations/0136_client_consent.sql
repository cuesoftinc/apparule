-- A shop customer with no Apparule account agrees, or declines, from an emailed
-- or texted link (#404, #406; flows/designer.md section 7). One row is one ask:
-- the link's token is the id and expiry signed with the server secret, so none
-- is stored. The answer keeps its time, the version of the text the customer
-- saw, the measures that text listed and who answered (the customer, or a
-- parent or guardian for 13 to 17). The contact is kept only as a keyed hash,
-- which the per-address limit reads.
SET LOCAL lock_timeout = '10s';

CREATE TABLE client_consent (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- The record outlives the entry: deleting a client sets this to null, so the send limits and the cooling-off, which
  -- also read the designer and the recipient, cannot be reset by deleting and re-creating the entry. A row with no
  -- entry opens no link.
  customer_id          uuid REFERENCES customer (id) ON DELETE SET NULL,
  designer_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  -- The designer's workspace, so the gap and the cooling-off hold for every member who asks.
  workspace_id         uuid NOT NULL REFERENCES workspace (id) ON DELETE CASCADE,
  channel              text NOT NULL CHECK (channel IN ('email', 'sms')),
  recipient_hash       text NOT NULL,
  -- The same recipient as the copy links keep it (client_copy.recipient_hash), so a withdrawal can end the copies sent there.
  copy_hash            text NOT NULL,
  -- The measure names the page listed, as the designer asked for them.
  measures             jsonb NOT NULL,
  created_at           timestamptz NOT NULL DEFAULT now(),
  expires_at           timestamptz NOT NULL,
  -- Set once the provider accepted the message; an unsent ask opens nothing.
  sent_at              timestamptz,
  opened_at            timestamptz,
  decision             text CHECK (decision IN ('granted', 'declined', 'replaced', 'cancelled')),
  decided_at           timestamptz,
  -- Of a granted or declined answer: the version of the text shown, the age the
  -- answerer gave and who answered. under_13 can only decline.
  text_version         text,
  age_band             text CHECK (age_band IN ('18_plus', '13_17', 'under_13')),
  answered_by          text CHECK (answered_by IN ('self', 'parent')),
  revoked_at           timestamptz,
  -- Set on a granted answer once a later agreement for the same entry was given: it is kept for history, no longer
  -- stands, and a withdrawal from its link deletes nothing.
  superseded_at        timestamptz,
  -- A standing agreement held for staff review because a withdrawal showed a conflict (flows/designer.md section 7):
  -- while suspended and unresolved it counts as no consent. Staff resolve it: upheld restores it, voided revokes it
  -- (revoked_at) and erases what it covers.
  suspended_at         timestamptz,
  suspension_outcome   text CHECK (suspension_outcome IN ('upheld', 'voided')),
  suspension_resolved_at timestamptz,
  CHECK (expires_at > created_at),
  CHECK ((decision IS NULL) = (decided_at IS NULL)),
  CHECK (revoked_at IS NULL OR decision = 'granted'),
  CHECK (superseded_at IS NULL OR decision = 'granted'),
  CHECK (suspended_at IS NULL OR decision = 'granted'),
  CHECK ((suspension_outcome IS NULL) = (suspension_resolved_at IS NULL)),
  CHECK (decision NOT IN ('granted', 'declined') OR (text_version IS NOT NULL AND age_band IS NOT NULL AND answered_by IS NOT NULL)),
  CHECK (decision IS DISTINCT FROM 'granted' OR age_band <> 'under_13'),
  CHECK (age_band IS DISTINCT FROM '13_17' OR answered_by = 'parent')
);
CREATE INDEX client_consent_customer ON client_consent (customer_id, created_at DESC);
CREATE INDEX client_consent_designer ON client_consent (designer_account_id, created_at DESC);
CREATE INDEX client_consent_recipient ON client_consent (recipient_hash, created_at DESC);
CREATE INDEX client_consent_designer_recipient ON client_consent (designer_account_id, recipient_hash, created_at DESC);
CREATE INDEX client_consent_workspace_recipient ON client_consent (workspace_id, recipient_hash, created_at DESC);

ALTER TABLE client_consent ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_consent FORCE ROW LEVEL SECURITY;
CREATE POLICY client_consent_designer ON client_consent
  USING (app_account_visible(designer_account_id)) WITH CHECK (app_account_visible(designer_account_id));
CREATE POLICY client_consent_system ON client_consent USING (app_bypass()) WITH CHECK (app_bypass());
