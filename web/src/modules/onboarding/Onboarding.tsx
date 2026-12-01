// Onboarding module: sign-up and the onboarding saga's progress (Atfinity identity check, Essence account, and a
// Thredd debit card when the bank runs the debit cards module).
import { useEffect, useState } from 'react';
import { api, auth, ApiError, type Onboarding } from '../../shared/api';
import { fmtSort } from '../../shared/format';
import { OPTION_LABELS, identityFields, identityOptions, identityProblem, isDate, signUpBody } from '../../shared/identityForm';
import { market } from '../../shared/market';
import { t, type Lang } from '../../shared/i18n';
import { LanguageSwitch } from '../../shared/LanguageSwitch';
import { has, toModules, type Modules } from '../../shared/modules';

const ONBOARDING_STEPS = [
  ['CUSTOMER_CREATED', 'Customer record created'],
  ['WAITING_FOR_KYC', 'Identity check with Atfinity'],
  ['KYC_APPROVED', 'Identity check approved'],
  ['ACCOUNT_OPENED', 'Current account opened in Essence'],
  ['CARD_ISSUED', 'Debit card issued by Thredd'],
  ['ACTIVE', 'Account ready'],
] as const;
// The step labels above, for the translation check: t('Customer record created'), t('Identity check with Atfinity'),
// t('Identity check approved'), t('Current account opened in Essence'), t('Debit card issued by Thredd'), t('Account ready')
// ---------------------------------------------------------------------------------------------
// Sign-up and onboarding progress
// ---------------------------------------------------------------------------------------------

export function Welcome({ onReady, notify, onLanguage }: { onReady: (id: string) => void; notify: (m: string) => void; onLanguage?: (l: Lang) => void }) {
  const [form, setForm] = useState({
    name: auth.enabled ? '' : 'Priya Shah',
    email: auth.enabled ? '' : 'priya@example.com',
    customerType: 'INDIVIDUAL',
  });
  // The market's sign-up fields (none in the UK): tax or ID numbers, date of birth, address.
  const [identity, setIdentity] = useState<Record<string, string>>({});
  const extra = identityFields(form.customerType);
  const [onboardingId, setOnboardingId] = useState<string | null>(null);
  const [existing, setExisting] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const r = await api.signUp(signUpBody(form, identity));
      setOnboardingId(r.onboardingId);
    } catch (err) {
      notify(err instanceof ApiError ? err.message : t('Sign-up failed'));
    } finally {
      setBusy(false);
    }
  };

  if (onboardingId) return <OnboardingProgress id={onboardingId} onReady={onReady} onRestart={() => setOnboardingId(null)} />;

  return (
    <div className="welcome">
    <main className="shell narrow">
      <header className="stack">
        <span className="wordmark">Sutherland Banking Platform</span>
        {onLanguage && <LanguageSwitch onLanguage={onLanguage} />}
        <h1 className="intro">{market().code === 'uk' ? 'A UK current account, opened in a minute.' : t('A current account, opened in a minute.')}</h1>
        <p className="intro-sub">{t('Identity checked by Atfinity, account by Finastra, card by Thredd: all running on simulators. Staff work in the')} <a href="/staff">{t('Control Room')}</a>.</p>
      </header>
      <form className="panel stack" onSubmit={submit}>
        <h2>{t('Open an account')}</h2>
        <p className="muted">{t('Names containing “Reject” or “Refer” trigger those KYC outcomes in the Atfinity simulator.')}</p>
        <label className="field">{t('Full name')}
          <input id="name" required value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
        </label>
        <label className="field">{t('Email')}
          <input id="email" type="email" required value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
        </label>
        <label className="field">{t('Account type')}
          <select id="type" value={form.customerType} onChange={(e) => setForm({ ...form, customerType: e.target.value })}>
            <option value="INDIVIDUAL">{t('Personal')}</option>
            <option value="BUSINESS">{t('Business')}</option>
          </select>
        </label>
        {extra.map((f) => {
          const options = identityOptions(f);
          const id = `id-${f.name}`;
          return options ? (
            <label className="field" key={f.name}>{t(f.label)}
              <select id={id} required value={identity[f.name] ?? ''} onChange={(e) => setIdentity({ ...identity, [f.name]: e.target.value })}>
                <option value="" disabled>{t('Choose')}</option>
                {options.map((o) => <option key={o} value={o}>{t(OPTION_LABELS[o] ?? o)}</option>)}
              </select>
            </label>
          ) : (
            <label className="field" key={f.name}>{t(f.label)}
              <input id={id} required type={f.sensitive ? 'password' : isDate(f) ? 'date' : 'text'} autoComplete="off"
                value={identity[f.name] ?? ''}
                onChange={(e) => {
                  // The market's rule; the browser shows the hint ("must be 9 digits"), never the value.
                  e.target.setCustomValidity(identityProblem(f, e.target.value) ?? '');
                  setIdentity({ ...identity, [f.name]: e.target.value });
                }} />
            </label>
          );
        })}
        <button className="btn primary" disabled={busy}>{busy ? t('Starting…') : t('Open account')}</button>
      </form>
      {auth.enabled ? (
        <p className="muted small">{t('Signed in as')} <strong>{auth.username}</strong>. {t('This login is not linked to a bank account yet.')} <button className="linklike" onClick={auth.logout}>{t('Sign out')}</button></p>
      ) : (
      <form className="panel stack" onSubmit={(e) => { e.preventDefault(); if (existing.trim()) onReady(existing.trim()); }}>
        <h2>{t('Already a customer?')}</h2>
        <label className="field">{t('Customer ID')}
          <input id="existing" placeholder="0192f1c4-…" value={existing} onChange={(e) => setExisting(e.target.value)} />
        </label>
        <button className="btn">{t('Continue')}</button>
      </form>
      )}
    </main>
    </div>
  );
}

