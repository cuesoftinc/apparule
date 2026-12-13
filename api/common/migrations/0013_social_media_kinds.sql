-- Social set, block 0012-0019: upload batches take the new kinds (story, Reel,
-- ad creative, event and live cover) and a video's duration and poster.
-- Message images keep the `attachment` kind (D71).
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE media_batch DROP CONSTRAINT media_batch_kind_check;
ALTER TABLE media_batch ADD CONSTRAINT media_batch_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover'));

ALTER TABLE media DROP CONSTRAINT media_kind_check;
ALTER TABLE media ADD CONSTRAINT media_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover'));
ALTER TABLE media
  ADD COLUMN media_type text NOT NULL DEFAULT 'image' CHECK (media_type IN ('image', 'video')),
  ADD COLUMN duration_ms integer CHECK (duration_ms > 0),
  ADD COLUMN poster_object_key text,
  ADD CONSTRAINT media_video_has_duration CHECK ((media_type = 'video') = (duration_ms IS NOT NULL));

ALTER TABLE upload_moderation DROP CONSTRAINT upload_moderation_target_kind_check;
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_target_kind_check
  CHECK (target_kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover'));
