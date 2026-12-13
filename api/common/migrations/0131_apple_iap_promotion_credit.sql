-- Promotion bought on iOS is an Apple In-App Purchase (R109, guideline 3.1.1):
-- a charge made through it is a provider 'apple_iap' charge whose transaction
-- Apple signed. Apple collects the tax, so such a charge carries no VAT.
SET LOCAL lock_timeout = '10s';

ALTER TABLE ad_charge DROP CONSTRAINT ad_charge_provider_check;
ALTER TABLE ad_charge ADD CONSTRAINT ad_charge_provider_check CHECK (provider IN ('paystack', 'stripe', 'apple_iap'));

-- The transaction behind a charge. A transaction id settles one charge ever.
ALTER TABLE ad_charge
  ADD COLUMN apple_transaction_id text,
  ADD COLUMN apple_original_transaction_id text,
  ADD COLUMN apple_product_id text,
  ADD COLUMN apple_environment text CHECK (apple_environment IN ('Production', 'Sandbox', 'Xcode'));
CREATE UNIQUE INDEX ad_charge_apple_transaction ON ad_charge (apple_transaction_id) WHERE apple_transaction_id IS NOT NULL;
ALTER TABLE ad_charge ADD CONSTRAINT ad_charge_apple_shape CHECK
  (provider = 'apple_iap' OR (apple_transaction_id IS NULL AND apple_product_id IS NULL AND apple_environment IS NULL));

-- How the campaign's budget was first paid: paystack, stripe or apple_iap.
ALTER TABLE ad_campaign ADD COLUMN paid_via text CHECK (paid_via IN ('paystack', 'stripe', 'apple_iap'));
UPDATE ad_campaign c SET paid_via = (
  SELECT ch.provider FROM ad_charge ch WHERE ch.campaign_id = c.id AND ch.kind = 'budget' AND ch.state IN ('held', 'partly_refunded', 'refunded')
  ORDER BY ch.created_at LIMIT 1) WHERE c.paid_at IS NOT NULL;

-- App Store Server Notifications v2, each handled once by its notificationUUID.
CREATE TABLE apple_iap_notification (
  notification_uuid  uuid PRIMARY KEY,
  kind               text NOT NULL,
  subtype            text NOT NULL DEFAULT '',
  transaction_id     text,
  environment        text NOT NULL,
  outcome            text NOT NULL,
  received_at        timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE apple_iap_notification ENABLE ROW LEVEL SECURITY;
ALTER TABLE apple_iap_notification FORCE ROW LEVEL SECURITY;
CREATE POLICY apple_iap_notification_system ON apple_iap_notification USING (app_bypass()) WITH CHECK (app_bypass());

-- A refund or revocation is kept by transaction id even when no charge holds the
-- purchase yet, so a client cannot hand in that transaction later.
CREATE INDEX apple_iap_notification_refunded ON apple_iap_notification (transaction_id) WHERE kind IN ('REFUND', 'REVOKE');

-- Promotion credit (R112): unspent budget of a campaign paid with the App Store
-- is never paid out; it comes back as credit on the designer's account, one
-- balance per currency, spent on the next campaign on any platform.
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

-- Promotion credit debt (R112): when Apple refunds a purchase whose credit was
-- already spent and the campaigns that spent it cannot give it back, the rest is
-- a debt on the account. New promotion purchases wait until it is cleared, and
-- credit that returns later pays it first.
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
