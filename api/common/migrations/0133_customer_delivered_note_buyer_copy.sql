-- A customer's "Order #… was delivered" note was seeded before #641 with the designer's line appended
-- (" — payout released to <designer>"), so customers read what the designer is paid. The seed writes buyer copy
-- now and respells its own rows only when it is run again, so the rows already written stay wrong until then
-- (staging, 14 Dec 2026: seven). Every such row is put back to the buyer's line here; where a rerun already added
-- the buyer's line beside it, the old row is dropped instead. Runtime notes never carried the payout line.
SET LOCAL lock_timeout = '10s';
SELECT set_config('app.bypass_rls', 'on', true);

DELETE FROM notification old
WHERE old.kind = 'status_change'
  AND old.text ~ '^Order #[^ ]+ was delivered — payout released to '
  AND EXISTS (
    SELECT 1 FROM notification cur
    WHERE cur.account_id = old.account_id AND cur.kind = old.kind AND cur.payload_ref IS NOT DISTINCT FROM old.payload_ref
      AND cur.text = split_part(old.text, ' — ', 1)
  );

UPDATE notification
SET text = split_part(text, ' — ', 1)
WHERE kind = 'status_change'
  AND text ~ '^Order #[^ ]+ was delivered — payout released to ';
