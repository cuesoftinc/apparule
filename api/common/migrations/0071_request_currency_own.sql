-- A request is quoted and paid in its post's currency, else its designer's
-- own, never an assumed naira: the column takes no default.
SET LOCAL lock_timeout = '10s';

ALTER TABLE request ALTER COLUMN currency DROP DEFAULT;
