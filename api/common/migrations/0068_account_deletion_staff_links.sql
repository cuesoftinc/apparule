-- A staff account that entered a fashion week can be deleted: the week stays,
-- and its staff link clears. A staff account that actioned a report is kept
-- as an anonymous Deleted user instead, so the report keeps who acted
-- (report.actioned_by keeps no delete rule; flows/auth.md §4).
SET LOCAL lock_timeout = '10s';

ALTER TABLE fashion_week ALTER COLUMN created_by DROP NOT NULL,
  DROP CONSTRAINT fashion_week_created_by_fkey,
  ADD CONSTRAINT fashion_week_created_by_fkey FOREIGN KEY (created_by) REFERENCES account (id) ON DELETE SET NULL;
