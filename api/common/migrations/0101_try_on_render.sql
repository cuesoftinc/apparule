-- Try On pictures (R59): a photo-realistic picture of the shopper wearing a
-- look, made by a hosted try-on model from the post photo onto the shopper's
-- own photo (person_kind photo) or onto a render of their 3D body (body).
-- A portrait (R60, purpose portrait) is the shopper's own photo in stock base
-- clothing for the Measure tab's body panel: it names no post and is always
-- made from the photo. Rows and pictures are private to the shopper: only the owning account reads
-- or writes them; the system consumer bypasses for the worker's result. The
-- request log counts renders for the rate limit and survives a deleted picture.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

-- Consent to send the shopper's own measurement photo to a try-on provider
-- (covers Try On pictures and portraits).
ALTER TABLE account
  ADD COLUMN try_on_photo_consent boolean NOT NULL DEFAULT false,
  ADD COLUMN try_on_photo_consent_at timestamptz;

CREATE TABLE try_on_render (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  purpose      text NOT NULL DEFAULT 'try_on' CHECK (purpose IN ('try_on', 'portrait')),
  post_id      uuid REFERENCES post (id) ON DELETE CASCADE,
  variant_hash text NOT NULL CHECK (char_length(variant_hash) BETWEEN 16 AND 128),
  status       text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'rendering', 'ready', 'failed')),
  job_id       text NOT NULL,
  person_kind  text NOT NULL CHECK (person_kind IN ('photo', 'body')),
  image_key    text,
  fabric_id    text CHECK (char_length(fabric_id) <= 40),
  colour_id    text CHECK (char_length(colour_id) <= 40),
  reason       text CHECK (char_length(reason) <= 200),
  requested_at timestamptz NOT NULL DEFAULT now(),
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  ready_at     timestamptz,
  UNIQUE (account_id, post_id, variant_hash),
  CONSTRAINT try_on_render_ready_has_image CHECK (status <> 'ready' OR image_key IS NOT NULL),
  CONSTRAINT try_on_render_purpose_post CHECK ((purpose = 'try_on') = (post_id IS NOT NULL)),
  CONSTRAINT try_on_render_portrait_photo CHECK (purpose = 'try_on' OR person_kind = 'photo')
);
CREATE UNIQUE INDEX try_on_render_portrait_variant ON try_on_render (account_id, variant_hash) WHERE purpose = 'portrait';
CREATE INDEX try_on_render_latest_portrait ON try_on_render (account_id, requested_at DESC) WHERE purpose = 'portrait';
CREATE INDEX try_on_render_job ON try_on_render (job_id);
CREATE INDEX try_on_render_post ON try_on_render (post_id);
CREATE INDEX try_on_render_latest ON try_on_render (account_id, post_id, requested_at DESC);

ALTER TABLE try_on_render ENABLE ROW LEVEL SECURITY;
ALTER TABLE try_on_render FORCE ROW LEVEL SECURITY;
CREATE POLICY try_on_render_owner ON try_on_render
  USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

CREATE TABLE try_on_render_request (
  id           bigserial PRIMARY KEY,
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  purpose      text NOT NULL DEFAULT 'try_on' CHECK (purpose IN ('try_on', 'portrait')),
  post_id      uuid REFERENCES post (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX try_on_render_request_account ON try_on_render_request (account_id, requested_at DESC);

ALTER TABLE try_on_render_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE try_on_render_request FORCE ROW LEVEL SECURITY;
CREATE POLICY try_on_render_request_owner ON try_on_render_request
  USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
