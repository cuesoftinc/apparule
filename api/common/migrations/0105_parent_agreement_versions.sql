-- A parent's approval names the version of each document it was given for:
-- the terms and privacy versions the 13 to 17 account had accepted when the
-- parent decided.
SET LOCAL lock_timeout = '10s';

ALTER TABLE parent_consent_request ADD COLUMN agreed_versions jsonb;
