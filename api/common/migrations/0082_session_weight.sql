-- R38: the optional weight a person types beside their height for a capture.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE measurement_session
  ADD COLUMN input_weight_kg numeric(4, 1) CHECK (input_weight_kg BETWEEN 25 AND 300);
