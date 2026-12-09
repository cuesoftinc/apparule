-- Payment held until delivery and reviews (R48). A dispute can be settled in
-- part: request.refund_cents is what staff gave back to the shopper, and
-- payment.refunded_cents is what has gone back so far, so a retried payout
-- never refunds twice. A review is the shopper's one rating of a delivered
-- order; the designer answers once, and a report can hide it.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

ALTER TABLE payment
  ADD COLUMN refunded_cents bigint NOT NULL DEFAULT 0,
  ADD CONSTRAINT payment_refunded_within CHECK (refunded_cents >= 0 AND refunded_cents <= amount_cents);
-- A card dispute opened with the provider (a chargeback): open freezes the
-- payment and blocks its payout; won clears it; lost means the provider took
-- the money back.
ALTER TABLE payment
  ADD COLUMN chargeback text CHECK (chargeback IN ('open', 'won', 'lost')),
  ADD COLUMN chargeback_at timestamptz;
ALTER TABLE request
  ADD COLUMN refund_cents bigint NOT NULL DEFAULT 0 CHECK (refund_cents >= 0),
  -- When a carrier says the parcel arrived; the auto-release clock starts here
  -- when it is set, and from shipped_at when it is not.
  ADD COLUMN carrier_delivered_at timestamptz;

CREATE TABLE review (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id           uuid NOT NULL UNIQUE REFERENCES request (id) ON DELETE CASCADE,
  designer_id          uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  designer_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  reviewer_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  post_id              uuid REFERENCES post (id) ON DELETE SET NULL,
  rating               smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
  body                 text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000),
  reply_body           text CHECK (char_length(reply_body) BETWEEN 1 AND 1000),
  replied_at           timestamptz,
  hidden_at            timestamptz,
  created_at           timestamptz NOT NULL DEFAULT now(),
  CHECK ((reply_body IS NULL) = (replied_at IS NULL)),
  CHECK (designer_account_id <> reviewer_account_id)
);
CREATE INDEX review_designer ON review (designer_id, created_at DESC) WHERE hidden_at IS NULL;
CREATE INDEX review_post ON review (post_id, created_at DESC) WHERE hidden_at IS NULL AND post_id IS NOT NULL;
CREATE INDEX review_reviewer ON review (reviewer_account_id);

CREATE TABLE review_photo (
  review_id  uuid NOT NULL REFERENCES review (id) ON DELETE CASCADE,
  media_id   uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
  position   smallint NOT NULL CHECK (position BETWEEN 0 AND 2),
  PRIMARY KEY (review_id, position),
  UNIQUE (media_id)
);

-- A photo goes with its review: the upload row goes, and the orphan sweep takes the file.
CREATE FUNCTION review_photo_drops_its_upload() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  DELETE FROM media WHERE id = OLD.media_id;
  RETURN OLD;
END $$;
CREATE TRIGGER review_photo_drops_its_upload AFTER DELETE ON review_photo
  FOR EACH ROW EXECUTE FUNCTION review_photo_drops_its_upload();

-- Anyone reads a review that is not hidden; its two parties read it either way.
-- Only the shopper writes it, and only the designer's reply columns change.
ALTER TABLE review ENABLE ROW LEVEL SECURITY;
ALTER TABLE review FORCE ROW LEVEL SECURITY;
CREATE POLICY review_read ON review FOR SELECT
  USING (hidden_at IS NULL OR app_bypass() OR app_account() IN (reviewer_account_id, designer_account_id));
CREATE POLICY review_write ON review FOR INSERT
  WITH CHECK (app_bypass() OR reviewer_account_id = app_account());
CREATE POLICY review_reply ON review FOR UPDATE
  USING (app_bypass() OR designer_account_id = app_account())
  WITH CHECK (app_bypass() OR designer_account_id = app_account());
CREATE POLICY review_erase ON review FOR DELETE USING (app_bypass());

ALTER TABLE review_photo ENABLE ROW LEVEL SECURITY;
ALTER TABLE review_photo FORCE ROW LEVEL SECURITY;
CREATE POLICY review_photo_read ON review_photo FOR SELECT
  USING (EXISTS (SELECT 1 FROM review r WHERE r.id = review_id));
CREATE POLICY review_photo_write ON review_photo FOR INSERT
  WITH CHECK (app_bypass() OR EXISTS (SELECT 1 FROM review r WHERE r.id = review_id AND r.reviewer_account_id = app_account()));
CREATE POLICY review_photo_erase ON review_photo FOR DELETE USING (app_bypass());

ALTER TABLE report DROP CONSTRAINT report_subject_kind_check;
ALTER TABLE report ADD CONSTRAINT report_subject_kind_check CHECK (subject_kind IN
  ('post', 'comment', 'account', 'upload', 'story', 'reel', 'live', 'event', 'message', 'conversation', 'ad', 'review'));
ALTER TABLE report DROP CONSTRAINT report_action_check;
ALTER TABLE report ADD CONSTRAINT report_action_check CHECK (action IN
  ('hide_post', 'hide_story', 'hide_event', 'cut_live', 'pause_ad', 'restrict_messaging',
   'suspend_account', 'dismiss', 'approve_upload', 'remove_message', 'remove_member', 'hide_review'));
