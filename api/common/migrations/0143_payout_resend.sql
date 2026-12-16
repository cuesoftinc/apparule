-- A staff resend of a failed payout sends a new transfer under a new reference, po_<request>_<n>; resend_count is n
-- (0 for the first attempt, po_<request>), so the provider never sees a reused reference and a result for an old
-- attempt cannot touch a newer one.
ALTER TABLE payout ADD COLUMN resend_count integer NOT NULL DEFAULT 0;

-- Why a payout failed. Only a failure that definitely sent no money (refused by the provider, an account it rejects, a
-- currency mismatch, or a transfer the provider reports failed, reversed or abandoned) may be resent; any other (a
-- timeout, a provider error) may have gone out, and staff check at the provider first.
ALTER TABLE payout ADD COLUMN failure_reason text;
