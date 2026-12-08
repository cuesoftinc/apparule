-- A notification names the account that acted, and a report the account its
-- subject belongs to, by id: an account's deletion finds every one of them
-- after a rename, where the username frozen in the row no longer matches
-- (flows/auth.md §4). New rows must carry the id; an account report takes
-- its subject's.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE notification ADD COLUMN actor_account_id uuid REFERENCES account (id) ON DELETE CASCADE;
CREATE INDEX notification_actor ON notification (actor_account_id) WHERE actor_account_id IS NOT NULL;
UPDATE notification n SET actor_account_id = a.id FROM account a
  WHERE n.actor IS NOT NULL AND lower(a.username) = lower(n.actor->>'username');
-- A row whose actor matches no account names someone who renamed or left:
-- it can't be tied to them any more, so it goes (rows go at 90 days anyway).
DELETE FROM notification WHERE actor IS NOT NULL AND actor_account_id IS NULL;

ALTER TABLE report ADD COLUMN subject_account_id uuid REFERENCES account (id) ON DELETE SET NULL;
CREATE INDEX report_subject_account ON report (subject_account_id) WHERE subject_account_id IS NOT NULL;
WITH owner AS (
  SELECT r.id, coalesce(
    CASE WHEN r.subject_kind = 'account' THEN (SELECT a.id FROM account a WHERE a.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind IN ('post', 'reel') THEN (SELECT d.account_id FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind = 'comment' THEN (SELECT c.author_id FROM comment c WHERE c.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind = 'story' THEN (SELECT s.author_id FROM story_item s WHERE s.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind = 'message' THEN (SELECT m.sender_id FROM message m WHERE m.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind = 'live' THEN coalesce(
      (SELECT c.author_id FROM live_comment c WHERE 'live_comment:' || c.id = r.subject_id),
      (SELECT d.account_id FROM live_stream l JOIN designer_profile d ON d.id = l.host_id WHERE l.id::text = r.subject_id)) END,
    CASE WHEN r.subject_kind = 'event' THEN (SELECT e.created_by FROM event e WHERE e.id::text = r.subject_id) END,
    CASE WHEN r.subject_kind = 'ad' THEN (SELECT c.account_id FROM ad_campaign c LEFT JOIN ad_creative k ON k.campaign_id = c.id
      WHERE c.id::text = r.subject_id OR k.id::text = r.subject_id LIMIT 1) END,
    CASE WHEN r.subject_kind = 'upload' THEN r.reporter_id END,
    (SELECT a.id FROM account a WHERE lower(a.username) = lower(r.subject_preview->>'author_username'))) AS account_id
  FROM report r
)
UPDATE report r SET subject_account_id = owner.account_id FROM owner WHERE owner.id = r.id AND owner.account_id IS NOT NULL;

CREATE FUNCTION notification_names_its_actor() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.actor IS NOT NULL AND NEW.actor_account_id IS NULL THEN
    RAISE EXCEPTION 'a notification with an actor must name the actor''s account';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER notification_names_its_actor BEFORE INSERT ON notification
  FOR EACH ROW EXECUTE FUNCTION notification_names_its_actor();

CREATE FUNCTION report_names_its_subject() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.subject_account_id IS NULL AND NEW.subject_kind = 'account' THEN
    NEW.subject_account_id := (SELECT a.id FROM account a WHERE a.id::text = NEW.subject_id);
  END IF;
  IF NEW.subject_account_id IS NULL
    AND (NEW.subject_preview->>'author_username' IS NOT NULL OR NEW.subject_kind IN ('account', 'ad', 'upload')) THEN
    RAISE EXCEPTION 'a report must name the account its subject belongs to';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER report_names_its_subject BEFORE INSERT ON report
  FOR EACH ROW EXECUTE FUNCTION report_names_its_subject();
