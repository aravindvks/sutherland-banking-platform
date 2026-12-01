-- Market packs, Stage 2: saved payees outside the UK, where an account has no sort code or 8-digit account number.
-- Additive for the UK: its rows keep their sort code, account number and unique key. Other markets' rows leave those
-- empty and are unique on a key built from the market's account identifier (scheme and fields, in a fixed order).
ALTER TABLE payee ALTER COLUMN sort_code DROP NOT NULL;
ALTER TABLE payee ALTER COLUMN account_number DROP NOT NULL;
ALTER TABLE payee ADD COLUMN account_key TEXT;
CREATE UNIQUE INDEX payee_customer_account_key ON payee (customer_id, account_key) WHERE sort_code IS NULL;
