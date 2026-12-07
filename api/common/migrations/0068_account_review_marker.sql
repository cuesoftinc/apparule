-- Marks the one account a store reviewer signs in with (REVIEW_SIGNIN_EMAIL, flows/auth.md "Store review sign-in").
-- Only the seed sets it, on an account it made for review; there is at most one, and it is never staff, never an
-- inert seed account and never linked to Google or Apple, so the fixed review code can only ever open a plain account.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN review_account boolean NOT NULL DEFAULT false;
ALTER TABLE account ADD CONSTRAINT account_review_is_plain
  CHECK (NOT review_account OR (NOT is_staff AND seed_set IS NULL AND google_sub IS NULL AND apple_sub IS NULL AND email IS NOT NULL));
CREATE UNIQUE INDEX account_one_review ON account ((true)) WHERE review_account;
