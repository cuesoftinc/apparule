-- Post to 3D and Try On (rulings R4, R10): every photo post is converted to a
-- 3D garment automatically, a designer's sketch is converted the same way,
-- and a shopper's fitted body-and-garment model is cached per measurements.
-- The `sketch` upload kind is safety-checked only, like a thread attachment.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE media_batch DROP CONSTRAINT media_batch_kind_check;
ALTER TABLE media_batch ADD CONSTRAINT media_batch_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch'));
ALTER TABLE media DROP CONSTRAINT media_kind_check;
ALTER TABLE media ADD CONSTRAINT media_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch'));
ALTER TABLE upload_ticket DROP CONSTRAINT upload_ticket_target_kind_check;
ALTER TABLE upload_ticket ADD CONSTRAINT upload_ticket_target_kind_check
  CHECK (target_kind IN ('capture', 'post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch'));
ALTER TABLE upload_moderation DROP CONSTRAINT upload_moderation_target_kind_check;
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_target_kind_check
  CHECK (target_kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'capture', 'sketch'));

-- The 3D garment of a post: one row per post, written when the post
-- publishes and finished by the tryon worker's result.
CREATE TABLE post_garment3d (
  post_id     uuid PRIMARY KEY REFERENCES post (id) ON DELETE CASCADE,
  source      text NOT NULL CHECK (source IN ('post', 'sketch')),
  status      text NOT NULL CHECK (status IN ('queued', 'processing', 'ready', 'failed')),
  job_id      text,
  glb_key     text,
  preview_key text,
  wearer      text CHECK (wearer IN ('female', 'male')),
  base_colour text CHECK (base_colour ~ '^#[0-9a-fA-F]{6}$'),
  reason      text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  ready_at    timestamptz,
  CONSTRAINT post_garment3d_ready_has_model CHECK (status <> 'ready' OR glb_key IS NOT NULL)
);
CREATE INDEX post_garment3d_job ON post_garment3d (job_id) WHERE job_id IS NOT NULL;

ALTER TABLE post_garment3d ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_garment3d FORCE ROW LEVEL SECURITY;
CREATE POLICY post_garment3d_read ON post_garment3d FOR SELECT USING (true);
CREATE POLICY post_garment3d_write ON post_garment3d FOR ALL
  USING (app_bypass() OR EXISTS (
    SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id = post_id AND d.account_id = app_account()))
  WITH CHECK (app_bypass() OR EXISTS (
    SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id = post_id AND d.account_id = app_account()));

-- A designer's sketch and the 3D garment made from it.
CREATE TABLE designer_garment_sketch (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  designer_id uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  title       text NOT NULL DEFAULT '' CHECK (char_length(title) <= 80),
  image_key   text NOT NULL,
  wearer_hint text CHECK (wearer_hint IN ('female', 'male')),
  status      text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'processing', 'ready', 'failed')),
  job_id      text,
  glb_key     text,
  preview_key text,
  base_colour text CHECK (base_colour ~ '^#[0-9a-fA-F]{6}$'),
  reason      text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT designer_garment_sketch_ready_has_model CHECK (status <> 'ready' OR glb_key IS NOT NULL)
);
CREATE INDEX designer_garment_sketch_designer ON designer_garment_sketch (designer_id, created_at DESC);
CREATE INDEX designer_garment_sketch_job ON designer_garment_sketch (job_id) WHERE job_id IS NOT NULL;

ALTER TABLE designer_garment_sketch ENABLE ROW LEVEL SECURITY;
ALTER TABLE designer_garment_sketch FORCE ROW LEVEL SECURITY;
CREATE POLICY designer_garment_sketch_owner ON designer_garment_sketch
  USING (app_bypass() OR EXISTS (SELECT 1 FROM designer_profile d WHERE d.id = designer_id AND d.account_id = app_account()))
  WITH CHECK (app_bypass() OR EXISTS (SELECT 1 FROM designer_profile d WHERE d.id = designer_id AND d.account_id = app_account()));

-- The shopper's body wearing a post's garment, cached per measurements.
CREATE TABLE garment_fit (
  post_id       uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  account_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  measures_hash text NOT NULL CHECK (char_length(measures_hash) BETWEEN 8 AND 128),
  glb_key       text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, account_id, measures_hash)
);
CREATE INDEX garment_fit_account ON garment_fit (account_id);

ALTER TABLE garment_fit ENABLE ROW LEVEL SECURITY;
ALTER TABLE garment_fit FORCE ROW LEVEL SECURITY;
CREATE POLICY garment_fit_owner ON garment_fit USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
