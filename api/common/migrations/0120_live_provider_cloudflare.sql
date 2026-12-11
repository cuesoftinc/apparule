-- The live.state contract names four providers; the column took two.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE live_stream DROP CONSTRAINT live_stream_provider_check;
ALTER TABLE live_stream ADD CONSTRAINT live_stream_provider_check
  CHECK (provider IN ('gcp', 'mediamtx', 'cloudflare', 'fake'));
