import { afterEach, describe, expect, it } from 'vitest';
import { catalogue, isRtl, langOf, setLanguage, t } from './i18n';

// Every sentence the screens pass to t() must have Spanish and Arabic, with the same {placeholders}.
const sources = import.meta.glob(['../**/*.tsx', '../**/*.ts', '!../**/*.test.*', '!./i18n/**'],
  { query: '?raw', import: 'default', eager: true }) as Record<string, string>;
const KEY = /\bt\(\s*(['"])((?:\\.|(?!\1).)*)\1/g;
const used = new Set<string>();
for (const text of Object.values(sources)) {
  for (const m of text.matchAll(KEY)) used.add(m[2].replace(/\\'/g, "'").replace(/\\"/g, '"'));
}
// Text that reaches t() from market data rather than the code: scheme names, field labels, statuses, choices.
const FROM_MARKET = ['free', ', same day', 'contactless', 'chip', 'Savings', 'Current', 'Account number', 'Bank code',
  'Branch', 'IBAN', 'Routing number', 'Date of birth', 'Document', 'Document number', 'NIT', 'Emirates ID',
  'Trade licence number', 'Cédula de ciudadanía (CC)', 'Cédula de extranjería (CE)', 'Transfer within the bank',
  'Aani instant payment', 'Bank transfer (UAEFTS)', 'Bre-B instant payment', 'ACH transfer', 'High-value transfer (CUD)',
  'completed', 'rejected', 'failed', 'queued', 'held', 'active', 'received', 'cancelled', 'checks passed', 'Money in'];
const placeholders = (s: string) => [...s.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort();

afterEach(() => setLanguage('en'));

describe('translations', () => {
  it('found the screens’ sentences', () => {
    expect(used.size).toBeGreaterThan(100);
    expect(used).toContain('Send money');
  });

  for (const lang of ['es', 'ar'] as const) {
    it(`${lang} has every sentence and market label, with the same placeholders`, () => {
      const cat = catalogue(lang);
      const missing = [...used, ...FROM_MARKET].filter((k) => !(k in cat));
      expect(missing).toEqual([]);
      const mismatched = Object.entries(cat).filter(([k, v]) => placeholders(k).join() !== placeholders(v).join());
      expect(mismatched).toEqual([]);
    });
  }
});

describe('t', () => {
  it('returns the English sentence unchanged, so English screens read as written', () => {
    expect(t('Send money')).toBe('Send money');
    expect(t('Payment of {amount} completed', { amount: '£25.00' })).toBe('Payment of £25.00 completed');
    expect(t('Not in any catalogue')).toBe('Not in any catalogue');
  });

  it('translates and fills placeholders', () => {
    setLanguage('es');
    expect(t('Payment of {amount} completed', { amount: '$ 25.000' })).toBe('Pago de $ 25.000 completado');
    setLanguage('ar');
    expect(t('Send money')).toBe('إرسال الأموال');
    expect(isRtl()).toBe(true);
  });

  it('maps market language tags to catalogues, English otherwise', () => {
    expect(langOf('es-CO')).toBe('es');
    expect(langOf('ar-AE')).toBe('ar');
    expect(langOf('en-JM')).toBe('en');
    expect(langOf('fr-FR')).toBe('en');
  });
});
