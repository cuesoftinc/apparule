-- A post's price is in its designer's own currency, never an assumed naira:
-- no default, none on a post without a price, one on every priced post.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ALTER COLUMN currency DROP DEFAULT, ALTER COLUMN currency DROP NOT NULL;
ALTER TABLE post ADD CONSTRAINT post_price_has_currency CHECK (base_price_cents IS NULL OR currency IS NOT NULL);
