-- The review account holds no payout details (0073). Staging, run on a Paystack test key, may let it hold some so
-- the commission journey (quote, payment, refund) can be proven with a real designer. Only the service can open
-- this, and only for the designer_profile payout columns, by setting app.review_payouts in the transaction; the
-- service sets it only for staging with a sk_test_ key. A payout row for the review account stays refused.
CREATE OR REPLACE FUNCTION review_account_no_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME = 'account' THEN
    IF EXISTS (SELECT 1 FROM designer_profile WHERE account_id = NEW.id
        AND (payout_attempt_id IS NOT NULL OR recipient_code IS NOT NULL OR kyc_state <> 'none')) THEN
      RAISE EXCEPTION 'an account with payout details cannot be the review account'
        USING ERRCODE = '23514', CONSTRAINT = 'review_account_no_payout';
    END IF;
  ELSIF TG_TABLE_NAME = 'designer_profile' THEN
    IF coalesce(current_setting('app.review_payouts', true), '') = 'on' THEN
      RETURN NEW;
    END IF;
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
