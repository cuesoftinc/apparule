-- Social set, block 0030-0039: any member updates a conversation's last
-- message and a group's title, so the new row is checked against membership as
-- well as the creator (0030 let only the creator pass the check).
SET LOCAL lock_timeout = '10s';

DROP POLICY conversation_member ON conversation;
CREATE POLICY conversation_member ON conversation
  USING (app_conversation_member(id) OR created_by = app_account())
  WITH CHECK (app_bypass() OR created_by = app_account() OR app_conversation_member(id));

-- Nobody joins a conversation by writing their own member row: a row is added
-- by a member (the group owner, through the service) or by the creator while
-- the conversation is being made. 0030 also let any account insert its own row.
DROP POLICY conversation_member_peers ON conversation_member;
CREATE POLICY conversation_member_peers ON conversation_member
  USING (account_id = app_account() OR app_conversation_member(conversation_id))
  WITH CHECK (app_bypass() OR app_conversation_member(conversation_id)
              OR EXISTS (SELECT 1 FROM conversation c WHERE c.id = conversation_id AND c.created_by = app_account()));
