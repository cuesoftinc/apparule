-- A designer's connected Cueprise store: the storefront API they sell ready-made items from.
SET LOCAL lock_timeout = '10s';

CREATE TABLE cueprise_store (
  designer_id    uuid PRIMARY KEY REFERENCES designer_profile (id) ON DELETE CASCADE,
  api_url        text NOT NULL CHECK (char_length(api_url) <= 200),
  storefront_url text NOT NULL CHECK (char_length(storefront_url) <= 200),
  name           text NOT NULL DEFAULT '' CHECK (char_length(name) <= 80),
  logo_url       text NOT NULL DEFAULT '' CHECK (char_length(logo_url) <= 400),
  connected_at   timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE cueprise_store ENABLE ROW LEVEL SECURITY;
ALTER TABLE cueprise_store FORCE ROW LEVEL SECURITY;
CREATE POLICY cueprise_store_read ON cueprise_store FOR SELECT USING (true);
CREATE POLICY cueprise_store_write ON cueprise_store FOR ALL
  USING (app_bypass() OR EXISTS (
    SELECT 1 FROM designer_profile d WHERE d.id = designer_id AND d.account_id = app_account()))
  WITH CHECK (app_bypass() OR EXISTS (
    SELECT 1 FROM designer_profile d WHERE d.id = designer_id AND d.account_id = app_account()));
