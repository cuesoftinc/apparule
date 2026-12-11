-- A label purchase is written down before the carrier is asked, so a restart between buying and saving
-- never buys twice: the next try looks the purchase up instead (state pending, bought or failed).
SET LOCAL lock_timeout = '10s';

CREATE TABLE shipment_label_intent (
  request_id      uuid PRIMARY KEY REFERENCES request (id) ON DELETE CASCADE,
  idempotency_key text NOT NULL,
  adapter         text NOT NULL DEFAULT '',
  rate_id         text NOT NULL,
  state           text NOT NULL CHECK (state IN ('pending', 'bought', 'failed')),
  -- The carrier's ids of drafts a try bought from, so a lookup can find them.
  tried           text[] NOT NULL DEFAULT '{}',
  label           jsonb,
  attempts        integer NOT NULL DEFAULT 1,
  claimed_at      timestamptz NOT NULL DEFAULT now(),
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (state <> 'bought' OR label IS NOT NULL)
);
ALTER TABLE shipment_label_intent ENABLE ROW LEVEL SECURITY;
ALTER TABLE shipment_label_intent FORCE ROW LEVEL SECURITY;
CREATE POLICY shipment_label_intent_party ON shipment_label_intent
  USING (app_request_visible(request_id)) WITH CHECK (app_request_visible(request_id));
