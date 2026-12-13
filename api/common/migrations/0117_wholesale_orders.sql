-- Wholesale orders with size runs and sample requests between a verified buyer and a designer.
-- No money moves here: an order is a request the designer accepts, adjusts or declines.
SET LOCAL lock_timeout = '10s';

CREATE TABLE wholesale_order (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  buyer_id         uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  designer_id      uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  designer_account uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  inquiry_id       uuid REFERENCES wholesale_inquiry (id) ON DELETE SET NULL,
  state            text NOT NULL DEFAULT 'requested' CHECK (state IN ('requested', 'accepted', 'declined', 'cancelled', 'fulfilled')),
  currency         text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  note             text NOT NULL DEFAULT '' CHECK (char_length(note) <= 1000),
  decision_note    text NOT NULL DEFAULT '' CHECK (char_length(decision_note) <= 500),
  lead_time_days   integer CHECK (lead_time_days IS NULL OR lead_time_days BETWEEN 1 AND 365),
  created_at       timestamptz NOT NULL DEFAULT now(),
  decided_at       timestamptz,
  fulfilled_at     timestamptz,
  cancelled_at     timestamptz,
  updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX wholesale_order_buyer ON wholesale_order (buyer_id, created_at DESC);
CREATE INDEX wholesale_order_designer ON wholesale_order (designer_account, state, created_at DESC);
ALTER TABLE wholesale_order ENABLE ROW LEVEL SECURITY;
ALTER TABLE wholesale_order FORCE ROW LEVEL SECURITY;
CREATE POLICY wholesale_order_party ON wholesale_order USING (app_account_visible(buyer_id) OR app_account_visible(designer_account))
  WITH CHECK (app_account_visible(buyer_id) OR app_account_visible(designer_account));

CREATE TABLE wholesale_order_line (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id                  uuid NOT NULL REFERENCES wholesale_order (id) ON DELETE CASCADE,
  post_id                   uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  size_label                text NOT NULL CHECK (char_length(size_label) BETWEEN 1 AND 20),
  quantity                  integer NOT NULL CHECK (quantity BETWEEN 1 AND 100000),
  unit_price_minor          bigint NOT NULL CHECK (unit_price_minor > 0),
  accepted_unit_price_minor bigint CHECK (accepted_unit_price_minor IS NULL OR accepted_unit_price_minor > 0),
  UNIQUE (order_id, post_id, size_label)
);
CREATE INDEX wholesale_order_line_order ON wholesale_order_line (order_id);
ALTER TABLE wholesale_order_line ENABLE ROW LEVEL SECURITY;
ALTER TABLE wholesale_order_line FORCE ROW LEVEL SECURITY;
CREATE POLICY wholesale_order_line_party ON wholesale_order_line
  USING (EXISTS (SELECT 1 FROM wholesale_order o WHERE o.id = order_id AND (app_account_visible(o.buyer_id) OR app_account_visible(o.designer_account))))
  WITH CHECK (EXISTS (SELECT 1 FROM wholesale_order o WHERE o.id = order_id AND (app_account_visible(o.buyer_id) OR app_account_visible(o.designer_account))));

CREATE TABLE sample_request (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  buyer_id         uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  designer_id      uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  designer_account uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id          uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  size_label       text NOT NULL CHECK (char_length(size_label) BETWEEN 1 AND 20),
  state            text NOT NULL DEFAULT 'requested' CHECK (state IN ('requested', 'approved', 'shipped', 'declined')),
  note             text NOT NULL DEFAULT '' CHECK (char_length(note) <= 500),
  decision_note    text NOT NULL DEFAULT '' CHECK (char_length(decision_note) <= 500),
  created_at       timestamptz NOT NULL DEFAULT now(),
  decided_at       timestamptz,
  shipped_at       timestamptz
);
CREATE INDEX sample_request_buyer ON sample_request (buyer_id, created_at DESC);
CREATE INDEX sample_request_designer ON sample_request (designer_account, state, created_at DESC);
ALTER TABLE sample_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE sample_request FORCE ROW LEVEL SECURITY;
CREATE POLICY sample_request_party ON sample_request USING (app_account_visible(buyer_id) OR app_account_visible(designer_account))
  WITH CHECK (app_account_visible(buyer_id) OR app_account_visible(designer_account));
