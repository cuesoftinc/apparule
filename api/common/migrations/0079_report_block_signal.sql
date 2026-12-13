-- Apple guideline 1.2: a block also tells staff. Each new block files a
-- `blocked` row in the trust and safety queue (reporter the blocker, subject
-- the blocked account, detail the content it came from); the blocked account
-- is never told (flows/trust-safety.md §3).
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE report DROP CONSTRAINT report_reason_check;
ALTER TABLE report ADD CONSTRAINT report_reason_check CHECK (reason IN
  ('spam', 'inappropriate', 'counterfeit', 'harassment', 'other', 'appeal',
   'minor_safety', 'scam', 'impersonation', 'misleading_ad', 'intellectual_property', 'blocked'));
