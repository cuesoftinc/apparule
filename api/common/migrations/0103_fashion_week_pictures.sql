-- A fashion week's strip of four show pictures (runway, front row, photographers' pit, backstage): one object key per slot.
SET LOCAL lock_timeout = '10s';

CREATE TABLE fashion_week_picture (
    week_id    uuid        NOT NULL REFERENCES fashion_week (id) ON DELETE CASCADE,
    kind       text        NOT NULL CHECK (kind IN ('runway', 'front_row', 'pit', 'backstage')),
    object_key text        NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (week_id, kind)
);
