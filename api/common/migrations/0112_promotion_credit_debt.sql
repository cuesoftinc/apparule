-- Promotion credit debt (R112): when Apple refunds a purchase whose credit was
-- already spent and the campaigns that spent it cannot give it back, the rest is
-- a debt on the account. New promotion purchases wait until it is cleared, and
-- credit that returns later pays it first.
SET LOCAL lock_timeout = '10s';

CREATE TABLE ad_credit_debt (
  account_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  currency   char(3) NOT NULL,
  owed_minor bigint NOT NULL DEFAULT 0 CHECK (owed_minor >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, currency)
);
ALTER TABLE ad_credit_debt ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_credit_debt FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_credit_debt_read ON ad_credit_debt FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY ad_credit_debt_system ON ad_credit_debt USING (app_bypass()) WITH CHECK (app_bypass());

-- Every change of a debt, each once by its outcome id: opened when Apple takes
-- back spent credit, paid when returning credit covers it.
CREATE TABLE ad_credit_debt_entry (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  currency     char(3) NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor <> 0),
  kind         text NOT NULL CHECK (kind IN ('opened', 'paid')),
  campaign_id  uuid REFERENCES ad_campaign (id) ON DELETE SET NULL,
  outcome_id   uuid NOT NULL UNIQUE,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ad_credit_debt_entry_account ON ad_credit_debt_entry (account_id, created_at DESC);
ALTER TABLE ad_credit_debt_entry ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_credit_debt_entry FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_credit_debt_entry_read ON ad_credit_debt_entry FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY ad_credit_debt_entry_system ON ad_credit_debt_entry USING (app_bypass()) WITH CHECK (app_bypass());

-- Returning credit that pays a debt leaves the balance as a debt_paid entry.
ALTER TABLE ad_credit_entry DROP CONSTRAINT ad_credit_entry_kind_check;
ALTER TABLE ad_credit_entry ADD CONSTRAINT ad_credit_entry_kind_check CHECK (kind IN ('issued', 'applied', 'clawed_back', 'debt_paid'));
