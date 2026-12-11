-- A designer or organiser books a model for a date range.
SET LOCAL lock_timeout = '10s';

CREATE TABLE model_booking (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  model_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  requester_id      uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  event_id          uuid REFERENCES event (id) ON DELETE SET NULL,
  starts_on         date NOT NULL,
  ends_on           date NOT NULL,
  note              text NOT NULL DEFAULT '' CHECK (char_length(note) <= 500),
  rate_offer_minor  bigint CHECK (rate_offer_minor IS NULL OR rate_offer_minor >= 0),
  currency          text CHECK (currency IS NULL OR currency ~ '^[A-Z]{3}$'),
  state             text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'accepted', 'declined', 'cancelled')),
  created_at        timestamptz NOT NULL DEFAULT now(),
  responded_at      timestamptz,
  CHECK (ends_on >= starts_on),
  CHECK ((rate_offer_minor IS NULL) = (currency IS NULL))
);
CREATE INDEX model_booking_model ON model_booking (model_account_id, state, starts_on);
CREATE INDEX model_booking_requester ON model_booking (requester_id, state, starts_on);
ALTER TABLE model_booking ENABLE ROW LEVEL SECURITY;
ALTER TABLE model_booking FORCE ROW LEVEL SECURITY;
CREATE POLICY model_booking_party ON model_booking USING (app_account_visible(model_account_id) OR app_account_visible(requester_id))
  WITH CHECK (app_account_visible(model_account_id) OR app_account_visible(requester_id));
