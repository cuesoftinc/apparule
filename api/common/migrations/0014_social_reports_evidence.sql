-- Social set, block 0012-0019: reports gain the social subjects, reasons and
-- staff actions (D81, D86); a report may come from the system (a fan-out flag,
-- an ad text check that was unsure, a live frame); the evidence hold keeps what
-- a report needs for 30 days apart from the purge sweeps (flows/trust-safety.md §2).
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE report DROP CONSTRAINT report_subject_kind_check;
ALTER TABLE report ADD CONSTRAINT report_subject_kind_check CHECK (subject_kind IN
  ('post', 'comment', 'account', 'upload', 'story', 'reel', 'live', 'event', 'message', 'conversation', 'ad'));
ALTER TABLE report DROP CONSTRAINT report_reason_check;
ALTER TABLE report ADD CONSTRAINT report_reason_check CHECK (reason IN
  ('spam', 'inappropriate', 'counterfeit', 'harassment', 'other', 'appeal',
   'minor_safety', 'scam', 'impersonation', 'misleading_ad', 'intellectual_property'));
ALTER TABLE report DROP CONSTRAINT report_action_check;
ALTER TABLE report ADD CONSTRAINT report_action_check CHECK (action IN
  ('hide_post', 'hide_story', 'hide_event', 'cut_live', 'pause_ad', 'restrict_messaging',
   'suspend_account', 'dismiss', 'approve_upload'));

-- restrict_messaging lasts 7 or 30 days.
ALTER TABLE report ADD COLUMN action_days smallint CHECK (action_days IN (7, 30));
-- Review target of D86, set when the report is filed; the queue sorts by it first.
ALTER TABLE report ADD COLUMN due_at timestamptz;
-- A system report has no reporter and is invisible to accounts (the policy
-- compares reporter_id to the caller); staff read it through the queue.
ALTER TABLE report ALTER COLUMN reporter_id DROP NOT NULL;
ALTER TABLE report ADD COLUMN source text NOT NULL DEFAULT 'user' CHECK (source IN ('user', 'system'));
ALTER TABLE report ADD CONSTRAINT report_system_has_no_reporter CHECK ((source = 'system') = (reporter_id IS NULL));
-- Five distinct reporters hide a story, a live chat message or an ad (D81).
CREATE INDEX report_subject ON report (subject_kind, subject_id) WHERE status = 'open';
CREATE INDEX report_queue ON report (due_at, created_at) WHERE status = 'open';

CREATE TABLE evidence_hold (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id     uuid NOT NULL REFERENCES report (id) ON DELETE CASCADE,
  subject_kind  text NOT NULL,
  subject_id    text NOT NULL,
  -- Copies under evidence/, not the originals.
  object_keys   text[] NOT NULL DEFAULT '{}',
  -- The reported message and the 20 around it; staff's only view of message text.
  messages      jsonb,
  held_until    timestamptz NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX evidence_hold_report ON evidence_hold (report_id);
CREATE INDEX evidence_hold_expiry ON evidence_hold (held_until);
ALTER TABLE evidence_hold ENABLE ROW LEVEL SECURITY;
ALTER TABLE evidence_hold FORCE ROW LEVEL SECURITY;
CREATE POLICY evidence_hold_system ON evidence_hold USING (app_bypass()) WITH CHECK (app_bypass());
