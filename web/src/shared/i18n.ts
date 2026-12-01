// Customer screens in the market's languages (docs/design/market-packs.md 4.7). The English sentence is its own key, so
// English screens read exactly as written in the code, and a missing translation falls back to English. The market
// lists its languages (GET /v1/market: UK, US and Jamaica English; UAE English and Arabic; Colombia Spanish and
// English); the customer can switch where there are two. Staff screens stay in English.
import { AR } from './i18n/ar';
import { ES } from './i18n/es';

export type Lang = 'en' | 'es' | 'ar';

const CATALOGUES: Record<Exclude<Lang, 'en'>, Record<string, string>> = { es: ES, ar: AR };
const STORAGE_KEY = 'pbp.language';

let current: Lang = 'en';

/** The language for a tag such as "es-CO" or "ar-AE"; English for anything without a catalogue. */
export const langOf = (tag: string | undefined | null): Lang => {
  const primary = (tag ?? '').toLowerCase().split('-')[0];
  return primary === 'es' || primary === 'ar' ? primary : 'en';
};

export const language = () => current;

/** Right to left for Arabic. */
export const isRtl = (lang: Lang = current) => lang === 'ar';

/** The sentence in the current language, with {placeholders} filled in. */
export const t = (text: string, vars?: Record<string, string | number | null | undefined>): string => {
  const s = current === 'en' ? text : CATALOGUES[current][text] ?? text;
  return vars ? s.replace(/\{(\w+)\}/g, (whole, k: string) => (k in vars ? String(vars[k] ?? '') : whole)) : s;
};

/** Uses a language and sets the page's lang and direction. */
export const setLanguage = (lang: Lang) => {
  current = lang;
  try {
    document.documentElement.lang = lang;
    document.documentElement.dir = isRtl(lang) ? 'rtl' : 'ltr';
  } catch {
    /* no document (tests) */
  }
};

/** The customer's saved choice if the market offers it, otherwise the market's first language. */
export const pickLanguage = (offered: string[] | undefined): Lang => {
  const langs = (offered?.length ? offered : ['en']).map(langOf);
  let saved: string | null = null;
  try {
    saved = localStorage.getItem(STORAGE_KEY);
  } catch {
    /* storage unavailable */
  }
  return saved && langs.includes(saved as Lang) ? (saved as Lang) : langs[0];
};

export const saveLanguage = (lang: Lang) => {
  try {
    localStorage.setItem(STORAGE_KEY, lang);
  } catch {
    /* storage unavailable: the choice lasts for this page */
  }
};

/** The name of a language in that language, for the switcher. */
export const LANGUAGE_NAMES: Record<Lang, string> = { en: 'English', es: 'Español', ar: 'العربية' };

/** Every key with a translation, for the completeness test. */
export const catalogue = (lang: Exclude<Lang, 'en'>) => CATALOGUES[lang];
