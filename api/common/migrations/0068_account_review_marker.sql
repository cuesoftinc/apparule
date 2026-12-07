-- Marks the one account a store reviewer signs in with (REVIEW_SIGNIN_EMAIL, flows/auth.md "Store review sign-in").
-- Only the seed sets it, on an account it made for review; there is at most one, and it is never staff, never an
-- inert seed account and never linked to Google or Apple, so the fixed review code can only ever open a plain account.
-- It may be a designer, but it never holds payout details and is never paid out: no real money reaches it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN review_account boolean NOT NULL DEFAULT false;
-- Unlinked, it keeps its address through account_has_identity.
ALTER TABLE account ADD CONSTRAINT account_review_is_plain
  CHECK (NOT review_account OR (NOT is_staff AND seed_set IS NULL AND google_sub IS NULL AND apple_sub IS NULL));
CREATE UNIQUE INDEX account_one_review ON account ((true)) WHERE review_account;

CREATE FUNCTION review_account_no_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME = 'account' THEN
    IF EXISTS (SELECT 1 FROM designer_profile WHERE account_id = NEW.id
        AND (payout_attempt_id IS NOT NULL OR recipient_code IS NOT NULL OR kyc_state <> 'none')) THEN
      RAISE EXCEPTION 'an account with payout details cannot be the review account'
        USING ERRCODE = '23514', CONSTRAINT = 'review_account_no_payout';
    END IF;
  ELSIF TG_TABLE_NAME = 'designer_profile' THEN
    IF EXISTS (SELECT 1 FROM account WHERE id = NEW.account_id AND review_account) THEN
      RAISE EXCEPTION 'the review account cannot hold payout details'
        USING ERRCODE = '23514', CONSTRAINT = 'review_account_no_payout';
    END IF;
  ELSIF EXISTS (SELECT 1 FROM designer_profile d JOIN account a ON a.id = d.account_id
      WHERE d.id = NEW.designer_id AND a.review_account) THEN
    RAISE EXCEPTION 'the review account is never paid out'
      USING ERRCODE = '23514', CONSTRAINT = 'review_account_no_payout';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER account_review_no_payout BEFORE INSERT OR UPDATE OF review_account ON account
  FOR EACH ROW WHEN (NEW.review_account) EXECUTE FUNCTION review_account_no_payout();
CREATE TRIGGER designer_review_no_payout BEFORE INSERT OR UPDATE OF payout_attempt_id, recipient_code, kyc_state ON designer_profile
  FOR EACH ROW WHEN (NEW.payout_attempt_id IS NOT NULL OR NEW.recipient_code IS NOT NULL OR NEW.kyc_state <> 'none')
  EXECUTE FUNCTION review_account_no_payout();
CREATE TRIGGER payout_review_never BEFORE INSERT OR UPDATE OF designer_id ON payout
  FOR EACH ROW EXECUTE FUNCTION review_account_no_payout();
