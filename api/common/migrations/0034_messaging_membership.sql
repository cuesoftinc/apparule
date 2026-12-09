-- Social set, block 0030-0039: who may write a conversation's member rows, and
-- what a member who left may still read (security review 1 and 2).
--
-- A member is an account whose row is active or requested; one who left or was
-- removed keeps only the conversation row and the messages sent up to left_at.
-- A member row is inserted by the account making the conversation (in the same
-- transaction) or by the group's active owner; role and state change only
-- under the owner or the bypass, except that a member may accept a request,
-- decline it, or leave. Every function reads membership with the policy lifted
-- for one query, as app_conversation_member always did.
SET LOCAL lock_timeout = '10s';

CREATE OR REPLACE FUNCTION app_conversation_member(conv uuid) RETURNS boolean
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
    SELECT 1 FROM conversation_member m WHERE m.conversation_id = conv AND m.account_id = app_account()
      AND m.state IN ('active', 'requested'))
    INTO hit;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN hit;
END $$;

-- A member of any state: the conversation row stays readable to someone who left.
CREATE FUNCTION app_conversation_any_member(conv uuid) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  hit  boolean;
BEGIN
  IF app_bypass() THEN
    RETURN true;
  END IF;
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT EXISTS (SELECT 1 FROM conversation_member m WHERE m.conversation_id = conv AND m.account_id = app_account())
    INTO hit;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN hit;
END $$;

-- The caller's state in the conversation, or null.
CREATE FUNCTION app_conversation_state(conv uuid) RETURNS text
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  st   text;
BEGIN
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT m.state INTO st FROM conversation_member m WHERE m.conversation_id = conv AND m.account_id = app_account();
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN st;
END $$;

-- True for the active owner of a group: the only account that may add or
-- remove members and change roles.
CREATE FUNCTION app_conversation_owner(conv uuid) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  hit  boolean;
BEGIN
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT EXISTS (
    SELECT 1 FROM conversation_member m JOIN conversation c ON c.id = m.conversation_id
    WHERE m.conversation_id = conv AND m.account_id = app_account() AND m.role = 'owner' AND m.state = 'active' AND c.kind = 'group')
    INTO hit;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN hit;
END $$;

-- Whether a message of this age is readable: always to a member, and to one
-- who left only up to the moment they left.
CREATE FUNCTION app_message_readable(conv uuid, at timestamptz) RETURNS boolean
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
  IF m.state IN ('active', 'requested') THEN
    RETURN true;
  END IF;
  RETURN m.state IN ('left', 'removed') AND m.left_at IS NOT NULL AND at <= m.left_at;
END $$;

DROP POLICY conversation_member ON conversation;
CREATE POLICY conversation_member_read ON conversation FOR SELECT
  USING (app_conversation_any_member(id) OR created_by = app_account());
CREATE POLICY conversation_member_insert ON conversation FOR INSERT
  WITH CHECK (app_bypass() OR created_by = app_account());
CREATE POLICY conversation_member_update ON conversation FOR UPDATE
  USING (app_conversation_any_member(id) OR created_by = app_account())
  WITH CHECK (app_bypass() OR app_conversation_member(id) OR (created_by = app_account() AND created_at = now()));
CREATE POLICY conversation_member_delete ON conversation FOR DELETE USING (app_bypass());

DROP POLICY conversation_member_peers ON conversation_member;
CREATE POLICY conversation_member_peers_read ON conversation_member FOR SELECT
  USING (account_id = app_account() OR app_conversation_member(conversation_id));
CREATE POLICY conversation_member_peers_insert ON conversation_member FOR INSERT
  WITH CHECK (app_bypass() OR app_conversation_owner(conversation_id)
              OR EXISTS (SELECT 1 FROM conversation c WHERE c.id = conversation_id AND c.created_by = app_account() AND c.created_at = now()));
CREATE POLICY conversation_member_peers_update ON conversation_member FOR UPDATE
  USING (app_bypass() OR account_id = app_account() OR app_conversation_owner(conversation_id))
  WITH CHECK (app_bypass() OR account_id = app_account() OR app_conversation_owner(conversation_id));
CREATE POLICY conversation_member_peers_delete ON conversation_member FOR DELETE USING (app_bypass());

CREATE FUNCTION conversation_member_guard() RETURNS trigger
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
  is_owner := app_conversation_owner(NEW.conversation_id);
  IF NEW.account_id <> app_account() THEN
    -- Someone else's row: only the group's owner, and never their mute or read marker.
    IF NOT is_owner OR NEW.muted_until IS DISTINCT FROM OLD.muted_until THEN
      RAISE EXCEPTION 'only the group owner changes another member' USING ERRCODE = '42501';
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
CREATE TRIGGER conversation_member_guard BEFORE UPDATE ON conversation_member
  FOR EACH ROW EXECUTE FUNCTION conversation_member_guard();

DROP POLICY message_member ON message;
CREATE POLICY message_member_read ON message FOR SELECT USING (app_message_readable(conversation_id, created_at));
CREATE POLICY message_member_insert ON message FOR INSERT
  WITH CHECK (app_bypass() OR (sender_id = app_account() AND app_conversation_state(conversation_id) = 'active'));
CREATE POLICY message_member_update ON message FOR UPDATE
  USING (app_message_readable(conversation_id, created_at))
  WITH CHECK (app_bypass() OR (sender_id = app_account() AND app_conversation_state(conversation_id) = 'active'));
CREATE POLICY message_member_delete ON message FOR DELETE USING (app_bypass());
