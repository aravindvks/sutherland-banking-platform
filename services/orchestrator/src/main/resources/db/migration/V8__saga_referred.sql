-- SBP-O11y (journey SLO "onboarding decided within 10 minutes", manual referrals excluded): remember that a saga
-- waited for a person, since current_step is overwritten when it moves on. Additive; existing rows are false.
ALTER TABLE saga ADD COLUMN referred BOOLEAN NOT NULL DEFAULT false;
