-- A published row is settled once a settle of its consumer has answered after
-- the row was published; the settle pass re-wakes consumers of the rest.
-- The ALTER waits at most 10 s for a lock: a revision that cannot get it fails
-- to start and the running one keeps serving.
SET LOCAL lock_timeout = '10s';
-- The outbox is under FORCE ROW LEVEL SECURITY: without the bypass the backfill sees no rows.
SELECT set_config('app.bypass_rls', 'on', true);
ALTER TABLE outbox ADD COLUMN settled_at timestamptz;
UPDATE outbox SET settled_at = published_at WHERE published_at IS NOT NULL;
CREATE INDEX outbox_unsettled ON outbox (id) WHERE published_at IS NOT NULL AND settled_at IS NULL;
