-- The 3D body build a customer last asked for (GET /me/body): building until api/segmentation answers, failed with its reason.
-- A finished build is the mesh in storage, so the row is deleted when it lands.
SET LOCAL lock_timeout = '10s';

CREATE TABLE body_build (
  customer_id   uuid PRIMARY KEY REFERENCES customer (id) ON DELETE CASCADE,
  account_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  key           text NOT NULL CHECK (char_length(key) BETWEEN 1 AND 200),
  status        text NOT NULL CHECK (status IN ('building', 'failed')),
  reason        text CHECK (char_length(reason) <= 200),
  requested_at  timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE body_build ENABLE ROW LEVEL SECURITY;
ALTER TABLE body_build FORCE ROW LEVEL SECURITY;
CREATE POLICY body_build_owner ON body_build USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
