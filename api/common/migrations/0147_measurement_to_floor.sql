-- A trouser, skirt or gown length typed under "to the floor, barefoot" is a body measure, not a finished length: it must
-- read so wherever a tailor sees it. Values typed before this say nothing about how they were taken.
ALTER TABLE measurement ADD COLUMN to_floor boolean NOT NULL DEFAULT false;
