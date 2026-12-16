-- A payout is paid only when the provider's transfer is final. Paystack accepts a transfer that then waits (pending, received, or otp:
-- the account asks for a code no one enters), so the payout row sits at 'pending' and a money outcome of that payout can be flagged
-- transfer_pending for a human: at once when the transfer waits for an OTP, or when it stays pending past a threshold.
ALTER TABLE payment_outcome DROP CONSTRAINT IF EXISTS payment_outcome_attention_check;
ALTER TABLE payment_outcome ADD CONSTRAINT payment_outcome_attention_check CHECK (attention IN ('refund_needed', 'not_applied', 'transfer_pending'));
