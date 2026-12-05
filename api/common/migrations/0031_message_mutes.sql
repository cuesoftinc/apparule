-- Social set, block 0030-0039: a declined request mutes that sender for 30 days (D71).
CREATE TABLE message_mute (
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  muted_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  until       timestamptz NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, muted_id),
  CHECK (account_id <> muted_id)
);
ALTER TABLE message_mute ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_mute FORCE ROW LEVEL SECURITY;
-- The muted sender must not learn of it: a send is checked by the service under the bypass.
CREATE POLICY message_mute_owner ON message_mute USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
