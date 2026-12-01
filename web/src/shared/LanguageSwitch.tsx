// The language switch in the header and on the sign-up page.
import { LANGUAGE_NAMES, langOf, language, type Lang } from './i18n';
import { market } from './market';

/** Language switch, shown only where the market offers more than one language (UAE, Colombia). */
export function LanguageSwitch({ onLanguage, className }: { onLanguage: (l: Lang) => void; className?: string }) {
  const offered = (market().languages ?? []).map(langOf).filter((l, i, all) => all.indexOf(l) === i);
  if (offered.length < 2) return null;
  return (
    <select className={className} aria-label="Language" value={language()} onChange={(e) => onLanguage(e.target.value as Lang)}>
      {offered.map((l) => <option key={l} value={l}>{LANGUAGE_NAMES[l]}</option>)}
    </select>
  );
}

