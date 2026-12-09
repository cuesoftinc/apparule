-- A checkout that failed or expired releases its hold on the rate and address;
-- a label that costs other than the rate paid books the difference.
SET LOCAL lock_timeout = '10s';

ALTER TABLE payment ADD COLUMN abandoned_at timestamptz;
ALTER TABLE shipment ADD COLUMN labelled_at timestamptz;
-- What a checkout was started for: a charge settles only if the order still matches it.
ALTER TABLE payment_attempt ADD COLUMN fingerprint text;

ALTER TABLE ledger_entry DROP CONSTRAINT ledger_entry_account_check;
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_account_check CHECK (account IN
  ('customer_funds', 'escrow', 'platform_fee', 'designer_payable', 'refund', 'ad_escrow', 'ad_revenue', 'ad_refund', 'vat_payable', 'shipping_payable', 'shipping_variance'));
