-- A model's portfolio profile: height and sizes, walks and shoots.
SET LOCAL lock_timeout = '10s';

CREATE TABLE model_profile (
  account_id  uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  headline    text NOT NULL DEFAULT '' CHECK (char_length(headline) <= 80),
  bio         text NOT NULL DEFAULT '' CHECK (char_length(bio) <= 600),
  height_cm   integer CHECK (height_cm BETWEEN 120 AND 230),
  sizes       jsonb NOT NULL DEFAULT '{}',
  city        text NOT NULL DEFAULT '' CHECK (char_length(city) <= 80),
  bookable    boolean NOT NULL DEFAULT true,
  rate_note   text NOT NULL DEFAULT '' CHECK (char_length(rate_note) <= 200),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX model_profile_city ON model_profile (lower(city));
ALTER TABLE model_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE model_profile FORCE ROW LEVEL SECURITY;
CREATE POLICY model_profile_read ON model_profile FOR SELECT USING (true);
CREATE POLICY model_profile_write ON model_profile FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

CREATE TABLE model_portfolio_item (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id   uuid NOT NULL REFERENCES model_profile (account_id) ON DELETE CASCADE,
  kind         text NOT NULL CHECK (kind IN ('walk', 'shoot')),
  title        text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  occurred_on  date NOT NULL,
  event_id     uuid REFERENCES event (id) ON DELETE SET NULL,
  media_id     uuid REFERENCES media (id) ON DELETE SET NULL,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX model_portfolio_account ON model_portfolio_item (account_id, occurred_on DESC, id);
ALTER TABLE model_portfolio_item ENABLE ROW LEVEL SECURITY;
ALTER TABLE model_portfolio_item FORCE ROW LEVEL SECURITY;
CREATE POLICY model_portfolio_read ON model_portfolio_item FOR SELECT USING (true);
CREATE POLICY model_portfolio_write ON model_portfolio_item FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
