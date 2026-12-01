// Sign-up fields from the market (GET /v1/market, docs/design/market-packs.md 4.5): what onboarding asks for beyond
// name and e-mail, and how each is checked. None in the UK, so its sign-up form and request are as before.
import { market, type IdentityField, type Market } from './market';

export const identityFields = (customerType: string, m: Market = market()): IdentityField[] =>
  (customerType === 'BUSINESS' ? m.identity?.business : m.identity?.individual) ?? [];

/** How each choice reads in English (translated like any other text); unknown codes are shown as they are. */
export const OPTION_LABELS: Record<string, string> = {
  CC: 'Cédula de ciudadanía (CC)', CE: 'Cédula de extranjería (CE)',
  PASSPORT: 'Passport', DRIVERS_LICENCE: "Driver's licence", VOTER_ID: 'Voter ID',
};

/** A field whose rule is a list of words ("CC|CE") is a choice, shown as a drop-down. */
export const identityOptions = (f: IdentityField): string[] | null =>
  /^[A-Z_]+(\|[A-Z_]+)+$/.test(f.pattern) ? f.pattern.split('|') : null;

/** A date field ("\d{4}-\d{2}-\d{2}") gets the browser's date picker. */
export const isDate = (f: IdentityField) => f.pattern === '\\d{4}-\\d{2}-\\d{2}';

/** The field's hint when the value does not match, "is required" when empty, otherwise null. */
export const identityProblem = (f: IdentityField, value: string | undefined): string | null => {
  const v = (value ?? '').trim();
  if (!v) return 'is required';
  try {
    return new RegExp(`^(?:${f.pattern})$`).test(v) ? null : f.hint;
  } catch {
    return null; // left to the BFF, which checks every field
  }
};

/** The sign-up request: exactly { name, email, customerType } when the market asks for nothing more (the UK). */
export const signUpBody = (form: { name: string; email: string; customerType: string }, identity: Record<string, string>,
  m: Market = market()) => {
  const fields = identityFields(form.customerType, m);
  if (!fields.length) return { name: form.name, email: form.email, customerType: form.customerType };
  return {
    name: form.name, email: form.email, customerType: form.customerType,
    identity: Object.fromEntries(fields.map((f) => [f.name, (identity[f.name] ?? '').trim()])),
  };
};
