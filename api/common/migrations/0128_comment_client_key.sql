-- A comment sent with a client key is stored once: a retried send returns the
-- comment already made and moves no count.
SET LOCAL lock_timeout = '10s';

ALTER TABLE comment ADD COLUMN client_key text;

CREATE UNIQUE INDEX comment_client_key ON comment (author_id, client_key) WHERE client_key IS NOT NULL;
