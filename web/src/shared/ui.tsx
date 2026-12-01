// Small pieces shared by the screens of every module.
import { t } from './i18n';
import { scheme as marketScheme } from './market';

export function Pill({ status }: { status: string }) {
  const tone = ['COMPLETED', 'ACTIVE', 'VALID'].includes(status) ? 'ok'
    : ['REJECTED', 'FAILED', 'FROZEN', 'BLOCKED', 'FLAGGED', 'RETURNED'].includes(status) ? 'bad' : 'n';
  return <span className={`pill p-${tone}`}>{t(status.replace('_', ' ').toLowerCase())}</span>;
}

export function parseCreditor(json?: string | null): Record<string, string | undefined> {
  try {
    return json ? JSON.parse(json) : {};
  } catch {
    return {};
  }
}

export const label = (type: string, scheme?: string) =>
  type === 'INBOUND' && scheme === 'BACS' ? 'Bacs credit'
    : ({ INTERNAL: 'Same-bank transfer', FPS: 'Faster Payment', CHAPS: 'CHAPS', BACS: 'Bacs', INBOUND: 'Money in', DIRECT_DEBIT: 'Direct Debit' } as Record<string, string>)[type] ?? type;

/**
 * What a payment went by, for customers: the UK's names as before ("Faster Payment", "Same-bank transfer"), the
 * market's scheme name elsewhere ("Instant payment (RTP)", "Aani instant payment"), in the customer's language.
 */
export const paymentLabel = (type: string, scheme?: string) => {
  const known = label(type, scheme);
  return t(known !== type ? known : marketScheme(type)?.name ?? type);
};
