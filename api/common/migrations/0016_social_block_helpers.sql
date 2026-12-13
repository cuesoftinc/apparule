-- Social set, block 0012-0019: one definition of "blocked either way", used by
-- the story, Reel, live, event, message and ad queries (flows/trust-safety.md §3).
CREATE FUNCTION app_blocked(a uuid, b uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM block
    WHERE (blocker_id = a AND blocked_id = b) OR (blocker_id = b AND blocked_id = a))
$$;
