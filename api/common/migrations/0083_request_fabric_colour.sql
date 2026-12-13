-- A request names the fabric and colour the shopper picked, frozen with it.
SET LOCAL lock_timeout = '10s';

ALTER TABLE request
  ADD COLUMN fabric text NOT NULL DEFAULT '' CHECK (char_length(fabric) <= 60),
  ADD COLUMN colour text NOT NULL DEFAULT '' CHECK (char_length(colour) <= 60);
