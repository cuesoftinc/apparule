-- A post with no price carries no currency (0070 dropped the naira default
-- but left it on the posts written before): clear it, so a request on such a
-- post is quoted in its designer's own currency.
SET LOCAL lock_timeout = '10s';

UPDATE post SET currency = NULL WHERE base_price_cents IS NULL AND currency IS NOT NULL;
