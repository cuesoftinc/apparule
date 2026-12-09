-- Social set, block 0012-0019: reports filed before the queue gained a review
-- target (D86) take the 24 hour default, so the queue sorts every open report.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

UPDATE report SET due_at = created_at + interval '24 hours' WHERE due_at IS NULL;
