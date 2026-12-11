-- A money outcome that needed a human is closed by staff with a note: who closed it and why stay on the row (runbook §10).
SET LOCAL lock_timeout = '10s';

ALTER TABLE payment_outcome ADD COLUMN resolved_note text CHECK (resolved_note IS NULL OR char_length(resolved_note) BETWEEN 1 AND 500);
ALTER TABLE payment_outcome ADD COLUMN resolved_by uuid REFERENCES account (id) ON DELETE SET NULL;
CREATE INDEX payment_outcome_unresolved ON payment_outcome (created_at) WHERE resolved_at IS NULL;

-- Staff read a disputed order, its snapshot and thread, and write into the thread (flows/trust-safety.md): every such read, and each dispute shown in the list, is kept, and a staff message is marked so the parties see support wrote it.
ALTER TABLE thread_message ADD COLUMN author_is_staff boolean NOT NULL DEFAULT false;

CREATE TABLE staff_read_audit (
  id          bigserial PRIMARY KEY,
  staff_id    uuid REFERENCES account (id) ON DELETE SET NULL,
  request_id  uuid NOT NULL REFERENCES request (id) ON DELETE CASCADE,
  action      text NOT NULL CHECK (action IN ('list_disputes', 'read_order', 'read_thread', 'post_thread')),
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX staff_read_audit_request ON staff_read_audit (request_id, created_at);
ALTER TABLE staff_read_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE staff_read_audit FORCE ROW LEVEL SECURITY;
CREATE POLICY staff_read_audit_system ON staff_read_audit USING (app_bypass()) WITH CHECK (app_bypass());
