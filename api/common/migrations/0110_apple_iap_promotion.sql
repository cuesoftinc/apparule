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
