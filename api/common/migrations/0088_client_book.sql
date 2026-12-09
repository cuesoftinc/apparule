-- Tailor client book (R21, R5, R38): a designer's clients are customer rows of
-- kind client in the designer's own workspace, so the workspace policy keeps
-- each book to its designer. An entry made from a client's own Apparule
-- account (origin shared) points at that account and goes when it does. A
-- share is the client's consent to let one designer read their newest saved
-- measurements; the client can revoke it.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE customer
  ADD COLUMN origin text NOT NULL DEFAULT 'manual' CHECK (origin IN ('manual', 'shared')),
  ADD COLUMN source_account_id uuid REFERENCES account (id) ON DELETE CASCADE,
  ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now(),
  ADD CONSTRAINT customer_shared_source CHECK ((origin = 'shared') = (source_account_id IS NOT NULL)),
  ADD CONSTRAINT customer_name_len CHECK (char_length(display_name) <= 80),
  ADD CONSTRAINT customer_contact_len CHECK (char_length(contact) <= 80),
  ADD CONSTRAINT customer_notes_len CHECK (char_length(notes) <= 2000);
CREATE INDEX customer_book ON customer (workspace_id, lower(display_name)) WHERE kind = 'client' AND deleted_at IS NULL;
CREATE UNIQUE INDEX customer_shared_once ON customer (workspace_id, source_account_id) WHERE source_account_id IS NOT NULL;

ALTER TABLE measurement_session ADD COLUMN IF NOT EXISTS input_weight_kg numeric(4, 1) CHECK (input_weight_kg BETWEEN 25 AND 300);

CREATE TABLE client_share (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id        uuid NOT NULL REFERENCES customer (id) ON DELETE CASCADE,
  designer_account_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  client_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  status             text NOT NULL CHECK (status IN ('pending', 'active', 'revoked', 'declined')),
  requested_by       text NOT NULL CHECK (requested_by IN ('designer', 'client')),
  consented_at       timestamptz,
  revoked_at         timestamptz,
  created_at         timestamptz NOT NULL DEFAULT now(),
  CHECK (designer_account_id <> client_account_id),
  UNIQUE (customer_id),
  UNIQUE (designer_account_id, client_account_id)
);
CREATE INDEX client_share_client ON client_share (client_account_id, created_at DESC);

ALTER TABLE client_share ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_share FORCE ROW LEVEL SECURITY;
CREATE POLICY client_share_parties ON client_share
  USING (app_account_visible(designer_account_id) OR app_account_visible(client_account_id))
  WITH CHECK (app_account_visible(designer_account_id) OR app_account_visible(client_account_id));
