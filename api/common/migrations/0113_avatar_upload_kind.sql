-- A profile photo is an upload of its own kind: one square image, judged by the
-- gate's safety check only (the `avatar` gate kind already exists).
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE media_batch DROP CONSTRAINT media_batch_kind_check;
ALTER TABLE media_batch ADD CONSTRAINT media_batch_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch', 'avatar'));
ALTER TABLE media DROP CONSTRAINT media_kind_check;
ALTER TABLE media ADD CONSTRAINT media_kind_check
  CHECK (kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch', 'avatar'));
ALTER TABLE upload_ticket DROP CONSTRAINT upload_ticket_target_kind_check;
ALTER TABLE upload_ticket ADD CONSTRAINT upload_ticket_target_kind_check
  CHECK (target_kind IN ('capture', 'post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'sketch', 'avatar'));
ALTER TABLE upload_moderation DROP CONSTRAINT upload_moderation_target_kind_check;
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_target_kind_check
  CHECK (target_kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'capture', 'sketch', 'avatar'));
