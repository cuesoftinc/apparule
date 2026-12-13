-- Profiles block 0060: a regular account has a bio, shown on its public profile.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN bio text NOT NULL DEFAULT '' CHECK (char_length(bio) <= 300);
