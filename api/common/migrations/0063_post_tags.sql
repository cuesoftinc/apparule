-- A designer tags the accounts a look is made for or worn by; the account's Tagged tab lists them.
CREATE TABLE post_tag (
  post_id     uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, account_id)
);
CREATE INDEX post_tag_account ON post_tag (account_id, created_at DESC, post_id DESC);

ALTER TABLE post_tag ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_tag FORCE ROW LEVEL SECURITY;
CREATE POLICY post_tag_read ON post_tag FOR SELECT USING (true);
CREATE POLICY post_tag_write ON post_tag FOR INSERT WITH CHECK (app_bypass() OR EXISTS (
  SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id = post_id AND d.account_id = app_account()));
CREATE POLICY post_tag_remove ON post_tag FOR DELETE USING (app_bypass() OR account_id = app_account());
