-- The body the account's 3D models show (R118): women, men or neutral (the unisex body); null until the account chooses,
-- and then the body follows the account's measurement template, else the unisex body.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN body_choice text CHECK (body_choice IN ('women', 'men', 'neutral'));
