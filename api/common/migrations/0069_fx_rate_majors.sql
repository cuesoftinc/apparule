-- Exchange rates block 0069: the dollar, pound and euro join the indicative
-- naira rates (C37), so GET /fx-rates converts a price for every currency the
-- app shows; their ad prices stay their own rate-card rows.
SET LOCAL lock_timeout = '10s';

INSERT INTO ad_fx_rate (currency, ngn_per_unit) VALUES
  ('USD', 1500), ('GBP', 1650), ('EUR', 1400)
ON CONFLICT (currency) DO NOTHING;
