-- Cross-border shipping (R48): the designer's ship-from address, one shipment
-- per order (rates, customs, label, tracking), its carrier events, and the
-- shipping share of a payment so the designer's fee and payout never touch it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE designer_profile ADD COLUMN ship_from jsonb;

ALTER TABLE payment ADD COLUMN shipping_cents bigint NOT NULL DEFAULT 0 CHECK (shipping_cents >= 0);
ALTER TABLE payment_attempt ADD COLUMN shipping_cents bigint NOT NULL DEFAULT 0 CHECK (shipping_cents >= 0);

ALTER TABLE ledger_entry DROP CONSTRAINT ledger_entry_account_check;
ALTER TABLE ledger_entry ADD CONSTRAINT ledger_entry_account_check CHECK (account IN
  ('customer_funds', 'escrow', 'platform_fee', 'designer_payable', 'refund', 'ad_escrow', 'ad_revenue', 'ad_refund', 'vat_payable', 'shipping_payable'));

CREATE TABLE shipment (
  request_id      uuid PRIMARY KEY REFERENCES request (id) ON DELETE CASCADE,
  ship_from       jsonb NOT NULL,
  ship_to         jsonb NOT NULL,
  parcel          jsonb NOT NULL,
  customs         jsonb NOT NULL DEFAULT '[]',
  international   boolean NOT NULL,
  currency        char(3) NOT NULL,
  rates           jsonb NOT NULL DEFAULT '[]',
  selected        jsonb,
  carrier         text,
  carrier_ref     text,
  tracking_number text,
  label_url       text,
  label_cents     bigint,
  status          text NOT NULL DEFAULT 'quoted' CHECK (status IN
    ('quoted', 'selected', 'label_created', 'in_transit', 'out_for_delivery', 'delivered', 'exception', 'returned')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (selected IS NULL OR status <> 'quoted')
);
CREATE INDEX shipment_tracking ON shipment (tracking_number) WHERE tracking_number IS NOT NULL;
CREATE INDEX shipment_open ON shipment (updated_at) WHERE status IN ('label_created', 'in_transit', 'out_for_delivery', 'exception');
ALTER TABLE shipment ENABLE ROW LEVEL SECURITY;
ALTER TABLE shipment FORCE ROW LEVEL SECURITY;
CREATE POLICY shipment_party ON shipment USING (app_request_visible(request_id)) WITH CHECK (app_request_visible(request_id));

CREATE TABLE shipment_event (
  id          bigserial PRIMARY KEY,
  request_id  uuid NOT NULL REFERENCES request (id) ON DELETE CASCADE,
  event_key   text NOT NULL,
  status      text NOT NULL,
  description text NOT NULL DEFAULT '',
  location    text NOT NULL DEFAULT '',
  occurred_at timestamptz NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (request_id, event_key)
);
CREATE INDEX shipment_event_request ON shipment_event (request_id, occurred_at);
ALTER TABLE shipment_event ENABLE ROW LEVEL SECURITY;
ALTER TABLE shipment_event FORCE ROW LEVEL SECURITY;
CREATE POLICY shipment_event_party ON shipment_event USING (app_request_visible(request_id)) WITH CHECK (app_request_visible(request_id));
