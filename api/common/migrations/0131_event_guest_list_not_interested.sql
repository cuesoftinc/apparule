-- An event's host chooses whether people who hold a ticket or an RSVP may see who else is coming (off by default),
-- and a viewer's "Not interested" on a post is stored per viewer to hide it and lower similar looks in For You.
SET LOCAL lock_timeout = '10s';

ALTER TABLE event ADD COLUMN guest_list_visible boolean NOT NULL DEFAULT false;

-- The designer and style tags are copied at the moment of the tap, so the signal outlives edits to the post.
CREATE TABLE post_not_interested (
  account_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id      uuid NOT NULL REFERENCES post (id) ON DELETE CASCADE,
  designer_id  uuid NOT NULL,
  style_tags   text[] NOT NULL DEFAULT '{}',
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, post_id)
);
CREATE INDEX post_not_interested_recent ON post_not_interested (account_id, created_at DESC);
ALTER TABLE post_not_interested ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_not_interested FORCE ROW LEVEL SECURITY;
CREATE POLICY post_not_interested_owner ON post_not_interested USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
