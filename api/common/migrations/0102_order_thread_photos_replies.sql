-- An order thread message carries up to ten photos, in order, and can reply to an earlier message of the thread; thread_message.media_id stays the first photo.
SET LOCAL lock_timeout = '10s';

ALTER TABLE thread_message DROP CONSTRAINT thread_message_body_check;
ALTER TABLE thread_message ADD CONSTRAINT thread_message_body_check CHECK (char_length(body) <= 1000);
ALTER TABLE thread_message ADD COLUMN reply_to_id uuid REFERENCES thread_message (id) ON DELETE SET NULL;

CREATE TABLE thread_message_attachment (
  message_id  uuid NOT NULL REFERENCES thread_message (id) ON DELETE CASCADE,
  media_id    uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
  position    smallint NOT NULL CHECK (position BETWEEN 0 AND 9),
  PRIMARY KEY (message_id, position),
  UNIQUE (media_id)
);

INSERT INTO thread_message_attachment (message_id, media_id, position)
SELECT id, media_id, 0 FROM thread_message WHERE media_id IS NOT NULL;

-- The two parties of the order see its photos, through the message's own policy.
ALTER TABLE thread_message_attachment ENABLE ROW LEVEL SECURITY;
ALTER TABLE thread_message_attachment FORCE ROW LEVEL SECURITY;
CREATE POLICY thread_message_attachment_party ON thread_message_attachment FOR SELECT
  USING (EXISTS (SELECT 1 FROM thread_message t WHERE t.id = message_id));
CREATE POLICY thread_message_attachment_author ON thread_message_attachment FOR INSERT
  WITH CHECK (app_bypass() OR EXISTS (SELECT 1 FROM thread_message t WHERE t.id = message_id AND t.author_account_id = app_account()));
CREATE POLICY thread_message_attachment_erase ON thread_message_attachment FOR DELETE
  USING (app_bypass() OR EXISTS (SELECT 1 FROM thread_message t WHERE t.id = message_id AND t.author_account_id = app_account()));
