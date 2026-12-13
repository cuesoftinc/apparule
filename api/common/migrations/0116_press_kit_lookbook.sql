-- Press kits carry a lookbook beside the photos, and buyers get the badge test press already has.
SET LOCAL lock_timeout = '10s';

ALTER TABLE press_kit_image ADD COLUMN kind text NOT NULL DEFAULT 'photo' CHECK (kind IN ('photo', 'lookbook'));

CREATE FUNCTION app_buyer_verified(viewer uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT viewer IS NOT NULL AND EXISTS (
    SELECT 1 FROM buyer_profile b JOIN account_role r ON r.account_id = b.account_id AND r.role = 'buyer'
    WHERE b.account_id = viewer AND b.status = 'verified')
$$;
