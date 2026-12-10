-- Using a person's photos to tune the measurement model is its own consent
-- document, off until they grant it. A withdrawal is a new record and the
-- latest record wins; the training set keeps copies of the captures of the
-- people whose latest record is a grant, and the daily retention run drops the
-- copies of anyone who withdrew.
SET LOCAL lock_timeout = '10s';

ALTER TABLE consent_record DROP CONSTRAINT consent_record_document_check;
ALTER TABLE consent_record ADD CONSTRAINT consent_record_document_check
  CHECK (document IN ('tos', 'privacy', 'model_training'));
ALTER TABLE consent_record ADD COLUMN granted boolean NOT NULL DEFAULT true;
-- The order the records were made in, which accepted_at cannot give inside one transaction.
ALTER TABLE consent_record ADD COLUMN seq bigint GENERATED ALWAYS AS IDENTITY;
CREATE INDEX consent_record_latest ON consent_record (account_id, document, seq DESC);

-- A switch already turned on becomes a grant; the switch itself is now read from the records.
INSERT INTO consent_record (account_id, document, version, granted)
  SELECT id, 'model_training', '1', true FROM account WHERE privacy_prefs->>'model_training' = 'true';
UPDATE account SET privacy_prefs = privacy_prefs - 'model_training' WHERE privacy_prefs ? 'model_training';

-- No session foreign key: a copy outlives the 30-day capture images it came from.
CREATE TABLE training_item (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  session_id  uuid NOT NULL,
  pose        text NOT NULL CHECK (pose IN ('front', 'side')),
  object_key  text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (session_id, pose)
);
CREATE INDEX training_item_account ON training_item (account_id);

-- Nobody reads the set through the API: only the system role touches it.
ALTER TABLE training_item ENABLE ROW LEVEL SECURITY;
ALTER TABLE training_item FORCE ROW LEVEL SECURITY;
CREATE POLICY training_item_system ON training_item USING (app_bypass()) WITH CHECK (app_bypass());
