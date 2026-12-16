-- The provider's status for a payout's transfer while it is not final (pending, received, otp). A transfer held for an OTP
-- is not sent, so the designer's earnings keep it out of the balance; any other accepted transfer lands the next working day.
ALTER TABLE payout ADD COLUMN transfer_status text;
