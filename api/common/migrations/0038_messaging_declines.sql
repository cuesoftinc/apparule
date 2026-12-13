-- Social set, block 0030-0039: a declined request stays on its sender's reads, a
-- member row's adder never changes, and an owner's raw first request consults
-- the account's mutes, its blocks and the age rule (security review round 5).
--
-- declined_at is set when a member declines a request (or leaves one) and
-- cleared when the account is put back; the account that put them there reads
-- the row as a request still waiting.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE conversation_member ADD COLUMN declined_at timestamptz;

UPDATE conversation_member m SET declined_at = coalesce(m.left_at, m.joined_at)
  FROM conversation c
  WHERE c.id = m.conversation_id AND m.state = 'left' AND m.added_by IS NOT NULL
    AND (c.kind = 'direct' OR EXISTS (SELECT 1 FROM message_mute mu WHERE mu.account_id = m.account_id AND mu.muted_id = m.added_by));

-- The caller may put `target` into Requests of `conv`: the account has not muted
-- the caller, neither blocked the other, and a minor takes a request only in a
-- direct conversation from another minor (D72). Read with the policies lifted.
CREATE FUNCTION app_request_allowed(conv uuid, target uuid) RETURNS boolean
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
  prev text := coalesce(current_setting('app.bypass_rls', true), '');
  ok   boolean;
BEGIN
  IF app_bypass() THEN
    RETURN true;
  END IF;
  PERFORM set_config('app.bypass_rls', 'on', true);
  SELECT NOT EXISTS (SELECT 1 FROM message_mute mm WHERE mm.account_id = target AND mm.muted_id = app_account() AND mm.until > now())
     AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = app_account() AND b.blocked_id = target)
                       OR (b.blocker_id = target AND b.blocked_id = app_account()))
     AND (coalesce((SELECT a.age_band = '18_plus' FROM account a WHERE a.id = target), false)
          OR ((SELECT c.kind FROM conversation c WHERE c.id = conv) = 'direct'
              AND coalesce((SELECT a.age_band <> '18_plus' FROM account a WHERE a.id = app_account()), true)))
    INTO ok;
  PERFORM set_config('app.bypass_rls', prev, true);
  RETURN coalesce(ok, false);
END $$;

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
  -- Who put the member in is written once, with the row, and is the evidence of every mute and cooldown.
  IF NEW.added_by IS DISTINCT FROM OLD.added_by THEN
    RAISE EXCEPTION 'added_by never changes' USING ERRCODE = '42501';
  END IF;
  -- A decline is the member's own, as of now, from a request.
  IF NEW.declined_at IS DISTINCT FROM OLD.declined_at
     AND NOT (NEW.account_id = app_account() AND OLD.state = 'requested' AND NEW.state = 'left'
              AND OLD.declined_at IS NULL AND NEW.declined_at = now()) THEN
    RAISE EXCEPTION 'declined_at is not a member''s to change' USING ERRCODE = '42501';
  END IF;
  is_owner := app_conversation_owner(NEW.conversation_id);
  IF NEW.account_id <> app_account() THEN
    -- Someone else's row: only the group's owner, never their mute or read marker,
    -- and the owner puts a member back or out as of now, never at another time.
    IF NOT is_owner OR NEW.muted_until IS DISTINCT FROM OLD.muted_until
       OR (NEW.last_read_message_id IS DISTINCT FROM OLD.last_read_message_id AND NEW.last_read_message_id IS NOT NULL) THEN
      RAISE EXCEPTION 'only the group owner changes another member' USING ERRCODE = '42501';
    END IF;
    -- The owner puts a member out; a member comes back, or into Requests, only through the
    -- service, after it has checked the cooldown, the mute and the request rules.
    IF NEW.state IS DISTINCT FROM OLD.state
       AND NOT (OLD.state IN ('active', 'requested') AND NEW.state = 'removed') THEN
      RAISE EXCEPTION 'an owner only puts another member out' USING ERRCODE = '42501';
    END IF;
    -- When a member left or was removed is the evidence of the re-add cooldown.
    IF OLD.left_at IS NOT NULL AND NEW.left_at IS NULL THEN
      RAISE EXCEPTION 'left_at is not the owner''s to clear' USING ERRCODE = '42501';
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

DROP POLICY conversation_member_peers_insert ON conversation_member;
CREATE POLICY conversation_member_peers_insert ON conversation_member FOR INSERT
  WITH CHECK (app_bypass() OR ((app_conversation_owner(conversation_id)
              OR EXISTS (SELECT 1 FROM conversation c WHERE c.id = conversation_id AND c.created_by = app_account() AND c.created_at = now()))
              AND joined_at = now() AND left_at IS NULL AND last_read_message_id IS NULL AND muted_until IS NULL
              AND declined_at IS NULL AND added_by = app_account()
              AND request_started_at IS NOT DISTINCT FROM (CASE WHEN state = 'requested' THEN now() END)
              AND ((account_id <> app_account() AND state = 'requested' AND role = 'member'
                    AND app_request_allowed(conversation_id, account_id))
                   OR (account_id = app_account() AND state = 'active'))));
