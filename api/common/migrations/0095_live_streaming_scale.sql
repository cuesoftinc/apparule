-- Live streaming at scale (R48): free or ticketed rooms, the runway's look
-- lineup, chat moderation, per-minute pulses and highlights.
SET LOCAL lock_timeout = '10s';

ALTER TABLE live_stream
  ADD COLUMN access            text NOT NULL DEFAULT 'free' CHECK (access IN ('free', 'ticketed')),
  ADD COLUMN auto_highlights   boolean NOT NULL DEFAULT true,
  ADD COLUMN playback_kind     text NOT NULL DEFAULT 'hls' CHECK (playback_kind IN ('hls', 'll_hls')),
  ADD COLUMN current_look_id   uuid;

-- Who a creator profile belongs to: a designer, or an organiser whose reels post under their account.
-- An organiser is not a designer: designer lists, search, suggestions and badges read only 'designer'.
ALTER TABLE designer_profile ADD COLUMN kind text NOT NULL DEFAULT 'designer' CHECK (kind IN ('designer', 'organiser'));

-- The looks a stream shows, in running order; shop the runway reads this.
CREATE TABLE live_look (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stream_id  uuid NOT NULL REFERENCES live_stream (id) ON DELETE CASCADE,
  post_id    uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  position   smallint NOT NULL CHECK (position BETWEEN 0 AND 199),
  shown_at   timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (stream_id, post_id)
);
CREATE INDEX live_look_stream ON live_look (stream_id, position);
ALTER TABLE live_stream
  ADD CONSTRAINT live_stream_current_look FOREIGN KEY (current_look_id) REFERENCES live_look (id) ON DELETE SET NULL;

-- A viewer the host muted in one room.
CREATE TABLE live_mute (
  stream_id  uuid NOT NULL REFERENCES live_stream (id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  muted_by   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (stream_id, account_id)
);

-- One row a minute while live: what auto highlights are picked from.
CREATE TABLE live_pulse (
  stream_id uuid NOT NULL REFERENCES live_stream (id) ON DELETE CASCADE,
  minute    integer NOT NULL CHECK (minute >= 0),
  viewers   integer NOT NULL DEFAULT 0,
  reactions integer NOT NULL DEFAULT 0,
  comments  integer NOT NULL DEFAULT 0,
  PRIMARY KEY (stream_id, minute)
);

-- A clip of a stream: made by the host or picked from the pulses, then posted as a reel.
CREATE TABLE live_highlight (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stream_id   uuid NOT NULL REFERENCES live_stream (id) ON DELETE CASCADE,
  source      text NOT NULL CHECK (source IN ('host', 'auto')),
  start_s     integer NOT NULL CHECK (start_s >= 0),
  end_s       integer NOT NULL,
  caption     text NOT NULL DEFAULT '' CHECK (char_length(caption) <= 500),
  score       integer NOT NULL DEFAULT 0,
  status      text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'ready', 'posting', 'posted', 'failed', 'discarded')),
  clip_object_key text,
  post_id     uuid REFERENCES post (id) ON DELETE SET NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  CHECK (end_s > start_s AND end_s - start_s <= 90)
);
CREATE INDEX live_highlight_stream ON live_highlight (stream_id, created_at);
CREATE UNIQUE INDEX live_highlight_window ON live_highlight (stream_id, start_s, end_s) WHERE status <> 'discarded';
