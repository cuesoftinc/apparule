-- Glue block 0012-0019: the two Privacy & Data switches of Settings are kept on the account.
ALTER TABLE account ADD COLUMN privacy_prefs jsonb NOT NULL DEFAULT '{"ai_processing":true,"nearby_recommendations":true}';
