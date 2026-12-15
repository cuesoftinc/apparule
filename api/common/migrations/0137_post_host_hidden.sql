-- A host hides a live replay from viewers without deleting it (api.md, PUT /posts/{id}/hidden).
-- hidden_at stays moderation's: staff hiding is not undone by the host.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ADD COLUMN host_hidden_at timestamptz;
