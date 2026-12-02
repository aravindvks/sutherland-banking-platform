import { useCallback, useEffect, useState } from 'react';
import { api, auth, demo, gbp, ApiError, type CreditCards, type Mandate, type Me, type Payment, type Schedule } from './shared/api';
import { fmtDay, fmtSort } from './shared/format';
import { dashboardUrl } from './shared/observability';
import { Pill, label } from './shared/ui';
import { has, toModules, type Modules } from './shared/modules';
import { Welcome } from './modules/onboarding/Onboarding';
import { PaymentDetail, PaymentList, Payments } from './modules/payments/Payments';
import { CardView } from './modules/cards/CardView';
import CreditCardView from './modules/creditcards/CreditCard';
import Staff from './staff/Staff';
import { currencySymbol, demoAmount, market, moneyShort, setMarket } from './shared/market';
import { language, pickLanguage, saveLanguage, setLanguage, t, type Lang } from './shared/i18n';
import { LanguageSwitch } from './shared/LanguageSwitch';
import { schemeChoices } from './shared/accountForm';

const STORAGE_KEY = 'pbp.customerId';

type Tab = 'home' | 'payments' | 'card' | 'credit';

function readCustomer(): string | null {
  try {
    return localStorage.getItem(STORAGE_KEY);
  } catch {
    return null;
  }
}

function saveCustomer(id: string | null) {
  try {
    if (id) localStorage.setItem(STORAGE_KEY, id);
    else localStorage.removeItem(STORAGE_KEY);
  } catch {
    /* storage unavailable: the session still works */
  }
}

export default function App() {
  const [customerId, setCustomerId] = useState<string | null>(() => (auth.enabled ? null : readCustomer()));
  // With login on, the bank customer comes from the signed-in user (CUS-LINK-001 = not linked yet → sign up).
  const [checking, setChecking] = useState(auth.enabled);
  useEffect(() => {
    if (!auth.enabled) return;
    api.me()
      .then((m) => setCustomerId(m.customerId))
      .catch(() => setCustomerId(null))
      .finally(() => setChecking(false));
  }, []);
  const [toast, setToast] = useState<string | null>(null);
  // The market (currency, languages, local time) for every screen; the UK and English until it loads.
  const [, setLang] = useState<Lang>(language());
  // Re-render once the market arrives, even when its language is the one already showing (US English, say).
  const [, setMarketLoaded] = useState(false);
  useEffect(() => {
    api.market().then((b) => {
      const m = setMarket(b);
      // Staff screens stay in English; customers get the market's language (or the one they chose).
      const lang = location.pathname.startsWith('/staff') || location.hash === '#staff' ? 'en' : pickLanguage(m.languages);
      setLanguage(lang);
      setLang(lang);
      setMarketLoaded(true);
    }).catch(() => undefined);
  }, []);
  const isStaff = () => location.hash === '#staff' || location.pathname.startsWith('/staff');
  const [staffView, setStaffView] = useState(isStaff);

  useEffect(() => {
    const onHash = () => setStaffView(isStaff());
    window.addEventListener('hashchange', onHash);
    return () => window.removeEventListener('hashchange', onHash);
  }, []);

  useEffect(() => {
    if (!toast) return;
    const t = setTimeout(() => setToast(null), 4500);
    return () => clearTimeout(t);
  }, [toast]);

  const signIn = (id: string) => {
    saveCustomer(id);
    setCustomerId(id);
  };

  return (
    <>
      {staffView ? <Staff notify={setToast} /> : checking ? (
        <main className="shell narrow"><p className="muted">{t('Signing you in…')}</p></main>
      ) : customerId ? (
        <Bank customerId={customerId} notify={setToast} onLanguage={(l) => { setLanguage(l); saveLanguage(l); setLang(l); }}
          onSignOut={() => { saveCustomer(null); setCustomerId(null); if (auth.enabled) auth.logout(); }} />
      ) : (
        <Welcome onReady={signIn} notify={setToast} onLanguage={(l) => { setLanguage(l); saveLanguage(l); setLang(l); }} />
      )}
      {toast && <div className="toast" role="status">{toast}</div>}
    </>
  );
}


// ---------------------------------------------------------------------------------------------
// Signed-in bank
// ---------------------------------------------------------------------------------------------

