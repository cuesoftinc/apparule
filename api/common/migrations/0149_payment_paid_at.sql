-- When the provider says an order was paid (commerce's charge_settled answer), not when we booked it. Empty on every payment booked before
-- commerce sends it: nothing is filled in afterwards, because the booking time is known from payment_outcome.
-- The ALTER waits at most 10 s for a lock: a revision that cannot get it fails to start and the running one keeps serving.
SET LOCAL lock_timeout = '10s';
ALTER TABLE payment ADD COLUMN paid_at timestamptz;
