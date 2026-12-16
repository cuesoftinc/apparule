-- A bulk request (a garment backfill or redraw of many posts) is marked, so the publisher sends a fresh listing's request first and
-- releases bulk ones a few at a time instead of putting them all in the queue ahead of the next shopper's listing.
ALTER TABLE outbox ADD COLUMN bulk boolean NOT NULL DEFAULT false;
