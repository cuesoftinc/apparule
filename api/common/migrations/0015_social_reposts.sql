-- Social set, block 0012-0019: Repost after comment on posts and Reels (C43,
-- data-model.md §7.9). The count moves in the same transaction as the row (S-10).
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ADD COLUMN repost_count integer NOT NULL DEFAULT 0 CHECK (repost_count >= 0);

CREATE TABLE repost (
  post_id     uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, account_id)
);
CREATE INDEX repost_account ON repost (account_id, created_at DESC);
