-- A report about an account its deletion erased keeps its preview while it is
-- open or evidence is held on its subject; the sweep blanks it once both end
-- (flows/auth.md §4).
SET LOCAL lock_timeout = '10s';

ALTER TABLE report ADD COLUMN subject_erased boolean NOT NULL DEFAULT false;
CREATE INDEX report_erased_preview ON report (subject_kind, subject_id)
  WHERE subject_erased AND subject_preview <> '{"text": ""}'::jsonb;
