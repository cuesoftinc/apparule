-- Post counters block 0066: a post carries save_count, kept in the same
-- transaction as the post_save row like like_count and share_count (S-10);
-- saves made before this migration are counted from the rows.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ADD COLUMN save_count integer NOT NULL DEFAULT 0 CHECK (save_count >= 0);
UPDATE post SET save_count = (SELECT count(*) FROM post_save s WHERE s.post_id = post.id);
