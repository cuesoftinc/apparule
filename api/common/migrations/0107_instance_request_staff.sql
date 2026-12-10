-- What staff record on a cloud instance request: the address of the
-- provisioned instance and a note the requester reads (APP-002, #357).
ALTER TABLE instance_request
  ADD COLUMN instance_url text NOT NULL DEFAULT '',
  ADD COLUMN staff_note   text NOT NULL DEFAULT '';
