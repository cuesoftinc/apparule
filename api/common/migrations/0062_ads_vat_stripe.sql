-- Ad sales carry VAT on top of the budget (C67): the rate and its reason are
-- frozen on the campaign when it is made; each charge and receipt carries the
-- VAT it collected. A Stripe checkout keeps the hosted page's address.
SET LOCAL lock_timeout = '10s';

ALTER TABLE ad_campaign ADD COLUMN vat_rate_bps integer NOT NULL DEFAULT 0 CHECK (vat_rate_bps BETWEEN 0 AND 10000);
ALTER TABLE ad_campaign ADD COLUMN vat_reason text NOT NULL DEFAULT '';

ALTER TABLE ad_charge ADD COLUMN vat_minor bigint NOT NULL DEFAULT 0 CHECK (vat_minor >= 0);
ALTER TABLE ad_charge ADD COLUMN vat_rate_bps integer NOT NULL DEFAULT 0;
ALTER TABLE ad_charge ADD COLUMN vat_reason text NOT NULL DEFAULT '';
ALTER TABLE ad_charge ADD COLUMN checkout_url text;
ALTER TABLE ad_charge ADD COLUMN provider_session text;

ALTER TABLE ad_receipt ADD COLUMN vat_minor bigint NOT NULL DEFAULT 0 CHECK (vat_minor >= 0);
ALTER TABLE ad_receipt ADD COLUMN vat_rate_bps integer NOT NULL DEFAULT 0;
ALTER TABLE ad_receipt ADD COLUMN vat_reason text NOT NULL DEFAULT '';

ALTER TABLE ledger_entry DROP CONSTRAINT ledger_entry_account_check;
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_account_check CHECK (account IN
  ('customer_funds', 'escrow', 'platform_fee', 'designer_payable', 'refund', 'ad_escrow', 'ad_revenue', 'ad_refund', 'vat_payable'));

-- What a viewer lets ads use to pick them (the Ad Why controls).
CREATE TABLE ad_preference (
  account_id   uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  use_follows  boolean NOT NULL DEFAULT true,
  use_location boolean NOT NULL DEFAULT true,
  updated_at   timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE ad_preference ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_preference FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_preference_owner ON ad_preference USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
