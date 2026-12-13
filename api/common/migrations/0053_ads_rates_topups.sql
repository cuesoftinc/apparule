-- Social set, block 0050-0059: exchange rates behind the derived rate-card rows
-- (D75), a top-up awaiting payment, and the verification throttle of ad charges
-- (the same shape as order payments).
SET LOCAL lock_timeout = '10s';

-- Indicative rates until the daily exchange rate lands (C37): naira per one
-- whole unit of the currency. A derived rate-card price is rounded up to the
-- currency's smallest unit and stored as a row of ad_rate_card.
CREATE TABLE ad_fx_rate (
  currency       char(3) PRIMARY KEY CHECK (currency ~ '^[A-Z]{3}$'),
  ngn_per_unit   numeric(18, 6) NOT NULL CHECK (ngn_per_unit > 0),
  as_of          timestamptz NOT NULL DEFAULT now()
);
INSERT INTO ad_fx_rate (currency, ngn_per_unit) VALUES
  ('GHS', 140), ('KES', 12), ('ZAR', 87), ('XOF', 2.66), ('AED', 422), ('KRW', 1.12), ('JPY', 10.3);

-- A higher budget on a live campaign waits here until its top-up charge settles.
ALTER TABLE ad_campaign
  ADD COLUMN pending_budget_minor bigint CHECK (pending_budget_minor > 0),
  ADD COLUMN ended_reason text CHECK (ended_reason IN ('schedule', 'advertiser', 'post_deleted', 'staff'));

ALTER TABLE ad_charge ADD COLUMN last_verification_at timestamptz;
CREATE INDEX ad_charge_pending ON ad_charge (created_at) WHERE state = 'pending';
