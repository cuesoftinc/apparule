-- Social set, block 0020-0029: transcode jobs (data-model.md §7.2, D69).
-- common writes the row from media.uploaded and updates it from
-- media.transcode_result; api/media owns no store. System rows only: the
-- author sees the stage on the post (playback_state).
CREATE TABLE media_job (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id           uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id            uuid REFERENCES post (id) ON DELETE CASCADE,
  kind               text NOT NULL DEFAULT 'transcode' CHECK (kind IN ('transcode')),
  source_object_key  text NOT NULL,
  state              text NOT NULL DEFAULT 'queued' CHECK (state IN ('queued', 'processing', 'ready', 'failed')),
  -- The Transcoder job name or the ffmpeg run id.
  provider_job       text,
  error_code         text CHECK (error_code IN ('transcode_failed', 'unsupported_codec', 'provider_unavailable')),
  attempts           smallint NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 3),
  -- The request_id carried on media.transcode_requested, kept on re-send.
  request_id         text NOT NULL DEFAULT gen_random_uuid()::text,
  created_at         timestamptz NOT NULL DEFAULT now(),
  finished_at        timestamptz,
  source_deleted_at  timestamptz,
  CHECK ((state = 'failed') = (error_code IS NOT NULL))
);
CREATE UNIQUE INDEX media_job_post ON media_job (post_id) WHERE post_id IS NOT NULL;
-- media_resend and the 24 h source cleanup read these.
CREATE INDEX media_job_open ON media_job (created_at) WHERE state IN ('queued', 'processing');
CREATE INDEX media_job_source ON media_job (finished_at) WHERE state = 'ready' AND source_deleted_at IS NULL;
ALTER TABLE media_job ENABLE ROW LEVEL SECURITY;
ALTER TABLE media_job FORCE ROW LEVEL SECURITY;
CREATE POLICY media_job_system ON media_job USING (app_bypass()) WITH CHECK (app_bypass());