/** The customer's account as the market writes it ("Routing number 026009593 · Account number 41550198"). */
function ownAccountParts(me: Me | null): { label: string; value: string }[] {
  const id = me?.account?.identifier;
  if (!id) return [];
  return market().accountIdentifier.fields
    .filter((f) => id.fields[f.name] && f.name !== 'accountType')
    .map((f) => ({ label: t(f.label), value: f.name === 'iban' ? id.fields[f.name].replace(/(.{4})/g, '$1 ').trim() : id.fields[f.name] }));
}

function Bank({ customerId, notify, onSignOut, onLanguage }: { customerId: string; notify: (m: string) => void; onSignOut: () => void; onLanguage: (l: Lang) => void }) {
  const [tab, setTab] = useState<Tab>('home');
  const [me, setMe] = useState<Me | null>(null);
  const [payments, setPayments] = useState<Payment[]>([]);
  const [schedules, setSchedules] = useState<Schedule[]>([]);
  const [mandates, setMandates] = useState<Mandate[]>([]);
  const [credit, setCredit] = useState<CreditCards | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Which modules this bank runs: their tabs and demo buttons only.
  const [modules, setModules] = useState<Modules>(null);
  useEffect(() => { api.modules().then((b) => setModules(toModules(b))).catch(() => setModules(null)); }, []);
  const tabs = (['home', 'payments', 'card', 'credit'] as Tab[])
    .filter((t) => (t === 'card' ? has(modules, 'cards') : t === 'credit' ? has(modules, 'creditcards') : true));

  const refresh = useCallback(async () => {
    try {
      const [m, p, sc, dd, cc] = await Promise.all([api.me(customerId), api.payments(customerId),
        api.schedules(customerId).catch(() => [] as Schedule[]), api.mandates(customerId).catch(() => [] as Mandate[]),
        api.creditCards(customerId).catch(() => null)]);
      setCredit(cc);
      setMe(m);
      setPayments(p);
      setSchedules(sc);
      setMandates(dd);
      setError(null);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t('Cannot reach the bank'));
    }
  }, [customerId]);

  // Live view: the BFF pushes this customer's events (Server-Sent Events); a slow poll is the fallback.
  const [live, setLive] = useState(false);
  useEffect(() => {
    refresh();
    const t = setInterval(refresh, 15000);
    let source: EventSource | null = null;
    let closed = false;
    const wire = (es: EventSource) => {
      es.addEventListener('ready', () => setLive(true));
      es.addEventListener('bank', (ev) => {
        try {
          const e = JSON.parse((ev as MessageEvent).data) as { type: string; data: Record<string, unknown> };
          const text = describe(e.type, e.data);
          if (text) notify(text);
        } catch {
          /* ignore malformed events */
        }
        refresh();
      });
      es.onerror = () => setLive(false);
    };
    (async () => {
      const token = await auth.token();
      if (closed) return;
      source = new EventSource(token
        ? `/v1/events?access_token=${encodeURIComponent(token)}`
        : `/v1/events?customerId=${encodeURIComponent(customerId)}`);
      wire(source);
    })();
    return () => { closed = true; clearInterval(t); source?.close(); };
  }, [refresh, customerId, notify]);

  const frozen = me && me.status !== 'ACTIVE';
  return (
    <>
      <DemoBar me={me} mandates={mandates} credit={credit} modules={modules} notify={notify} after={refresh} />
      <header className="hero">
        <div className="hero-inner">
          <div className="hero-top">
            <span className="wordmark">Sutherland Banking Platform</span>
            <span className="spacer" />
            <span className="hero-who">{me?.account?.name ?? t('Loading…')}</span>
            <span className={`live ${live ? 'on' : ''}`} title={live ? t('Updates arrive as they happen') : t('Reconnecting')}>{live ? t('Live') : t('Offline')}</span>
            <LanguageSwitch onLanguage={onLanguage} className="hero-link" />
            <a className="hero-link" href="/staff">{t('Staff portal')}</a>
            <button className="hero-link" onClick={onSignOut}>{t('Sign out')}</button>
          </div>
          <div className="hero-balance">
            <Amount value={me?.account?.available} />
            <p className="hero-sub">
              {me?.customerType === 'BUSINESS' ? t('Business current account') : t('Current account')}
              {me?.account?.identifier
                ? ownAccountParts(me).map((p) => <span key={p.label}> · {p.label} <strong className="num">{p.value}</strong></span>)
                : me?.account?.sortCode ? <> · sort code <strong className="num">{fmtSort(me.account.sortCode)}</strong> · account <strong className="num">{me.account.accountNumber}</strong></> : null}
              {me?.account?.ledger && me.account.ledger !== me.account.available ? ` · ${t('{amount} including pending card payments', { amount: gbp(me.account.ledger) })}` : ''}
            </p>
          </div>
          <nav className="tabs" aria-label="Sections">
            {tabs.map((t) => (
              <button key={t} aria-current={tab === t ? 'page' : undefined} onClick={() => { setTab(t); setSelected(null); }}>
                {tabName(t)}
              </button>
            ))}
          </nav>
        </div>
      </header>
      <main className="shell">
        {error && <p className="alert bad">{error}</p>}
        {frozen && <p className="alert bad"><strong>{t('Account under review.')}</strong> {t('Card payments and transfers are paused while the bank completes a compliance check.')}</p>}
        {tab === 'home' && me && <Home me={me} payments={payments} open={(id) => { setTab('payments'); setSelected(id); }} />}
        {tab === 'payments' && me && (
          selected
            ? <PaymentDetail id={selected} back={() => setSelected(null)} customerId={customerId} notify={notify} />
            : <Payments me={me} customerId={customerId} payments={payments} schedules={schedules} mandates={mandates} open={setSelected} notify={notify} after={refresh} />
        )}
        {tab === 'card' && me && <CardView me={me} customerId={customerId} notify={notify} after={refresh} />}
        {tab === 'credit' && me && <CreditCardView me={me} customerId={customerId} credit={credit} notify={notify} after={refresh} />}
      </main>
    </>
  );
}

