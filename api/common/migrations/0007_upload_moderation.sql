-- The upload gate's decisions (docs/flows/upload-gate.md): scores and
-- versions only, never pixels. An unsure decision also holds the appeal: the
-- hash of the person's token and the copies in review/ that staff look at.
SELECT set_config('app.bypass_rls', 'on', true);

CREATE TABLE upload_moderation (
  decision_id          uuid PRIMARY KEY,
  account_id           uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  ticket_id            text NOT NULL,
  target_kind          text NOT NULL CHECK (target_kind IN ('post_media', 'attachment')),
  target_id            uuid NOT NULL,
  gate_kind            text NOT NULL CHECK (gate_kind IN ('post', 'video', 'show', 'product', 'avatar', 'attachment')),
  outcome              text NOT NULL CHECK (outcome IN ('allowed', 'refused_not_fashion', 'refused_unsure', 'refused_unsafe')),
  reason               text CHECK (reason IN ('not_fashion', 'unsure', 'nudity_sexual', 'gore_violence', 'hate_symbols')),
  message              text,
  checks               text[] NOT NULL,
  model_version        text NOT NULL,
  policy_version       text NOT NULL,
  item_index           integer,
  items                jsonb NOT NULL,
  decided_at           timestamptz NOT NULL,
  created_at           timestamptz NOT NULL DEFAULT now(),
  -- Only refused_unsure decisions carry an appeal.
  appeal_token_sha256  text UNIQUE,
  appeal_images        jsonb,
  appeal_expires_at    timestamptz,
  appeal_status        text CHECK (appeal_status IN ('available', 'in_review', 'approved', 'dismissed', 'expired')),
  appeal_report_id     uuid REFERENCES report (id) ON DELETE SET NULL,
  CHECK ((outcome = 'refused_unsure') = (appeal_status IS NOT NULL))
);
CREATE INDEX upload_moderation_target ON upload_moderation (target_id, decided_at DESC);
CREATE INDEX upload_moderation_appeal ON upload_moderation (appeal_expires_at) WHERE appeal_status IN ('available', 'in_review');
CREATE UNIQUE INDEX upload_moderation_report ON upload_moderation (appeal_report_id) WHERE appeal_report_id IS NOT NULL;
ALTER TABLE upload_moderation ENABLE ROW LEVEL SECURITY;
ALTER TABLE upload_moderation FORCE ROW LEVEL SECURITY;
CREATE POLICY upload_moderation_owner ON upload_moderation USING (app_account_visible(account_id)) WITH CHECK (app_bypass());

-- A batch whose upload was held for a person's appeal, or refused after one.
ALTER TABLE media_batch DROP CONSTRAINT media_batch_status_check;
ALTER TABLE media_batch ADD CONSTRAINT media_batch_status_check
  CHECK (status IN ('awaiting_upload', 'ready', 'in_review', 'refused'));

-- An appeal is a report on the held upload, in the existing queue.
ALTER TABLE report DROP CONSTRAINT report_subject_kind_check;
ALTER TABLE report ADD CONSTRAINT report_subject_kind_check CHECK (subject_kind IN ('post', 'comment', 'account', 'upload'));
ALTER TABLE report DROP CONSTRAINT report_reason_check;
ALTER TABLE report ADD CONSTRAINT report_reason_check
  CHECK (reason IN ('spam', 'inappropriate', 'counterfeit', 'harassment', 'other', 'appeal'));
ALTER TABLE report DROP CONSTRAINT report_action_check;
ALTER TABLE report ADD CONSTRAINT report_action_check
  CHECK (action IN ('hide_post', 'suspend_account', 'dismiss', 'approve_upload'));
