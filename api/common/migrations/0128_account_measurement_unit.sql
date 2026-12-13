-- The length unit the account reads measurements in (cm or in); null until it picks one. The measurements PDF is written in it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN measurement_unit text CHECK (measurement_unit IN ('cm', 'in'));
