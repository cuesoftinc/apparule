-- Social set, block 0040-0049: live runway streams (data-model.md §7.4, D73, D85).
-- The provider channel is api/media's (LIVE_PROVIDER gcp | mediamtx); the row
-- is common's. The current viewer count lives in Redis only; hearts are never stored.
SET LOCAL lock_timeout = '10s';

CREATE TABLE live_stream (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  host_id               uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  event_id              uuid REFERENCES event (id) ON DELETE SET NULL,
  title                 text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
  cover_media_id        uuid REFERENCES media (id) ON DELETE SET NULL,
  status                text NOT NULL DEFAULT 'preparing' CHECK (status IN ('scheduled', 'preparing', 'live', 'ended', 'cut')),
  provider              text CHECK (provider IN ('gcp', 'mediamtx')),
  -- The Live Stream API channel or the MediaMTX path.
  provider_channel      text,
  ingest_url            text,
  -- SHA-256 of the stream key; the key itself is shown once (and again on POST /live/{id}/ingest, which replaces it).
  stream_key_hash       text,
  -- The ingest address and key from live.state channel_ready, sealed until the host reads them once; then nulled.
  ingest_sealed         bytea,
  -- A signed URL prefix is minted on read.
  playback_manifest     text,
  comments_slow_mode_s  smallint NOT NULL DEFAULT 3 CHECK (comments_slow_mode_s BETWEEN 0 AND 30),
  scheduled_at          timestamptz,
  started_at            timestamptz,
  ended_at              timestamptz,
  ended_reason          text CHECK (ended_reason IN ('host', 'idle', 'cap', 'cut', 'provider_error')),
  -- The ended summary the host reads: flushed at the end and every minute for the peak.
  peak_viewers          integer NOT NULL DEFAULT 0,
  unique_viewers        integer NOT NULL DEFAULT 0,
  comment_count         integer NOT NULL DEFAULT 0,
  heart_count           integer NOT NULL DEFAULT 0,
  cut_reason            text,
  recording_object_key  text,
  replay_post_id        uuid REFERENCES post (id) ON DELETE SET NULL,
  created_at            timestamptz NOT NULL DEFAULT now(),
  CHECK (status NOT IN ('ended', 'cut') OR ended_at IS NOT NULL),
  CHECK (status <> 'cut' OR ended_reason = 'cut')
);
-- One preparing or live stream per host (D73).
CREATE UNIQUE INDEX live_one_open ON live_stream (host_id) WHERE status IN ('preparing', 'live');
CREATE INDEX live_now ON live_stream (started_at DESC) WHERE status = 'live';
CREATE INDEX live_upcoming ON live_stream (scheduled_at) WHERE status = 'scheduled';
CREATE INDEX live_host ON live_stream (host_id, created_at DESC);

ALTER TABLE event ADD COLUMN live_stream_id uuid REFERENCES live_stream (id) ON DELETE SET NULL;

CREATE TABLE live_comment (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stream_id             uuid NOT NULL REFERENCES live_stream (id) ON DELETE CASCADE,
  author_id             uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  body                  text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 200),
  pinned                boolean NOT NULL DEFAULT false,
  hidden_by_moderation  boolean NOT NULL DEFAULT false,
  created_at            timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX live_comment_stream ON live_comment (stream_id, created_at, id);
CREATE UNIQUE INDEX live_comment_one_pin ON live_comment (stream_id) WHERE pinned;
