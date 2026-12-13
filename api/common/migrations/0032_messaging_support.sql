-- Social set, block 0030-0039: what the messaging handlers read and write on
-- top of 0030 and 0031 (docs/social-contract.md): per-account counters for the
-- rate limits, one message per upload, the conversation an attachment batch
-- was reserved for, and the realtime tickets issued.
SET LOCAL lock_timeout = '10s';

CREATE INDEX message_sender_recent ON message (sender_id, created_at DESC) WHERE sender_id IS NOT NULL;
CREATE INDEX conversation_creator ON conversation (created_by, created_at DESC) WHERE created_by IS NOT NULL;
-- An uploaded image belongs to at most one message.
CREATE UNIQUE INDEX message_media_once ON message (media_id) WHERE media_id IS NOT NULL;

-- POST /conversations/{id}/attachments/tickets reserves a batch for one conversation.
CREATE TABLE conversation_attachment (
  batch_id         uuid PRIMARY KEY REFERENCES media_batch (id) ON DELETE CASCADE,
  conversation_id  uuid NOT NULL REFERENCES conversation (id) ON DELETE CASCADE,
  account_id       uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at       timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE conversation_attachment ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversation_attachment FORCE ROW LEVEL SECURITY;
CREATE POLICY conversation_attachment_owner ON conversation_attachment
  USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

-- Single-use WebSocket tickets (60 s); issuing is limited to 10 a minute.
CREATE TABLE ws_ticket (
  jti         uuid PRIMARY KEY,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL
);
CREATE INDEX ws_ticket_account ON ws_ticket (account_id, created_at DESC);
ALTER TABLE ws_ticket ENABLE ROW LEVEL SECURITY;
ALTER TABLE ws_ticket FORCE ROW LEVEL SECURITY;
CREATE POLICY ws_ticket_owner ON ws_ticket USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
