-- Social set, block 0030-0039: any member updates a conversation's last
-- message and a group's title, so the new row is checked against membership as
-- well as the creator (0030 let only the creator pass the check).
SET LOCAL lock_timeout = '10s';

DROP POLICY conversation_member ON conversation;
CREATE POLICY conversation_member ON conversation
  USING (app_conversation_member(id) OR created_by = app_account())
  WITH CHECK (app_bypass() OR created_by = app_account() OR app_conversation_member(id));
