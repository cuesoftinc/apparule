-- migrate: no-transaction
-- The publisher's queue index leaves out parked rows; built and dropped
-- concurrently so the outbox is never locked against writes.
CREATE INDEX CONCURRENTLY IF NOT EXISTS outbox_unsent_live ON outbox (id) WHERE published_at IS NULL AND dead_at IS NULL;
DROP INDEX CONCURRENTLY IF EXISTS outbox_unsent;
