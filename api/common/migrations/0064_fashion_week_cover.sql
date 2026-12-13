-- A fashion week's cover picture: the object key of a staff-uploaded or seeded image.
SET LOCAL lock_timeout = '10s';

ALTER TABLE fashion_week ADD COLUMN cover_object_key text;
