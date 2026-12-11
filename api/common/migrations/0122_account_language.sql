-- The language the account reads the product in (R48): one of the five interface languages, null until the account picks one
-- or signs in with a device language. Server text (notifications, push, email) is written in it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN language text CHECK (language IN ('en', 'fr', 'pt', 'sw', 'ar'));

-- What a client needs to lay a notification out without reading its sentence (the event of a reminder and its day).
ALTER TABLE notification ADD COLUMN params jsonb NOT NULL DEFAULT '{}'::jsonb;
