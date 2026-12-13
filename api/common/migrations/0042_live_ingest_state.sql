-- Social set, block 0040-0049: what the live handlers read between provider
-- results (docs/social-contract.md §2). Encoder state comes from live.state
-- ingest_connected and ingest_lost; a push to followers goes out at most once
-- an hour per host (D73).
SET LOCAL lock_timeout = '10s';

ALTER TABLE live_stream
  ADD COLUMN ingest_connected_at   timestamptz,
  ADD COLUMN ingest_lost_at        timestamptz,
  ADD COLUMN followers_notified_at timestamptz,
  ADD COLUMN recording_duration_s  integer CHECK (recording_duration_s >= 0);
CREATE INDEX live_host_pushed ON live_stream (host_id, followers_notified_at) WHERE followers_notified_at IS NOT NULL;
