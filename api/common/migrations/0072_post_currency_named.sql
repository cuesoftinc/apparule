-- A post's currency is the one its designer named for its price (C37, C72):
-- no currency is assumed, a post with no price carries none, and a price
-- always carries one.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ALTER COLUMN currency DROP DEFAULT, ALTER COLUMN currency DROP NOT NULL;
UPDATE post SET currency = NULL WHERE base_price_cents IS NULL;
ALTER TABLE post ADD CONSTRAINT post_price_has_currency CHECK (base_price_cents IS NULL OR currency IS NOT NULL);
