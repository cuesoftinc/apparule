-- Social set, block 0050-0059: ad charges, receipts and the ledger accounts
-- ad_escrow, ad_revenue and ad_refund (D76). Every ad outcome still sums to
-- zero (the existing trigger groups by outcome_id) and the hourly reconciliation
-- covers it. References are prefixed adc_.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

CREATE TABLE ad_charge (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id         uuid NOT NULL REFERENCES ad_campaign (id),
  -- budget is the whole budget up front; top_up is a later increase (a second charge).
  kind                text NOT NULL DEFAULT 'budget' CHECK (kind IN ('budget', 'top_up')),
  provider            text NOT NULL CHECK (provider IN ('paystack', 'stripe')),
  reference           text NOT NULL UNIQUE CHECK (reference LIKE 'adc\_%'),
  provider_ref        text,
  amount_minor        bigint NOT NULL CHECK (amount_minor > 0),
  currency            char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  state               text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'held', 'refunded', 'partly_refunded', 'failed')),
  refunded_minor      bigint NOT NULL DEFAULT 0 CHECK (refunded_minor >= 0 AND refunded_minor <= amount_minor),
  idempotency_key     text,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ad_charge_campaign ON ad_charge (campaign_id, created_at);
CREATE UNIQUE INDEX ad_charge_idem ON ad_charge (campaign_id, idempotency_key) WHERE idempotency_key IS NOT NULL;
ALTER TABLE ad_charge ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_charge FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_charge_owner ON ad_charge USING (app_campaign_visible(campaign_id)) WITH CHECK (app_campaign_visible(campaign_id));

-- APR-AD-<yyyymm>-<sequence>, amount without tax (D76).
CREATE SEQUENCE ad_receipt_seq START 1;
CREATE TABLE ad_receipt (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  number       text NOT NULL UNIQUE DEFAULT ('APR-AD-' || to_char(now(), 'YYYYMM') || '-' || lpad(nextval('ad_receipt_seq')::text, 5, '0')),
  campaign_id  uuid NOT NULL REFERENCES ad_campaign (id),
  charge_id    uuid NOT NULL UNIQUE REFERENCES ad_charge (id),
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency     char(3) NOT NULL,
  issued_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ad_receipt_campaign ON ad_receipt (campaign_id, issued_at DESC);
ALTER TABLE ad_receipt ENABLE ROW LEVEL SECURITY;
ALTER TABLE ad_receipt FORCE ROW LEVEL SECURITY;
CREATE POLICY ad_receipt_owner ON ad_receipt USING (app_campaign_visible(campaign_id)) WITH CHECK (app_bypass());

-- A ledger line belongs to an order or to a campaign.
ALTER TABLE ledger_entry DROP CONSTRAINT ledger_entry_account_check;
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_account_check CHECK (account IN
  ('customer_funds', 'escrow', 'platform_fee', 'designer_payable', 'refund', 'ad_escrow', 'ad_revenue', 'ad_refund'));
ALTER TABLE ledger_entry ALTER COLUMN request_id DROP NOT NULL;
ALTER TABLE ledger_entry ADD COLUMN campaign_id uuid REFERENCES ad_campaign (id);
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_one_owner CHECK ((request_id IS NULL) <> (campaign_id IS NULL));
CREATE INDEX ledger_entry_campaign ON ledger_entry (campaign_id) WHERE campaign_id IS NOT NULL;
ALTER TABLE payment_outcome ADD COLUMN campaign_id uuid;
