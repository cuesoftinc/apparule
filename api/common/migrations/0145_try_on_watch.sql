-- A shopper's 3D fit of a post still being made (POST /posts/{id}/try-on/fit answered processing): they may leave Try
-- On, and once the fit is made the captures sweep stores it and sends a try_on_ready notification. polled_at is the
-- last time the fit was asked for; while the app keeps asking, the sweep leaves the watch alone. A fit the app receives
-- itself ends the watch without a notification, and a watch older than an hour is dropped.
CREATE TABLE try_on_watch (
  account_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id    uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  polled_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, post_id)
);
CREATE INDEX try_on_watch_polled ON try_on_watch (polled_at);

ALTER TABLE try_on_watch ENABLE ROW LEVEL SECURITY;
ALTER TABLE try_on_watch FORCE ROW LEVEL SECURITY;
CREATE POLICY try_on_watch_owner ON try_on_watch USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
