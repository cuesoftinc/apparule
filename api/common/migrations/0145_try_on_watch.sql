-- A shopper's 3D fit of a post still being made (POST /posts/{id}/try-on/fit answered processing): they may leave Try
-- On, and once the fit is made the captures sweep stores it and sends a try_on_ready notification. polled_at is the
-- last time the fit was asked for (or a sweep claimed it); while the app keeps asking, the sweep leaves the watch alone.
-- notified_at is set once the shopper has the fit, told by the notice or received in the app: the row stays, so a late
-- ask for the same fit (measures_hash) does not watch it again and nobody is told twice. A watch, done or not, is
-- dropped an hour after it started.
-- The CREATE waits at most 10 s for a lock: a revision that cannot get it fails to start and the running one keeps
-- serving.
SET LOCAL lock_timeout = '10s';

CREATE TABLE try_on_watch (
  account_id    uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id       uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  measures_hash text NOT NULL CHECK (char_length(measures_hash) BETWEEN 8 AND 128),
  created_at    timestamptz NOT NULL DEFAULT now(),
  polled_at     timestamptz NOT NULL DEFAULT now(),
  notified_at   timestamptz,
  PRIMARY KEY (account_id, post_id)
);
CREATE INDEX try_on_watch_due ON try_on_watch (polled_at) WHERE notified_at IS NULL;
CREATE INDEX try_on_watch_created ON try_on_watch (created_at);

ALTER TABLE try_on_watch ENABLE ROW LEVEL SECURITY;
ALTER TABLE try_on_watch FORCE ROW LEVEL SECURITY;
CREATE POLICY try_on_watch_owner ON try_on_watch USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
