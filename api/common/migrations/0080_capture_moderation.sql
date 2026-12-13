-- The two measurement photos pass the upload gate's safety check (ruling C25
-- skips fashion only): their decisions are kept like any other, scores and
-- versions only. Safety alone is never unsure, so a capture never has an appeal.
SET LOCAL lock_timeout = '10s';

ALTER TABLE upload_moderation DROP CONSTRAINT upload_moderation_target_kind_check;
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_target_kind_check
  CHECK (target_kind IN ('post_media', 'attachment', 'story', 'reel', 'ad_creative', 'event_cover', 'live_cover', 'capture'));
ALTER TABLE upload_moderation DROP CONSTRAINT upload_moderation_gate_kind_check;
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_gate_kind_check
  CHECK (gate_kind IN ('post', 'video', 'show', 'product', 'avatar', 'attachment', 'capture'));
ALTER TABLE upload_moderation ADD CONSTRAINT upload_moderation_capture_never_held
  CHECK (target_kind <> 'capture' OR (gate_kind = 'capture' AND appeal_status IS NULL AND appeal_images IS NULL));