const tabName = (tab: Tab) => (tab === 'home' ? t('Overview') : tab === 'payments' ? t('Payments') : tab === 'card' ? t('Debit card') : t('Credit card'));

/** The balance in the account band: pounds large, pence small (no pence where the market shows money whole). */
function Amount({ value }: { value: string | null | undefined }) {
  if (value == null) return <div className="hero-amount">—</div>;
  const n = Number(value);
  const whole = market().displayDecimals === 0;
  const [pounds, pence] = Math.abs(n).toFixed(whole ? 0 : 2).split('.');
  return (
    <div className="hero-amount" aria-label={gbp(value)}>
      {n < 0 ? '−' : ''}{currencySymbol()}{Number(pounds).toLocaleString(market().locale)}{whole ? null : <span className="pence">.{pence}</span>}
    </div>
  );
}

function Home({ me, payments, open }: { me: Me; payments: Payment[]; open: (id: string) => void }) {
  return (
    <>
      <section className="panel stack">
        <h2>{t('Your account')}</h2>
        {me.account?.balanceError && <p className="alert warn">{me.account.balanceError}</p>}
        <dl className="kv">
          {me.account?.identifier ? ownAccountParts(me).map((p) => (
            <div key={p.label}><dt>{p.label}</dt><dd className="num">{p.value}</dd></div>
          )) : (
            <>
              <div><dt>Sort code</dt><dd className="num">{fmtSort(me.account?.sortCode)}</dd></div>
              <div><dt>Account number</dt><dd className="num">{me.account?.accountNumber ?? '—'}</dd></div>
            </>
          )}
          <div><dt>{t('Status')}</dt><dd><Pill status={me.status} /></dd></div>
          <div><dt>{t('Identity check')}</dt><dd>{me.kycStatus ?? '—'}{me.riskRating ? ` · ${t('risk {level}', { level: me.riskRating.toLowerCase() })}` : ''}</dd></div>
        </dl>
      </section>
      <section className="panel stack">
        <h2>{t('Recent payments')}</h2>
        <PaymentList payments={payments.slice(0, 5)} open={open} />
      </section>
    </>
  );
}


// ---------------------------------------------------------------------------------------------
// Demo toolbar (dev and demo environments only, LLD section 16)
// ---------------------------------------------------------------------------------------------

