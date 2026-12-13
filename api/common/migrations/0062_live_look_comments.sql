-- A live pins one of the host's looks, and the host can turn comments off.
ALTER TABLE live_stream
  ADD COLUMN look_post_id uuid REFERENCES post (id) ON DELETE SET NULL,
  ADD COLUMN comments_enabled boolean NOT NULL DEFAULT true;