export function OnboardingProgress({ id, onReady, onRestart }: { id: string; onReady: (c: string) => void; onRestart: () => void }) {
  const [state, setState] = useState<Onboarding | null>(null);

  useEffect(() => {
    let stop = false;
    const tick = async () => {
      try {
        const s = await api.onboarding(id);
        if (!stop) setState(s);
        if (['COMPLETED', 'REJECTED', 'FAILED'].includes(s.status)) return;
      } catch {
        /* the saga may not have started yet */
      }
      if (!stop) setTimeout(tick, 1200);
    };
    tick();
    return () => { stop = true; };
  }, [id]);

  // A bank without the debit cards module issues no card at onboarding, so that step is not shown.
  const [modules, setModules] = useState<Modules>(null);
  useEffect(() => { api.modules().then((b) => setModules(toModules(b))).catch(() => setModules(null)); }, []);
  const steps = ONBOARDING_STEPS.filter(([s]) => s !== 'CARD_ISSUED' || has(modules, 'cards'));
  const reached = steps.findIndex(([s]) => s === state?.step);
  const done = state?.status === 'COMPLETED';
  return (
    <main className="shell narrow">
      <section className="panel stack">
        <p className="eyebrow">{t('Opening your account')}</p>
        <h2>{done ? t('Your account is ready') : state?.status === 'REJECTED' ? t('We could not open your account') : t('Setting things up…')}</h2>
        <ol className="steps">
          {steps.map(([step, label], i) => (
            <li key={step} className={i <= reached ? 'done' : i === reached + 1 && !state?.reason ? 'now' : ''}>{t(label)}</li>
          ))}
        </ol>
        {state?.reason && <p className="alert bad">{state.reason}</p>}
        {done && state?.customerId && (
          <>
            <dl className="kv">
              {state.identifier ? market().accountIdentifier.fields.filter((f) => state.identifier!.fields[f.name] && f.name !== 'accountType').map((f) => (
                <div key={f.name}><dt>{t(f.label)}</dt><dd className="num">{f.name === 'iban' ? state.identifier!.fields[f.name].replace(/(.{4})/g, '$1 ').trim() : state.identifier!.fields[f.name]}</dd></div>
              )) : (
                <>
                  <div><dt>Sort code</dt><dd className="num">{fmtSort(state.sortCode)}</dd></div>
                  <div><dt>Account number</dt><dd className="num">{state.accountNumber}</dd></div>
                </>
              )}
              {state.cardLast4 && <div><dt>{t('Card')}</dt><dd>•••• {state.cardLast4}</dd></div>}
            </dl>
            <button className="btn primary" onClick={() => onReady(state.customerId!)}>{t('Go to my account')}</button>
          </>
        )}
        {state && state.status !== 'COMPLETED' && state.reason && <button className="btn" onClick={onRestart}>{t('Start again')}</button>}
        <p className="muted mono small">{t('Onboarding {id}', { id })}</p>
      </section>
    </main>
  );
}
