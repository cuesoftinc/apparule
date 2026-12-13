-- Social set, block 0020-0029: stories and Reels (docs/social-contract.md).
-- Stories: data-model.md §7.1, D67. Any signed-in account posts one; an item
-- lives 24 hours and the stories_purge sweep removes row, views and object at
-- expires_at + 1 h. Reads always filter expires_at > now().
SET LOCAL lock_timeout = '10s';

CREATE TABLE story_item (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id             uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  media_id              uuid REFERENCES media (id) ON DELETE SET NULL,
  -- Moved to media/stories/ when posted; the sweep deletes it.
  object_key            text NOT NULL,
  poster_object_key     text,
  kind                  text NOT NULL CHECK (kind IN ('photo', 'video')),
  width                 integer NOT NULL,
  height                integer NOT NULL,
  duration_ms           integer CHECK (duration_ms BETWEEN 1 AND 15000),
  audience              text NOT NULL DEFAULT 'followers' CHECK (audience IN ('followers', 'everyone')),
  text_overlay          text CHECK (char_length(text_overlay) BETWEEN 1 AND 80),
  look_post_id          uuid REFERENCES post (id) ON DELETE SET NULL,
  view_count            integer NOT NULL DEFAULT 0 CHECK (view_count >= 0),
  hidden_by_moderation  boolean NOT NULL DEFAULT false,
  created_at            timestamptz NOT NULL DEFAULT now(),
  expires_at            timestamptz NOT NULL,
  deleted_at            timestamptz,
  CHECK (expires_at > created_at AND expires_at <= created_at + interval '24 hours'),
  CHECK ((kind = 'video') = (duration_ms IS NOT NULL))
);
-- The tray, a profile's ring and the 30-a-day cap read these.
CREATE INDEX story_item_author ON story_item (author_id, created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX story_item_expiry ON story_item (expires_at);

-- A second view is the same row. Only the author reads the list (D67).
CREATE TABLE story_view (
  story_id   uuid NOT NULL REFERENCES story_item (id) ON DELETE CASCADE,
  viewer_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  viewed_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (story_id, viewer_id)
);
CREATE INDEX story_view_viewer ON story_view (viewer_id, viewed_at DESC);
ALTER TABLE story_view ENABLE ROW LEVEL SECURITY;
ALTER TABLE story_view FORCE ROW LEVEL SECURITY;
-- The viewer sees their own row; the author sees every row of their stories
-- (story_item has no policy, so the subquery cannot recurse).
CREATE POLICY story_view_party ON story_view
  USING (app_bypass() OR viewer_id = app_account()
         OR EXISTS (SELECT 1 FROM story_item s WHERE s.id = story_id AND s.author_id = app_account()))
  WITH CHECK (app_bypass() OR viewer_id = app_account());
