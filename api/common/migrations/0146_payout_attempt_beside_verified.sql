-- A designer whose payout account is verified can submit a new one without losing it: while commerce checks the new
-- account, its bank details sit in these columns and the verified account (kyc_state, recipient_code, account_name,
-- bank_code, bank_name, account_last4) keeps taking requests and payouts. recipient_verified swaps the new account in;
-- recipient_failed keeps the verified one, clears the attempt and leaves its reason in payout_attempt_reason for the
-- payout page. A designer with no verified account is checked in the main columns as before, and these stay empty.
-- Additive and nullable: no row is rewritten. The ALTER waits at most 10 s for a lock: a revision that cannot get it
-- fails to start and the running one keeps serving.
SET LOCAL lock_timeout = '10s';

ALTER TABLE designer_profile
  ADD COLUMN payout_attempt_bank_code text,
  ADD COLUMN payout_attempt_bank_name text,
  ADD COLUMN payout_attempt_last4 text,
  ADD COLUMN payout_attempt_reason text;