function DemoBar({ me, mandates, credit, modules, notify, after }: { me: Me | null; mandates: Mandate[]; credit: CreditCards | null; modules: Modules; notify: (m: string) => void; after: () => void }) {
  const cc = credit?.accounts.find((a) => a.status === 'ACTIVE' || a.status === 'ARREARS');
  // Sample merchants, with amounts in the market's money (£3.50 in the UK).
  const merchants = [
    [demoAmount(3.5), 'Bean There Cafe', 'contactless', t('Cafe')],
    [demoAmount(45), 'Northwind Online', 'online', t('Online store')],
    [demoAmount(100), 'ATM Liverpool St', 'atm', t('ATM')],
    [demoAmount(400), 'Volt Electronics', 'chip', t('Electronics')],
  ];
  const [merchant, setMerchant] = useState(merchants[0].slice(0, 3).join('|'));
  const uk = market().code === 'uk';
  // Money in from another bank by the market's everyday scheme: Faster Payment in the UK, RTP, ACH, Aani, Bre-B elsewhere.
  const inScheme = uk ? label('FPS') : schemeChoices().find((x) => x.instant)?.name ?? schemeChoices()[0]?.name ?? '';
  const run = async (fn: () => Promise<string>) => {
    try {
      notify(await fn());
      setTimeout(after, 800);
    } catch (err) {
      notify(err instanceof ApiError ? err.message : t('Demo action failed'));
    }
  };
  const [amount, name, channel] = merchant.split('|');
  return (
    <div className="band">
      <div className="band-inner">
        <span className="tag">{t('Demo controls')}</span>
        <select id="merchant" aria-label="Merchant" value={merchant} onChange={(e) => setMerchant(e.target.value)}>
          {merchants.map(([a, n, ch, what]) => (
            <option key={n} value={`${a}|${n}|${ch}`}>{what} · {moneyShort(a)}{ch === 'contactless' || ch === 'chip' ? ` · ${t(ch)}` : ''}</option>
          ))}
        </select>
        <button className="bbtn primary" disabled={!me?.card} onClick={() => run(async () => {
          const d = await demo.tap(me!.card!.token, amount, name, channel);
          return d.decision === 'APPROVE' ? t('Approved {amount} at {merchant} ({ms} ms)', { amount: gbp(amount), merchant: name, ms: d.latencyMs })
            : t('Declined: {reason}', { reason: d.reason });
        })}>{t('Tap card')}</button>
        {has(modules, 'creditcards') && <><button className="bbtn" disabled={!cc} onClick={() => run(async () => {
          const d = await demo.tap(cc!.cardToken, amount, name, channel);
          return d.decision === 'APPROVE' ? `Credit card approved ${gbp(amount)} at ${name} (${d.latencyMs} ms)` : `Credit card declined: ${d.reason}`;
        })}>Tap credit card</button>
        <button className="bbtn" disabled={!cc} onClick={() => run(async () => {
          const s = await demo.creditStatement(cc!.accountId, 60);
          return `Thredd statement: ${gbp(s.balance)}, minimum ${gbp(s.minimumPayment)} due in 60 seconds (demo)`;
        })}>Credit statement</button></>}
        <button className="bbtn" disabled={!me?.account} onClick={() => run(async () => {
          await demo.receive(me!.account!.accountId, demoAmount(20));
          return t('{name} sent you {amount} by {scheme}', { name: 'Arjun', amount: moneyShort(demoAmount(20)), scheme: inScheme });
        })}>{t('Receive {amount}', { amount: moneyShort(demoAmount(20)) })}</button>
        {/* Bacs salaries and Direct Debits are UK-only so far. */}
        {uk && <><button className="bbtn" disabled={!me?.account} onClick={() => run(async () => {
          await demo.salary(me!.account!.accountId, '2500.00');
          return 'ACME LTD paid your salary of £2,500 by Bacs';
        })}>Salary (Bacs)</button>
        <button className="bbtn" disabled={!me?.account} onClick={() => run(async () => {
          await demo.newDirectDebit(me!.account!.accountId, 'Brightside Energy', '275431');
          return 'Brightside Energy set up a Direct Debit on your account';
        })}>New Direct Debit</button>
        <button className="bbtn" disabled={!mandates.some((m) => m.status === 'ACTIVE') && !mandates.length} onClick={() => run(async () => {
          const m = mandates.find((x) => x.status === 'ACTIVE') ?? mandates[0];
          await demo.collect(m.mandateRef, '45.00');
          return `${m.originatorName} collected £45 by Direct Debit`;
        })}>Collect Direct Debit</button></>}
        <button className="bbtn" disabled={!me?.kycCaseId} onClick={() => run(async () => {
          await demo.sanctionsHit(me!.kycCaseId!);
          return t('Atfinity rescreening raised a possible sanctions match');
        })}>{t('Sanctions hit')}</button>
        {dashboardUrl() && <a className="bbtn" href={dashboardUrl()!} target="_blank" rel="noreferrer"
          title={t('Grafana: see what the demo actions just did, as metrics, logs and traces')}>{t('Observability ↗')}</a>}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------------------------

/** Short customer-facing text for a pushed event, or null to refresh silently. */
function describe(type: string, d: Record<string, unknown>): string | null {
  const amount = gbp((d.amount as { value?: string } | undefined)?.value);
  const v = { amount, merchant: String(d.merchant), reason: String(d.reason), originator: String(d.originatorName),
    creditor: String(d.creditorName), debtor: String(d.debtorName) };
  switch (type) {
    case 'card.authorised': return t('Card payment {amount} at {merchant}', v);
    case 'card.declined': return t('Card declined at {merchant}: {reason}', v);
    case 'payment.completed': return d.type === 'DIRECT_DEBIT' ? `Direct Debit of ${amount} paid to ${d.originatorName}` : t('Payment of {amount} completed', v);
    case 'payment.held': return t('Payment of {amount} is waiting for approval by our team', v);
    case 'payment.queued': return market().code === 'uk' ? `CHAPS payment of ${amount} will go when CHAPS opens`
      : t('Payment of {amount} will go when the scheme opens', v);
    case 'payment.presented': return `${d.originatorName} will collect ${amount} by Direct Debit on ${fmtDay(String(d.dueDate))}`;
    case 'payment.returned': return `Direct Debit of ${amount} to ${d.originatorName} was not paid: ${d.reason}`;
    case 'payment.refunded': return `Refunded ${amount} under the Direct Debit Guarantee`;
    case 'directdebit.mandate_created': return `New Direct Debit set up for ${d.originatorName}`;
    case 'directdebit.mandate_cancelled': return `Direct Debit to ${d.originatorName} cancelled`;
    case 'directdebit.claim_refused': return `Refund not possible: ${d.reason}`;
    case 'schedule.created': return d.kind === 'ONE_OFF' ? t('Payment to {creditor} scheduled', v) : t('Standing order to {creditor} set up', v);
    case 'schedule.cancelled': return d.kind === 'ONE_OFF' ? t('Scheduled payment to {creditor} cancelled', v) : t('Standing order to {creditor} cancelled', v);
    case 'payment.rejected': return t('Payment of {amount} rejected: {reason}', v);
    case 'creditcard.offered': return `Credit card offer: ${gbp(String(d.creditLimit))} at ${d.purchaseApr}% APR`;
    case 'creditcard.declined': return 'Your credit card application was declined';
    case 'creditcard.referred': return 'Your credit card application is with an underwriter';
    case 'creditcard.opened': return `Your credit card ending ${d.last4} is ready`;
    case 'creditcard.repayment_completed': return 'Credit card repayment received';
    case 'creditcard.statement_ready': return `New credit card statement: minimum ${gbp(String(d.minimumPayment))} due ${d.dueDate}`;
    case 'creditcard.payment_missed': return `Credit card minimum payment missed: ${currencySymbol()}${d.lateFee} fee charged`;
    case 'payment.received': return d.status === 'FLAGGED' ? t('{amount} received and held for review', v)
      : d.scheme === 'BACS' ? `You received ${amount} from ${d.debtorName} by Bacs` : t('You received {amount} from {debtor}', v);
    case 'payment.released': return t('Held payment of {amount} released', v);
    case 'customer.status_changed': return d.to === 'FROZEN' ? t('Your account is under review') : d.to === 'ACTIVE' ? t('Your account is fully available') : null;
    case 'card.controls_changed': return t('Card settings updated');
    default: return null;
  }
}
