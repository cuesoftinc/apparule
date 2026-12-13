-- A chat message carries up to ten photos, in order; message.media_id stays the first.
SET LOCAL lock_timeout = '10s';

CREATE TABLE message_attachment (
  message_id  uuid NOT NULL REFERENCES message (id) ON DELETE CASCADE,
  media_id    uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
  position    smallint NOT NULL CHECK (position BETWEEN 0 AND 9),
  PRIMARY KEY (message_id, position),
  UNIQUE (media_id)
);

INSERT INTO message_attachment (message_id, media_id, position)
SELECT id, media_id, 0 FROM message WHERE media_id IS NOT NULL;

-- Members of the conversation see its attachments, through the message's own policy.
ALTER TABLE message_attachment ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_attachment FORCE ROW LEVEL SECURITY;
CREATE POLICY message_attachment_member ON message_attachment FOR SELECT
  USING (EXISTS (SELECT 1 FROM message m WHERE m.id = message_id));
CREATE POLICY message_attachment_sender ON message_attachment FOR INSERT
  WITH CHECK (app_bypass() OR EXISTS (
    SELECT 1 FROM message m WHERE m.id = message_id AND m.sender_id = app_account() AND app_conversation_member(m.conversation_id)));
CREATE POLICY message_attachment_erase ON message_attachment FOR DELETE
  USING (app_bypass() OR EXISTS (SELECT 1 FROM message m WHERE m.id = message_id AND m.sender_id = app_account()));
