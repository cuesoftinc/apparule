-- The live.state contract names four providers; the column took two.
ALTER TABLE live_stream DROP CONSTRAINT live_stream_provider_check;
ALTER TABLE live_stream ADD CONSTRAINT live_stream_provider_check CHECK (provider IN ('gcp', 'mediamtx', 'cloudflare', 'fake'));
