-- Discover's city chips (Lagos) match a designer's profile city, so the posts of a city are found by an index on
-- the lower-cased city of the accounts old enough to show one, not by reading every account.
SET LOCAL lock_timeout = '10s';

CREATE INDEX account_profile_city ON account (lower(profile_location->>'city')) WHERE age_band = '18_plus';
