-- Social set, block 0020-0029: what stories and Reels need beyond 0020-0022.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

-- A story or Reel ticket names its own target kind; 0013 widened the batch,
-- media and gate tables but not the ticket's. Idempotent, so the glue block
-- may widen it too.
ALTER TABLE upload_ticket DROP CONSTRAINT IF EXISTS upload_ticket_target_kind_check;
ALTER TABLE upload_ticket ADD CONSTRAINT upload_ticket_target_kind_check
  CHECK (target_kind IN ('capture', 'post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover'));

-- A qualifying Reel view counts once per account per 24 hours (D68); the row
-- holds the last counted view. System rows only: the viewer never reads it.
CREATE TABLE reel_view (
  post_id     uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  viewed_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, account_id)
);
ALTER TABLE reel_view ENABLE ROW LEVEL SECURITY;
ALTER TABLE reel_view FORCE ROW LEVEL SECURITY;
CREATE POLICY reel_view_system ON reel_view USING (app_bypass()) WITH CHECK (app_bypass());

-- The purge sweep reads deleted and expired stories by these.
CREATE INDEX story_item_deleted ON story_item (deleted_at) WHERE deleted_at IS NOT NULL;
-- The tray reads a viewer's unexpired, visible stories by author.
CREATE INDEX story_item_live ON story_item (author_id, expires_at) WHERE deleted_at IS NULL AND NOT hidden_by_moderation;
