-- An organiser or designer host invites a designer to an event; accepted invitees are the lineup.
SET LOCAL lock_timeout = '10s';

CREATE TABLE event_invite (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id            uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  invitee_account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  designer_id         uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  invited_by          uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  message             text NOT NULL DEFAULT '' CHECK (char_length(message) <= 500),
  state               text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'accepted', 'declined', 'withdrawn')),
  created_at          timestamptz NOT NULL DEFAULT now(),
  responded_at        timestamptz,
  UNIQUE (event_id, invitee_account_id)
);
CREATE INDEX event_invite_invitee ON event_invite (invitee_account_id, state, created_at DESC);
CREATE INDEX event_invite_event ON event_invite (event_id, state, created_at);
ALTER TABLE event_invite ENABLE ROW LEVEL SECURITY;
ALTER TABLE event_invite FORCE ROW LEVEL SECURITY;
-- The invitee and the inviter see theirs; the lineup of a public event is read through the service (bypass).
CREATE POLICY event_invite_party ON event_invite USING (app_account_visible(invitee_account_id) OR app_account_visible(invited_by))
  WITH CHECK (app_account_visible(invitee_account_id) OR app_account_visible(invited_by));
