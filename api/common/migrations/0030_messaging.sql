-- Social set, block 0030-0039: direct and group messages (data-model.md §7.3,
-- D71). Order threads keep their own tables (thread_message) and are never
-- copied: the Inbox is a read-time union.
--
-- A member reads a conversation and its messages. Membership is read through
-- app_conversation_member(), which lifts the policy for one query so
-- conversation_member's own policy can let a member see the other members
-- without recursing; the flag is restored before the function returns.
SET LOCAL lock_timeout = '10s';

CREATE FUNCTION app_conversation_member(conv uuid) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  hit  boolean;
BEGIN
  IF app_bypass() THEN
    RETURN true;
  END IF;
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT EXISTS (
    SELECT 1 FROM conversation_member m WHERE m.conversation_id = conv AND m.account_id = app_account())
    INTO hit;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN hit;
END $$;

CREATE TABLE conversation (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind             text NOT NULL CHECK (kind IN ('direct', 'group')),
  title            text CHECK (char_length(title) BETWEEN 1 AND 60),
  created_by       uuid REFERENCES account (id) ON DELETE SET NULL,
  -- The two account ids sorted and joined: a direct conversation is unique by pair.
  direct_key       text UNIQUE,
  last_message_id  uuid,
  last_message_at  timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind = 'direct') = (direct_key IS NOT NULL)),
  CHECK (kind = 'group' OR title IS NULL)
);
CREATE TABLE conversation_member (
  conversation_id        uuid NOT NULL REFERENCES conversation (id) ON DELETE CASCADE,
  account_id             uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  role                   text NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'member')),
  -- requested is the recipient's Requests folder (D71).
  state                  text NOT NULL DEFAULT 'active' CHECK (state IN ('active', 'requested', 'left', 'removed')),
  muted_until            timestamptz,
  last_read_message_id   uuid,
  joined_at              timestamptz NOT NULL DEFAULT now(),
  left_at                timestamptz,
  PRIMARY KEY (conversation_id, account_id)
);
-- Inbox: my conversations by folder, newest first.
CREATE INDEX conversation_member_inbox ON conversation_member (account_id, state);
CREATE INDEX conversation_last ON conversation (last_message_at DESC NULLS LAST);

CREATE TABLE message (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id  uuid NOT NULL REFERENCES conversation (id) ON DELETE CASCADE,
  -- Null for a system line, and for a deleted account's message (tombstoned first, data-model.md §7.3).
  sender_id        uuid REFERENCES account (id) ON DELETE SET NULL,
  kind             text NOT NULL CHECK (kind IN
                   ('text', 'image', 'shared_post', 'shared_reel', 'shared_story', 'story_reply', 'system')),
  body             text CHECK (char_length(body) BETWEEN 1 AND 1000),
  media_id         uuid REFERENCES media (id) ON DELETE SET NULL,
  shared_ref       jsonb CHECK (shared_ref IS NULL OR shared_ref->>'type' IN ('post', 'reel', 'story')),
  reply_to_id      uuid REFERENCES message (id) ON DELETE SET NULL,
  -- A story's quick reaction (a story_reply with no text); the six names are a dated default.
  reaction         text CHECK (reaction IN ('love', 'fire', 'clap', 'laugh', 'wow', 'sad')),
  -- The client's Idempotency-Key: the same key returns the same message.
  client_key       text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  -- A tombstone: body and media erased, the row stays so replies and read markers keep their place.
  deleted_at       timestamptz,
  CHECK (deleted_at IS NULL OR (body IS NULL AND media_id IS NULL AND reaction IS NULL)),
  CHECK (deleted_at IS NOT NULL
         OR (kind = 'text' AND body IS NOT NULL)
         OR (kind = 'image' AND media_id IS NOT NULL)
         OR (kind IN ('shared_post', 'shared_reel', 'shared_story') AND shared_ref IS NOT NULL)
         OR (kind = 'story_reply' AND shared_ref IS NOT NULL AND (body IS NOT NULL OR reaction IS NOT NULL))
         OR (kind = 'system' AND body IS NOT NULL)),
  CHECK (kind <> 'system' OR sender_id IS NULL)
);
CREATE UNIQUE INDEX message_client_key ON message (sender_id, client_key) WHERE client_key IS NOT NULL;
CREATE INDEX message_conversation ON message (conversation_id, created_at DESC, id DESC);

ALTER TABLE conversation ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversation FORCE ROW LEVEL SECURITY;
CREATE POLICY conversation_member ON conversation
  USING (app_conversation_member(id) OR created_by = app_account())
  WITH CHECK (app_bypass() OR created_by = app_account());

ALTER TABLE conversation_member ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversation_member FORCE ROW LEVEL SECURITY;
CREATE POLICY conversation_member_peers ON conversation_member
  USING (account_id = app_account() OR app_conversation_member(conversation_id))
  WITH CHECK (account_id = app_account() OR app_conversation_member(conversation_id)
              OR EXISTS (SELECT 1 FROM conversation c WHERE c.id = conversation_id AND c.created_by = app_account()));

ALTER TABLE message ENABLE ROW LEVEL SECURITY;
ALTER TABLE message FORCE ROW LEVEL SECURITY;
CREATE POLICY message_member ON message
  USING (app_conversation_member(conversation_id))
  WITH CHECK (app_bypass() OR (sender_id = app_account() AND app_conversation_member(conversation_id)));
