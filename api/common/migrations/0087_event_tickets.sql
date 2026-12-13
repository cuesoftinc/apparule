-- Ticketing for organiser and designer events: tiers, orders (test-mode payments only) and tickets.
SET LOCAL lock_timeout = '10s';

CREATE TABLE event_ticket_tier (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id     uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
  price_minor  bigint NOT NULL CHECK (price_minor >= 0),
  currency     text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  quantity     integer NOT NULL CHECK (quantity > 0),
  sold         integer NOT NULL DEFAULT 0 CHECK (sold >= 0 AND sold <= quantity),
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX event_ticket_tier_event ON event_ticket_tier (event_id, created_at);

CREATE TABLE ticket_order (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id     uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  tier_id      uuid NOT NULL REFERENCES event_ticket_tier (id) ON DELETE CASCADE,
  buyer_id     uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  quantity     integer NOT NULL CHECK (quantity BETWEEN 1 AND 6),
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  currency     text NOT NULL,
  status       text NOT NULL CHECK (status IN ('pending', 'paid', 'failed', 'refunded')),
  reference    text NOT NULL UNIQUE,
  provider     text NOT NULL CHECK (provider IN ('free', 'paystack', 'stripe')),
  checkout_url text,
  provider_session text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  paid_at      timestamptz
);
CREATE INDEX ticket_order_buyer ON ticket_order (buyer_id, created_at DESC);
CREATE INDEX ticket_order_event ON ticket_order (event_id, status);
CREATE INDEX ticket_order_tier_pending ON ticket_order (tier_id, created_at) WHERE status = 'pending';
ALTER TABLE ticket_order ENABLE ROW LEVEL SECURITY;
ALTER TABLE ticket_order FORCE ROW LEVEL SECURITY;
-- The buyer reads and writes theirs; the host's sales read goes through the service (bypass).
CREATE POLICY ticket_order_buyer ON ticket_order USING (app_account_visible(buyer_id)) WITH CHECK (app_account_visible(buyer_id));

CREATE TABLE ticket (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id    uuid NOT NULL REFERENCES ticket_order (id) ON DELETE CASCADE,
  event_id    uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  buyer_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  code        text NOT NULL UNIQUE,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ticket_buyer ON ticket (buyer_id, created_at DESC);
CREATE INDEX ticket_order_id ON ticket (order_id);
ALTER TABLE ticket ENABLE ROW LEVEL SECURITY;
ALTER TABLE ticket FORCE ROW LEVEL SECURITY;
CREATE POLICY ticket_buyer ON ticket USING (app_account_visible(buyer_id)) WITH CHECK (app_account_visible(buyer_id));
