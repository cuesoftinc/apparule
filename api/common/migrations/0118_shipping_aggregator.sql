-- Shipping through an aggregator (R123): the adapter that issued a shipment is kept
-- apart from the courier's name, so label, tracking and webhooks route to the adapter;
-- the label's invoice, the carrier's tracking page and the label's file type; the
-- customs contents type and incoterm; and when a shipment was last polled.
SET LOCAL lock_timeout = '10s';

ALTER TABLE shipment ADD COLUMN adapter text;
ALTER TABLE shipment ADD COLUMN invoice_url text;
ALTER TABLE shipment ADD COLUMN tracking_url text;
ALTER TABLE shipment ADD COLUMN label_format text;
ALTER TABLE shipment ADD COLUMN contents_type text NOT NULL DEFAULT 'merchandise'
  CHECK (contents_type IN ('merchandise', 'gift', 'sample', 'returned_goods', 'documents', 'other'));
ALTER TABLE shipment ADD COLUMN incoterm text NOT NULL DEFAULT 'DAP' CHECK (incoterm IN ('DAP', 'DDP'));
ALTER TABLE shipment ADD COLUMN polled_at timestamptz;

-- Until now carrier held the adapter's name (fake, dhl or terminal).
UPDATE shipment SET adapter = carrier WHERE carrier IS NOT NULL;

DROP INDEX shipment_open;
CREATE INDEX shipment_open ON shipment ((coalesce(polled_at, updated_at)))
  WHERE status IN ('label_created', 'in_transit', 'out_for_delivery', 'exception');
