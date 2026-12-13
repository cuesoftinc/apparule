-- The customer's 3D body look (R52): hairstyle, hair or wrap colour and skin tone; null until chosen, and the body takes the default for the customer's template.
SET LOCAL lock_timeout = '10s';

ALTER TABLE customer
  ADD COLUMN body_hair text CHECK (body_hair IN ('afro', 'twists', 'locs', 'braids', 'low_cut', 'fade', 'bald', 'straight', 'wavy', 'bob', 'side_part', 'crop', 'hijab', 'head_wrap')),
  ADD COLUMN body_hair_colour text CHECK (body_hair_colour IN ('black', 'dark_brown', 'brown', 'auburn', 'burgundy', 'blonde', 'grey', 'white', 'ivory', 'navy', 'sage', 'terracotta', 'dusty_rose')),
  ADD COLUMN body_skin_tone text CHECK (body_skin_tone IN ('very_light', 'light', 'light_medium', 'medium', 'medium_deep', 'deep', 'very_deep', 'ebony'));
