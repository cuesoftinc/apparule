-- Social set, block 0030-0039: one emoji reaction per member on a message (Message Actions).
CREATE TABLE message_reaction (
  message_id       uuid NOT NULL REFERENCES message (id) ON DELETE CASCADE,
  account_id       uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  conversation_id  uuid NOT NULL REFERENCES conversation (id) ON DELETE CASCADE,
  emoji            text NOT NULL CHECK (char_length(emoji) BETWEEN 1 AND 16),
  created_at       timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (message_id, account_id)
);
CREATE INDEX message_reaction_conversation ON message_reaction (conversation_id);

ALTER TABLE message_reaction ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_reaction FORCE ROW LEVEL SECURITY;
CREATE POLICY message_reaction_member ON message_reaction
  USING (app_conversation_member(conversation_id))
  WITH CHECK (app_bypass() OR (account_id = app_account() AND app_conversation_member(conversation_id)));
