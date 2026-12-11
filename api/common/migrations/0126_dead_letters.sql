-- A consumer keeps what identifies a message it gave up on, and the outbox
-- parks a row that can never be sent with its payload scrubbed, instead of
-- dropping either. Neither holds a payload, so account deletion has nothing
-- to purge; retention clears both after 30 days.
CREATE TABLE dead_message (
  id          bigserial PRIMARY KEY,
  topic       text NOT NULL,
  event       text NOT NULL DEFAULT '',
  request_id  text NOT NULL DEFAULT '',
  envelope    jsonb,
  cause       text NOT NULL,
  attempts    integer NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX dead_message_created ON dead_message (created_at);
ALTER TABLE dead_message ENABLE ROW LEVEL SECURITY;
ALTER TABLE dead_message FORCE ROW LEVEL SECURITY;
CREATE POLICY dead_message_system ON dead_message USING (app_bypass()) WITH CHECK (app_bypass());

ALTER TABLE outbox ADD COLUMN dead_at timestamptz, ADD COLUMN dead_cause text;
