-- When the account skipped the body step of onboarding (R118) without choosing a body: the step is not asked again,
-- and body_choice stays null, so the first portrait asks Woman or Man instead of guessing the clothing.
SET LOCAL lock_timeout = '10s';

ALTER TABLE account ADD COLUMN body_step_skipped_at timestamptz;
