-- Post detail block 0061: comment replies, comment likes and a post share count.
SET LOCAL lock_timeout = '10s';

ALTER TABLE comment ADD COLUMN parent_id uuid REFERENCES comment (id) ON DELETE CASCADE;
CREATE INDEX comment_parent ON comment (parent_id) WHERE parent_id IS NOT NULL;

CREATE TABLE comment_like (
	comment_id uuid NOT NULL REFERENCES comment (id) ON DELETE CASCADE,
	account_id uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
	created_at timestamptz NOT NULL DEFAULT now(),
	PRIMARY KEY (comment_id, account_id)
);

ALTER TABLE post ADD COLUMN share_count integer NOT NULL DEFAULT 0 CHECK (share_count >= 0);
