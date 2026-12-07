-- Social set, block 0012-0019: a share is one row per account and post, so the
-- count cannot be pushed up by repeating the call (security review 19). The
-- count moves in the same transaction as the row (S-10); shares counted before
-- this migration keep their number.
SET LOCAL lock_timeout = '10s';

CREATE TABLE post_share (
  post_id     uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, account_id)
);
CREATE INDEX post_share_account ON post_share (account_id, created_at DESC);
