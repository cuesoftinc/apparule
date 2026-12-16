-- The provider's status for a payout's transfer while it is not final (pending, received, otp). A transfer held for an OTP
-- is not sent, so the designer's earnings keep it out of the balance; any other accepted transfer lands the next working day.
-- transfer_reference is the provider reference of the attempt the row describes, so a result for an old attempt cannot touch a newer one.
ALTER TABLE payout ADD COLUMN transfer_status text;
ALTER TABLE payout ADD COLUMN transfer_reference text;
