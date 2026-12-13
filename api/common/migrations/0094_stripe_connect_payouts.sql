-- Designers in countries Paystack does not pay are paid through Stripe Connect Express (R39).
-- stripe_state is what Stripe last said of the account; kyc_state stays the one readiness flag orders read.
SET LOCAL lock_timeout = '10s';

ALTER TABLE designer_profile
  ADD COLUMN stripe_account_id text,
  ADD COLUMN stripe_state text NOT NULL DEFAULT 'none' CHECK (stripe_state IN ('none', 'pending', 'needs_info', 'active')),
  ADD COLUMN stripe_due text[] NOT NULL DEFAULT '{}',
  ADD CONSTRAINT designer_stripe_account_shape CHECK ((stripe_account_id IS NULL) = (stripe_state = 'none'));
CREATE UNIQUE INDEX designer_profile_stripe_account ON designer_profile (stripe_account_id) WHERE stripe_account_id IS NOT NULL;
