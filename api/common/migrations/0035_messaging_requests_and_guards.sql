-- Social set, block 0030-0039: who added a member and when their request began,
-- and the row guards that keep a member's raw writes to their own rows (security
-- review round 2).
--
-- request_started_at is set the first time an account is put in Requests in a
-- conversation and never moves, so removing and re-adding a stranger does not
-- give the sender a fresh free message. added_by names the account that put the
-- member in; a declined group request mutes that account.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE conversation_member
  ADD COLUMN added_by uuid REFERENCES account (id) ON DELETE SET NULL,
  ADD COLUMN request_started_at timestamptz;

UPDATE conversation_member m SET added_by = c.created_by
  FROM conversation c WHERE c.id = m.conversation_id AND m.account_id <> c.created_by;
UPDATE conversation_member SET request_started_at = joined_at WHERE state = 'requested';

-- A message of this id and time exists in this conversation (read with the policy lifted).
CREATE FUNCTION app_message_posted(conv uuid, msg uuid, at timestamptz) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  hit  boolean;
BEGIN
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT EXISTS (SELECT 1 FROM message x WHERE x.id = msg AND x.conversation_id = conv AND x.created_at = at) INTO hit;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN hit;
END $$;

-- A member writes a conversation's last message to one of its own messages and
-- nothing else; only the group's owner renames it; its identity never changes.
CREATE FUNCTION conversation_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF app_bypass() THEN
    RETURN NEW;
  END IF;
  IF NEW.id <> OLD.id OR NEW.kind <> OLD.kind OR NEW.created_by IS DISTINCT FROM OLD.created_by
     OR NEW.direct_key IS DISTINCT FROM OLD.direct_key OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'a conversation''s identity cannot change' USING ERRCODE = '42501';
  END IF;
  IF NEW.title IS DISTINCT FROM OLD.title AND NOT app_conversation_owner(NEW.id) THEN
    RAISE EXCEPTION 'only the group owner renames it' USING ERRCODE = '42501';
  END IF;
  IF NEW.last_message_id IS DISTINCT FROM OLD.last_message_id OR NEW.last_message_at IS DISTINCT FROM OLD.last_message_at THEN
    IF NEW.last_message_id IS NULL OR NOT app_message_posted(NEW.id, NEW.last_message_id, NEW.last_message_at) THEN
      RAISE EXCEPTION 'the last message must be one of the conversation''s own' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER conversation_guard BEFORE UPDATE ON conversation
  FOR EACH ROW EXECUTE FUNCTION conversation_guard();

-- A member reads from the moment they joined, and one who left only up to the
-- moment they left: 0034 let a member read the whole conversation by raw SQL.
CREATE OR REPLACE FUNCTION app_message_readable(conv uuid, at timestamptz) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  m    conversation_member;
BEGIN
  IF app_bypass() THEN
    RETURN true;
  END IF;
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT * INTO m FROM conversation_member x WHERE x.conversation_id = conv AND x.account_id = app_account();
  PERFORM set_config('app.bypass_rls', prev, true);
  IF at < m.joined_at THEN
    RETURN false;
  END IF;
  IF m.state IN ('active', 'requested') THEN
    RETURN true;
  END IF;
  RETURN m.state IN ('left', 'removed') AND m.left_at IS NOT NULL AND at <= m.left_at;
END $$;

-- A member's own messages only: 0034 let a member rewrite anyone's message they could read.
DROP POLICY message_member_update ON message;
CREATE POLICY message_member_update ON message FOR UPDATE
  USING (app_bypass() OR (sender_id = app_account() AND app_message_readable(conversation_id, created_at)))
  WITH CHECK (app_bypass() OR (sender_id = app_account() AND app_conversation_state(conversation_id) = 'active'));

