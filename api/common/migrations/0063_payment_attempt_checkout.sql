-- Order checkouts: the provider and hosted checkout behind each reference.
SET LOCAL lock_timeout = '10s';

ALTER TABLE payment_attempt ADD COLUMN provider text NOT NULL DEFAULT 'paystack' CHECK (provider IN ('paystack', 'stripe'));
ALTER TABLE payment_attempt ADD COLUMN checkout_id text;
ALTER TABLE payment_attempt ADD COLUMN checkout_url text;
