-- A 13 to 17 account names its parent or guardian as well as their address
-- (R31), so the approval email greets them by name. The name goes wherever the
-- address is forgotten. The photo-processing switch is retired: model_training,
-- a consent document, is the one switch over a person's photos, so the stored
-- ai_processing key is dropped from every account.
SET LOCAL lock_timeout = '10s';

ALTER TABLE parent_consent_request ADD COLUMN parent_name text;

ALTER TABLE account ALTER COLUMN privacy_prefs SET DEFAULT '{"nearby_recommendations":true}';
UPDATE account SET privacy_prefs = privacy_prefs - 'ai_processing' WHERE privacy_prefs ? 'ai_processing';
