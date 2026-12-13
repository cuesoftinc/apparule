-- Social set, block 0020-0029: a Reel is a post of kind `reel` (D68); a live
-- replay is a post of kind `replay`. A post whose playback_state is not `ready`
-- is excluded from every feed, explore and search and visible to its author only.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post
  ADD COLUMN kind text NOT NULL DEFAULT 'image' CHECK (kind IN ('image', 'reel', 'replay')),
  ADD COLUMN duration_ms integer CHECK (duration_ms > 0),
  ADD COLUMN view_count integer NOT NULL DEFAULT 0 CHECK (view_count >= 0),
  ADD COLUMN playback_state text NOT NULL DEFAULT 'ready' CHECK (playback_state IN ('processing', 'ready', 'failed')),
  ADD COLUMN playback_error_code text CHECK (playback_error_code IN ('transcode_failed', 'unsupported_codec', 'provider_unavailable')),
  ADD CONSTRAINT post_video_has_duration CHECK (kind = 'image' OR duration_ms IS NOT NULL),
  ADD CONSTRAINT post_failed_has_error CHECK ((playback_state = 'failed') = (playback_error_code IS NOT NULL));
CREATE INDEX post_reels_recent ON post (created_at DESC)
  WHERE kind IN ('reel', 'replay') AND playback_state = 'ready' AND hidden_at IS NULL;
CREATE INDEX post_reels_designer ON post (designer_id, created_at DESC) WHERE kind IN ('reel', 'replay');

-- A Reel's one video: the poster and the HLS ladder prefix media/video/<id>/.
ALTER TABLE post_media
  ADD COLUMN kind text NOT NULL DEFAULT 'image' CHECK (kind IN ('image', 'video')),
  ADD COLUMN duration_ms integer CHECK (duration_ms > 0),
  ADD COLUMN poster_object_key text,
  ADD COLUMN hls_prefix text;
