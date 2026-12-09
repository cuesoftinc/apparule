-- Press and buyer accounts: outlet and store profiles with a staff-checked
-- verification, event press accreditation, press kits, press-only early
-- replays, and wholesale line-sheet inquiries as threads.
SET LOCAL lock_timeout = '10s';

-- The roles table is shared with the organiser and model roles (0086).
CREATE TABLE IF NOT EXISTS account_role (
  account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  role        text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, role)
);
CREATE INDEX IF NOT EXISTS account_role_role ON account_role (role, created_at);
ALTER TABLE account_role ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_role FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS account_role_read ON account_role;
DROP POLICY IF EXISTS account_role_write ON account_role;
CREATE POLICY account_role_read ON account_role FOR SELECT USING (true);
CREATE POLICY account_role_write ON account_role FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));
ALTER TABLE account_role DROP CONSTRAINT IF EXISTS account_role_role_check;
ALTER TABLE account_role ADD CONSTRAINT account_role_role_check CHECK (role IN ('organiser', 'model', 'press', 'buyer'));

-- ── Press ───────────────────────────────────────────────────────────────

CREATE TABLE press_profile (
  account_id      uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  outlet          text NOT NULL CHECK (char_length(outlet) BETWEEN 1 AND 120),
  outlet_url      text NOT NULL DEFAULT '' CHECK (char_length(outlet_url) <= 300),
  job_title       text NOT NULL DEFAULT '' CHECK (char_length(job_title) <= 80),
  country         text NOT NULL DEFAULT '' CHECK (char_length(country) <= 80),
  bio             text NOT NULL DEFAULT '' CHECK (char_length(bio) <= 600),
  status          text NOT NULL DEFAULT 'unverified' CHECK (status IN ('unverified', 'pending', 'verified', 'rejected')),
  evidence_url    text NOT NULL DEFAULT '' CHECK (char_length(evidence_url) <= 300),
  evidence_note   text NOT NULL DEFAULT '' CHECK (char_length(evidence_note) <= 500),
  decision_note   text NOT NULL DEFAULT '' CHECK (char_length(decision_note) <= 500),
  requested_at    timestamptz,
  decided_at      timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX press_profile_state ON press_profile (status, requested_at);
ALTER TABLE press_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE press_profile FORCE ROW LEVEL SECURITY;
-- The outlet and the badge are public; the evidence is read through the service.
CREATE POLICY press_profile_read ON press_profile FOR SELECT USING (true);
CREATE POLICY press_profile_write ON press_profile FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

CREATE FUNCTION app_press_verified(viewer uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT viewer IS NOT NULL AND EXISTS (
    SELECT 1 FROM press_profile p JOIN account_role r ON r.account_id = p.account_id AND r.role = 'press'
    WHERE p.account_id = viewer AND p.status = 'verified')
$$;

CREATE TABLE press_accreditation (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id      uuid NOT NULL REFERENCES event (id) ON DELETE CASCADE,
  press_id      uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  note          text NOT NULL DEFAULT '' CHECK (char_length(note) <= 500),
  state         text NOT NULL DEFAULT 'requested' CHECK (state IN ('requested', 'approved', 'declined', 'withdrawn')),
  pass_code     text UNIQUE,
  decided_by    uuid REFERENCES account (id) ON DELETE SET NULL,
  decision_note text NOT NULL DEFAULT '' CHECK (char_length(decision_note) <= 500),
  created_at    timestamptz NOT NULL DEFAULT now(),
  decided_at    timestamptz,
  UNIQUE (event_id, press_id),
  CHECK ((state = 'approved') = (pass_code IS NOT NULL))
);
CREATE INDEX press_accreditation_event ON press_accreditation (event_id, state, created_at);
CREATE INDEX press_accreditation_press ON press_accreditation (press_id, state, created_at DESC);
ALTER TABLE press_accreditation ENABLE ROW LEVEL SECURITY;
ALTER TABLE press_accreditation FORCE ROW LEVEL SECURITY;
-- The journalist sees theirs; the event's host reads and decides through the service (bypass).
CREATE POLICY press_accreditation_party ON press_accreditation USING (app_account_visible(press_id)) WITH CHECK (app_account_visible(press_id));

-- A press kit belongs to a designer or to an event, and its owner decides what shows.
CREATE TABLE press_kit (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id       uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  designer_id    uuid UNIQUE REFERENCES designer_profile (id) ON DELETE CASCADE,
  event_id       uuid UNIQUE REFERENCES event (id) ON DELETE CASCADE,
  bio            text NOT NULL DEFAULT '' CHECK (char_length(bio) <= 1500),
  contact_name   text NOT NULL DEFAULT '' CHECK (char_length(contact_name) <= 80),
  contact_email  text NOT NULL DEFAULT '' CHECK (char_length(contact_email) <= 200),
  contact_phone  text NOT NULL DEFAULT '' CHECK (char_length(contact_phone) <= 40),
  published      boolean NOT NULL DEFAULT false,
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK ((designer_id IS NULL) <> (event_id IS NULL))
);
ALTER TABLE press_kit ENABLE ROW LEVEL SECURITY;
ALTER TABLE press_kit FORCE ROW LEVEL SECURITY;
-- Read through the service, which hides an unpublished kit and the contacts from the public.
CREATE POLICY press_kit_read ON press_kit FOR SELECT USING (true);
CREATE POLICY press_kit_write ON press_kit FOR ALL USING (app_account_visible(owner_id)) WITH CHECK (app_account_visible(owner_id));

CREATE TABLE press_kit_image (
  id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kit_id    uuid NOT NULL REFERENCES press_kit (id) ON DELETE CASCADE,
  media_id  uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
  caption   text NOT NULL DEFAULT '' CHECK (char_length(caption) <= 200),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX press_kit_image_kit ON press_kit_image (kit_id, created_at, id);
ALTER TABLE press_kit_image ENABLE ROW LEVEL SECURITY;
ALTER TABLE press_kit_image FORCE ROW LEVEL SECURITY;
CREATE POLICY press_kit_image_read ON press_kit_image FOR SELECT USING (true);
CREATE POLICY press_kit_image_write ON press_kit_image FOR ALL
  USING (EXISTS (SELECT 1 FROM press_kit k WHERE k.id = kit_id AND app_account_visible(k.owner_id)))
  WITH CHECK (EXISTS (SELECT 1 FROM press_kit k WHERE k.id = kit_id AND app_account_visible(k.owner_id)));

-- A replay held for verified press until this moment.
ALTER TABLE post ADD COLUMN press_until timestamptz;
CREATE INDEX post_press_until ON post (press_until) WHERE press_until IS NOT NULL;

-- ── Buyers ──────────────────────────────────────────────────────────────

CREATE TABLE buyer_profile (
  account_id      uuid PRIMARY KEY REFERENCES account (id) ON DELETE CASCADE,
  store_name      text NOT NULL CHECK (char_length(store_name) BETWEEN 1 AND 120),
  store_type      text NOT NULL CHECK (store_type IN ('retail_buyer', 'boutique')),
  city            text NOT NULL DEFAULT '' CHECK (char_length(city) <= 80),
  country         text NOT NULL DEFAULT '' CHECK (char_length(country) <= 80),
  website         text NOT NULL DEFAULT '' CHECK (char_length(website) <= 300),
  about           text NOT NULL DEFAULT '' CHECK (char_length(about) <= 600),
  status          text NOT NULL DEFAULT 'unverified' CHECK (status IN ('unverified', 'pending', 'verified', 'rejected')),
  evidence_url    text NOT NULL DEFAULT '' CHECK (char_length(evidence_url) <= 300),
  evidence_note   text NOT NULL DEFAULT '' CHECK (char_length(evidence_note) <= 500),
  decision_note   text NOT NULL DEFAULT '' CHECK (char_length(decision_note) <= 500),
  requested_at    timestamptz,
  decided_at      timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX buyer_profile_state ON buyer_profile (status, requested_at);
ALTER TABLE buyer_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE buyer_profile FORCE ROW LEVEL SECURITY;
CREATE POLICY buyer_profile_read ON buyer_profile FOR SELECT USING (true);
CREATE POLICY buyer_profile_write ON buyer_profile FOR ALL USING (app_account_visible(account_id)) WITH CHECK (app_account_visible(account_id));

-- What a designer offers wholesale; off until the designer turns it on.
CREATE TABLE designer_wholesale (
  designer_id       uuid PRIMARY KEY REFERENCES designer_profile (id) ON DELETE CASCADE,
  owner_id          uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  enabled           boolean NOT NULL DEFAULT false,
  min_order_units   integer NOT NULL DEFAULT 1 CHECK (min_order_units BETWEEN 1 AND 100000),
  min_order_minor   bigint CHECK (min_order_minor IS NULL OR min_order_minor > 0),
  currency          text CHECK (currency IS NULL OR currency ~ '^[A-Z]{3}$'),
  lead_time_days    integer NOT NULL DEFAULT 30 CHECK (lead_time_days BETWEEN 1 AND 365),
  terms             text NOT NULL DEFAULT '' CHECK (char_length(terms) <= 1000),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  CHECK ((min_order_minor IS NULL) OR (currency IS NOT NULL))
);
ALTER TABLE designer_wholesale ENABLE ROW LEVEL SECURITY;
ALTER TABLE designer_wholesale FORCE ROW LEVEL SECURITY;
CREATE POLICY designer_wholesale_read ON designer_wholesale FOR SELECT USING (true);
CREATE POLICY designer_wholesale_write ON designer_wholesale FOR ALL USING (app_account_visible(owner_id)) WITH CHECK (app_account_visible(owner_id));

-- The wholesale terms of one look; a look with no row is not offered wholesale.
CREATE TABLE post_wholesale (
  post_id             uuid PRIMARY KEY REFERENCES post (id) ON DELETE CASCADE,
  owner_id            uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  price_minor         bigint NOT NULL CHECK (price_minor > 0),
  currency            text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  min_units           integer NOT NULL DEFAULT 1 CHECK (min_units BETWEEN 1 AND 100000),
  visible             boolean NOT NULL DEFAULT true,
  updated_at          timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE post_wholesale ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_wholesale FORCE ROW LEVEL SECURITY;
CREATE POLICY post_wholesale_read ON post_wholesale FOR SELECT USING (true);
CREATE POLICY post_wholesale_write ON post_wholesale FOR ALL USING (app_account_visible(owner_id)) WITH CHECK (app_account_visible(owner_id));

CREATE TABLE wholesale_inquiry (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  buyer_id           uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  designer_id        uuid NOT NULL REFERENCES designer_profile (id) ON DELETE CASCADE,
  designer_account   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  subject            text NOT NULL CHECK (char_length(subject) BETWEEN 1 AND 120),
  state              text NOT NULL DEFAULT 'open' CHECK (state IN ('open', 'closed')),
  created_at         timestamptz NOT NULL DEFAULT now(),
  last_message_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX wholesale_inquiry_buyer ON wholesale_inquiry (buyer_id, last_message_at DESC);
CREATE INDEX wholesale_inquiry_designer ON wholesale_inquiry (designer_account, last_message_at DESC);
ALTER TABLE wholesale_inquiry ENABLE ROW LEVEL SECURITY;
ALTER TABLE wholesale_inquiry FORCE ROW LEVEL SECURITY;
CREATE POLICY wholesale_inquiry_party ON wholesale_inquiry USING (app_account_visible(buyer_id) OR app_account_visible(designer_account))
  WITH CHECK (app_account_visible(buyer_id) OR app_account_visible(designer_account));

CREATE TABLE wholesale_message (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inquiry_id  uuid NOT NULL REFERENCES wholesale_inquiry (id) ON DELETE CASCADE,
  sender_id   uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
  body        text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
  -- {min_units, unit_price_minor, currency, lead_time_days}, set by the designer's reply.
  quote       jsonb,
  post_ids    uuid[] NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX wholesale_message_inquiry ON wholesale_message (inquiry_id, created_at, id);
ALTER TABLE wholesale_message ENABLE ROW LEVEL SECURITY;
ALTER TABLE wholesale_message FORCE ROW LEVEL SECURITY;
CREATE POLICY wholesale_message_party ON wholesale_message
  USING (EXISTS (SELECT 1 FROM wholesale_inquiry i WHERE i.id = inquiry_id AND (app_account_visible(i.buyer_id) OR app_account_visible(i.designer_account))))
  WITH CHECK (EXISTS (SELECT 1 FROM wholesale_inquiry i WHERE i.id = inquiry_id AND (app_account_visible(i.buyer_id) OR app_account_visible(i.designer_account))));
