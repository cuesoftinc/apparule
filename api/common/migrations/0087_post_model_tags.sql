-- A look's designer tags the models who wore it: a model tag is a post_tag row flagged model.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post_tag ADD COLUMN model boolean NOT NULL DEFAULT false;
ALTER TABLE post_tag ADD COLUMN tagged_by uuid REFERENCES account (id) ON DELETE SET NULL;
CREATE INDEX post_tag_model ON post_tag (post_id) WHERE model;
CREATE INDEX post_tag_model_account ON post_tag (account_id, created_at DESC, post_id DESC) WHERE model;

-- A model tag upgrades a plain tag row, which only the system writes.
CREATE POLICY post_tag_model_update ON post_tag FOR UPDATE USING (app_bypass()) WITH CHECK (app_bypass());
