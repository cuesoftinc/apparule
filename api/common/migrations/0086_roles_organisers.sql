-- Roles beyond designer: an event organiser (18 and over) and a model. An
-- organiser hosts events and live streams the way a designer does.
SET LOCAL lock_timeout = '10s';

CREATE TABLE account_role (
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  role        text NOT NULL CHECK (role IN ('organiser', 'model')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, role)
);
CREATE INDEX account_role_role ON account_role (role, created_at);
ALTER TABLE account_role ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_role FORCE ROW LEVEL SECURITY;
-- A role is public (it shows on a profile and in discovery); only its owner changes it.
CREATE POLICY account_role_read ON account_role FOR SELECT USING (true);
CREATE POLICY account_role_write ON account_role FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

-- An organiser-hosted event has an organiser and no designer host.
ALTER TABLE event ADD COLUMN organiser_id uuid REFERENCES account (id) ON DELETE SET NULL;
ALTER TABLE event ADD CONSTRAINT event_one_host CHECK (host_id IS NULL OR organiser_id IS NULL);
CREATE INDEX event_organiser ON event (organiser_id, starts_at DESC) WHERE organiser_id IS NOT NULL;

-- A live stream has a designer host or an organiser host, never both.
ALTER TABLE live_stream ALTER COLUMN host_id DROP NOT NULL;
ALTER TABLE live_stream ADD COLUMN organiser_id uuid REFERENCES account (id) ON DELETE CASCADE;
ALTER TABLE live_stream ADD CONSTRAINT live_one_host CHECK ((host_id IS NULL) <> (organiser_id IS NULL));
CREATE UNIQUE INDEX live_one_open_organiser ON live_stream (organiser_id) WHERE organiser_id IS NOT NULL AND status IN ('preparing', 'live');
CREATE INDEX live_organiser ON live_stream (organiser_id, created_at DESC) WHERE organiser_id IS NOT NULL;
