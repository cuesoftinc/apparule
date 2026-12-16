-- A staff resend of a failed payout sends a new transfer under a new reference, po_<request>_<n>; resend_count is n
-- (0 for the first attempt, po_<request>), so the provider never sees a reused reference and a result for an old
-- attempt cannot touch a newer one.
ALTER TABLE payout ADD COLUMN resend_count integer NOT NULL DEFAULT 0;
