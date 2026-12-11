-- Discover filters by category in SQL (R120): an index on the tags, and the time a post's tagging was queued so it is queued once.
SET LOCAL lock_timeout = '10s';

ALTER TABLE post ADD COLUMN tag_requested_at timestamptz;

CREATE INDEX post_style_tags_gin ON post USING gin (style_tags);
