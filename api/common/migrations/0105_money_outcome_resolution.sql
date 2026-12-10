-- A money outcome that needed a human is closed by staff with a note: who closed it and why stay on the row (runbook §10).
SET LOCAL lock_timeout = '10s';

ALTER TABLE payment_outcome ADD COLUMN resolved_note text CHECK (resolved_note IS NULL OR char_length(resolved_note) BETWEEN 1 AND 500);
ALTER TABLE payment_outcome ADD COLUMN resolved_by uuid REFERENCES account (id) ON DELETE SET NULL;
CREATE INDEX payment_outcome_unresolved ON payment_outcome (created_at) WHERE resolved_at IS NULL;
