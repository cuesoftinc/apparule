-- Promotion credit (R112): unspent budget of a campaign paid with the App Store
-- is never paid out; it comes back as credit on the designer's account, one
-- balance per currency, spent on the next campaign on any platform.
SET LOCAL lock_timeout = '10s';

CREATE TABLE ad_credit (
  account_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  currency      char(3) NOT NULL,
  balance_minor bigint NOT NULL DEFAULT 0 CHECK (balance_minor >= 0),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, currency)
);
ALTER TABLE ad_credit ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_credit FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_credit_read ON ad_credit FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY ad_credit_system ON ad_credit USING (app_bypass()) WITH CHECK (app_bypass());

-- An account's deletion takes its credit with it: credit is never paid out.
-- Every change of a balance, each once by its outcome id: issued when a campaign
-- ends with budget left, applied when a campaign is paid with it, clawed_back when
-- Apple takes back a purchase whose unspent budget was already credited.
CREATE TABLE ad_credit_entry (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  currency     char(3) NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor <> 0),
  kind         text NOT NULL CHECK (kind IN ('issued', 'applied', 'clawed_back')),
  campaign_id  uuid REFERENCES ad_campaign (id) ON DELETE SET NULL,
  charge_id    uuid REFERENCES ad_charge (id) ON DELETE SET NULL,
  outcome_id   uuid NOT NULL UNIQUE,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ad_credit_entry_account ON ad_credit_entry (account_id, created_at DESC);
ALTER TABLE ad_credit_entry ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_credit_entry FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_credit_entry_read ON ad_credit_entry FOR SELECT USING (app_account_visible(account_id));
CREATE POLICY ad_credit_entry_system ON ad_credit_entry USING (app_bypass()) WITH CHECK (app_bypass());

ALTER TABLE ledger_entry DROP CONSTRAINT ledger_entry_account_check;
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_account_check CHECK (account IN
  ('customer_funds', 'escrow', 'platform_fee', 'designer_payable', 'refund', 'ad_escrow', 'ad_revenue', 'ad_refund', 'vat_payable', 'shipping_payable', 'shipping_variance', 'insurance_payable', 'ad_credit'));

-- A charge paid with credit has provider 'promo_credit'. A cash charge may carry
-- credit_minor: the part of the budget the credit pays, taken when the cash settles.
-- credited_minor is what came back from the charge as credit.
ALTER TABLE ad_charge DROP CONSTRAINT ad_charge_provider_check;
ALTER TABLE ad_charge ADD CONSTRAINT ad_charge_provider_check CHECK (provider IN ('paystack', 'stripe', 'apple_iap', 'promo_credit'));
ALTER TABLE ad_charge
  ADD COLUMN credit_minor bigint NOT NULL DEFAULT 0 CHECK (credit_minor >= 0),
  ADD COLUMN credited_minor bigint NOT NULL DEFAULT 0 CHECK (credited_minor >= 0);
ALTER TABLE ad_campaign DROP CONSTRAINT ad_campaign_paid_via_check;
ALTER TABLE ad_campaign ADD CONSTRAINT ad_campaign_paid_via_check CHECK (paid_via IN ('paystack', 'stripe', 'apple_iap', 'promo_credit'));

-- The credit a receipt's charge also used, beside the cash it took.
ALTER TABLE ad_receipt ADD COLUMN credit_minor bigint NOT NULL DEFAULT 0 CHECK (credit_minor >= 0);