CREATE OR REPLACE FUNCTION conversation_member_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  is_owner boolean;
BEGIN
  IF app_bypass() THEN
    RETURN NEW;
  END IF;
  IF NEW.conversation_id <> OLD.conversation_id OR NEW.account_id <> OLD.account_id THEN
    RAISE EXCEPTION 'a member row cannot move' USING ERRCODE = '42501';
  END IF;
  -- Set once, by the owner putting the account in Requests; never moved or cleared.
  IF NEW.request_started_at IS DISTINCT FROM OLD.request_started_at
     AND NOT (OLD.request_started_at IS NULL AND NEW.request_started_at = now() AND NEW.state = 'requested'
              AND NEW.account_id <> app_account()) THEN
    RAISE EXCEPTION 'request_started_at is not a member''s to change' USING ERRCODE = '42501';
  END IF;
  IF NEW.added_by IS DISTINCT FROM OLD.added_by
     AND (NEW.account_id = app_account() OR NEW.added_by IS DISTINCT FROM app_account()) THEN
    RAISE EXCEPTION 'added_by is not a member''s to change' USING ERRCODE = '42501';
  END IF;
  is_owner := app_conversation_owner(NEW.conversation_id);
  IF NEW.account_id <> app_account() THEN
    -- Someone else's row: only the group's owner, never their mute or read marker,
    -- and the owner puts a member back or out as of now, never at another time.
    IF NOT is_owner OR NEW.muted_until IS DISTINCT FROM OLD.muted_until
       OR (NEW.last_read_message_id IS DISTINCT FROM OLD.last_read_message_id AND NEW.last_read_message_id IS NOT NULL) THEN
      RAISE EXCEPTION 'only the group owner changes another member' USING ERRCODE = '42501';
    END IF;
    IF (NEW.joined_at IS DISTINCT FROM OLD.joined_at AND NEW.joined_at <> now())
       OR (NEW.left_at IS DISTINCT FROM OLD.left_at AND NEW.left_at IS NOT NULL AND NEW.left_at <> now()) THEN
      RAISE EXCEPTION 'a join or a leave is recorded as now' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.role IS DISTINCT FROM OLD.role AND NOT is_owner THEN
    RAISE EXCEPTION 'only the group owner changes a role' USING ERRCODE = '42501';
  END IF;
  IF NEW.joined_at IS DISTINCT FROM OLD.joined_at THEN
    RAISE EXCEPTION 'joined_at is not the member''s to change' USING ERRCODE = '42501';
  END IF;
  IF NEW.state IS DISTINCT FROM OLD.state THEN
    -- A member accepts a request, declines it, or leaves; coming back is the owner's or the service's.
    IF NOT ((OLD.state = 'requested' AND NEW.state IN ('active', 'left')) OR (OLD.state = 'active' AND NEW.state = 'left')) THEN
      RAISE EXCEPTION 'that state change is not the member''s' USING ERRCODE = '42501';
    END IF;
    IF NEW.state = 'left' AND NEW.left_at IS DISTINCT FROM now() THEN
      RAISE EXCEPTION 'leaving is recorded as now' USING ERRCODE = '42501';
    END IF;
    IF NEW.state = 'active' AND NEW.left_at IS NOT NULL THEN
      RAISE EXCEPTION 'left_at is not the member''s to change' USING ERRCODE = '42501';
    END IF;
  ELSIF NEW.left_at IS DISTINCT FROM OLD.left_at THEN
    RAISE EXCEPTION 'left_at is not the member''s to change' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

-- An owner inserts a member as of now; the creator's own rows are made in the creating transaction.
DROP POLICY conversation_member_peers_insert ON conversation_member;
CREATE POLICY conversation_member_peers_insert ON conversation_member FOR INSERT
  WITH CHECK (app_bypass() OR ((app_conversation_owner(conversation_id)
              OR EXISTS (SELECT 1 FROM conversation c WHERE c.id = conversation_id AND c.created_by = app_account() AND c.created_at = now()))
              AND joined_at = now() AND left_at IS NULL AND last_read_message_id IS NULL));
