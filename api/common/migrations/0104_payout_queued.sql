-- A delivered order whose payout waits for the designer's payout account to be verified again carries the time it was queued; only such payments are sent when the account is verified.
SET LOCAL lock_timeout = '10s';

ALTER TABLE payment ADD COLUMN payout_queued_at timestamptz;
