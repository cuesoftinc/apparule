-- A consumer keeps a message it gave up on, and the outbox parks a row that
-- can never be sent, instead of dropping either. Retention clears both.
CREATE TABLE dead_message (
  id          bigserial PRIMARY KEY,
  topic       text NOT NULL,
  event       text NOT NULL DEFAULT '',
  request_id  text NOT NULL DEFAULT '',
  data        jsonb,
  envelope    bytea,
  cause       text NOT NULL,
  attempts    integer NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX dead_message_created ON dead_message (created_at);
ALTER TABLE dead_message ENABLE ROW LEVEL SECURITY;
ALTER TABLE dead_message FORCE ROW LEVEL SECURITY;
CREATE POLICY dead_message_system ON dead_message USING (app_bypass()) WITH CHECK (app_bypass());

ALTER TABLE outbox ADD COLUMN dead_at timestamptz, ADD COLUMN dead_cause text;
