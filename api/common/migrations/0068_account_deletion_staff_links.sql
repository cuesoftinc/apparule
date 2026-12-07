-- A staff account that actioned a report or entered a fashion week can be
-- deleted: the report and the week stay, and their staff link clears
-- (flows/auth.md §4).
SET LOCAL lock_timeout = '10s';

ALTER TABLE report DROP CONSTRAINT report_actioned_by_fkey,
  ADD CONSTRAINT report_actioned_by_fkey FOREIGN KEY (actioned_by) REFERENCES account (id) ON DELETE SET NULL;

ALTER TABLE fashion_week ALTER COLUMN created_by DROP NOT NULL,
  DROP CONSTRAINT fashion_week_created_by_fkey,
  ADD CONSTRAINT fashion_week_created_by_fkey FOREIGN KEY (created_by) REFERENCES account (id) ON DELETE SET NULL;
