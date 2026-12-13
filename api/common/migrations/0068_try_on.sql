-- Try On block 0068: the garment a post's designer describes for Try On
-- (fabrics, colours, where it fits on the body and the size it is cut to)
-- and the fabric and colour each person saves for a look.
SET LOCAL lock_timeout = '10s';

CREATE TABLE post_garment (
  post_id     uuid PRIMARY KEY REFERENCES post (id) ON DELETE CASCADE,
  title       text NOT NULL DEFAULT '' CHECK (char_length(title) <= 80),
  -- [{id, name}]
  fabrics     jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(fabrics) = 'array' AND jsonb_array_length(fabrics) <= 12),
  -- [{id, name, tone}]
  colours     jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(colours) = 'array' AND jsonb_array_length(colours) <= 12),
  -- [{region, garment_max_cm}]
  fit_points  jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(fit_points) = 'array' AND jsonb_array_length(fit_points) <= 4),
  size_label  text NOT NULL DEFAULT '' CHECK (char_length(size_label) <= 40),
  size_note   text NOT NULL DEFAULT '' CHECK (char_length(size_note) <= 140),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE post_garment ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_garment FORCE ROW LEVEL SECURITY;
CREATE POLICY post_garment_read ON post_garment FOR SELECT USING (true);
CREATE POLICY post_garment_write ON post_garment FOR ALL
  USING (app_bypass() OR EXISTS (
    SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id = post_id AND d.account_id = app_account()))
  WITH CHECK (app_bypass() OR EXISTS (
    SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id = post_id AND d.account_id = app_account()));

CREATE TABLE try_on_choice (
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id     uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  fabric_id   text CHECK (char_length(fabric_id) BETWEEN 1 AND 40),
  colour_id   text CHECK (char_length(colour_id) BETWEEN 1 AND 40),
  saved_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, post_id)
);
CREATE INDEX try_on_choice_recent ON try_on_choice (account_id, saved_at DESC);

ALTER TABLE try_on_choice ENABLE ROW LEVEL SECURITY;
ALTER TABLE try_on_choice FORCE ROW LEVEL SECURITY;
CREATE POLICY try_on_choice_owner ON try_on_choice USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
