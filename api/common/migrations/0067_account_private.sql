-- A private account's posts are not readable without signing in: the public
-- permalink (GET /posts/{id} and its comments) answers 404 for them.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN is_private boolean NOT NULL DEFAULT false;
