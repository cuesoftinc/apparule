-- One row per failed verify at the store review address, kept a day: the count of these, over every client binding,
-- switches the fixed review code off (flows/auth.md "Store review sign-in"). Rows are append-only, so a client that
-- asks for fresh codes cannot reset what it already guessed.
CREATE TABLE review_signin_failure (
  id         bigserial PRIMARY KEY,
  email      text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX review_signin_failure_email ON review_signin_failure (email, created_at DESC);
ALTER TABLE review_signin_failure ENABLE ROW LEVEL SECURITY;
ALTER TABLE review_signin_failure FORCE ROW LEVEL SECURITY;
CREATE POLICY review_signin_failure_system ON review_signin_failure USING (app_bypass()) WITH CHECK (app_bypass());
