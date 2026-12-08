-- Staff act on chat reports (ruling C115, flows/trust-safety.md §1): a
-- reported message is removed for every participant (its row becomes the same
-- tombstone the sender's own delete leaves; the evidence hold keeps the copy
-- staff and the report read for 30 days), and a group member a report names
-- can be removed from the group.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE report DROP CONSTRAINT report_action_check;
ALTER TABLE report ADD CONSTRAINT report_action_check CHECK (action IN
  ('hide_post', 'hide_story', 'hide_event', 'cut_live', 'pause_ad', 'restrict_messaging',
   'suspend_account', 'dismiss', 'approve_upload', 'remove_message', 'remove_member'));
