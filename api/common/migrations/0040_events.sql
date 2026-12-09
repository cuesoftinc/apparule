-- Social set, block 0040-0049: events, RSVPs and fashion weeks (data-model.md §7.5,
-- D74). Free in the first release; FASHION_WEEK is empty until staff enter rows.
SET LOCAL lock_timeout = '10s';

CREATE TABLE fashion_week (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug        text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9-]{3,60}$'),
  name        text NOT NULL,
  city        text NOT NULL,
  country     text NOT NULL,
  starts_on   date NOT NULL,
  ends_on     date NOT NULL,
  source_url  text NOT NULL,
  created_by  uuid NOT NULL REFERENCES account (id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_on >= starts_on)
);
CREATE INDEX fashion_week_dates ON fashion_week (starts_on);

CREATE TABLE event (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Null for a staff event.
  host_id               uuid REFERENCES designer_profile (id) ON DELETE SET NULL,
  created_by            uuid REFERENCES account (id) ON DELETE SET NULL,
  kind                  text NOT NULL CHECK (kind IN ('runway_show', 'fashion_week', 'launch', 'popup', 'workshop')),
  title                 text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  description           text NOT NULL DEFAULT '' CHECK (char_length(description) <= 2000),
  cover_media_id        uuid REFERENCES media (id) ON DELETE SET NULL,
  starts_at             timestamptz NOT NULL,
  ends_at               timestamptz NOT NULL,
  -- IANA name.
  timezone              text NOT NULL,
  -- {name, city, country} or null; never set by a minor (D72).
  venue                 jsonb,
  online                boolean NOT NULL DEFAULT false,
  fashion_week_id       uuid REFERENCES fashion_week (id) ON DELETE SET NULL,
  status                text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'cancelled')),
  going_count           integer NOT NULL DEFAULT 0 CHECK (going_count >= 0),
  interested_count      integer NOT NULL DEFAULT 0 CHECK (interested_count >= 0),
  hidden_by_moderation  boolean NOT NULL DEFAULT false,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at),
  CHECK (venue IS NOT NULL OR online)
);
CREATE INDEX event_upcoming ON event (starts_at) WHERE status = 'published' AND NOT hidden_by_moderation;
CREATE INDEX event_week ON event (fashion_week_id, starts_at) WHERE status = 'published';
CREATE INDEX event_host ON event (host_id, starts_at DESC);

CREATE TABLE event_rsvp (
  event_id    uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  state       text NOT NULL CHECK (state IN ('going', 'interested')),
  remind      boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (event_id, account_id)
);
CREATE INDEX event_rsvp_account ON event_rsvp (account_id, created_at DESC);
ALTER TABLE event_rsvp ENABLE ROW LEVEL SECURITY;
ALTER TABLE event_rsvp FORCE ROW LEVEL SECURITY;
-- The host reads the going list through the service (bypass); an account sees its own.
CREATE POLICY event_rsvp_owner ON event_rsvp USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

-- One reminder per event, person and moment (24 hours, 15 minutes, live).
CREATE TABLE event_reminder_sent (
  event_id    uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  moment      text NOT NULL CHECK (moment IN ('t_24h', 't_15m', 'live')),
  sent_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (event_id, account_id, moment)
);
ALTER TABLE event_reminder_sent ENABLE ROW LEVEL SECURITY;
ALTER TABLE event_reminder_sent FORCE ROW LEVEL SECURITY;
CREATE POLICY event_reminder_sent_system ON event_reminder_sent USING (app_bypass()) WITH CHECK (app_bypass());
