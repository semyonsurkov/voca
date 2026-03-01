import { useEffect, useState, type FormEvent } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import { useLanguage } from '../../contexts/LanguageContext';

type AuthView = 'sign-in' | 'sign-up';

export function AuthScreen() {
  const { t, language, setLanguage } = useLanguage();
  const {
    error,
    clearError,
    continueLocally,
    signInWithProvider,
    signInWithEmail,
    signInWithPassword,
    signUpWithPassword,
  } = useAuth();
  const [view, setView] = useState<AuthView>('sign-in');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [isCompact, setIsCompact] = useState(() => window.innerWidth < 920);

  useEffect(() => {
    const handleResize = () => setIsCompact(window.innerWidth < 920);
    window.addEventListener('resize', handleResize);
    return () => window.removeEventListener('resize', handleResize);
  }, []);

  const switchView = (nextView: AuthView) => {
    setView(nextView);
    setMessage(null);
    clearError();
  };

  const handleProviderSignIn = async (provider: 'google' | 'apple') => {
    setMessage(null);
    clearError();
    setIsSubmitting(true);
    await signInWithProvider(provider);
    setIsSubmitting(false);
  };

  const handlePasswordSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();

    const normalizedEmail = email.trim();
    if (!normalizedEmail || !password) {
      return;
    }

    setMessage(null);
    clearError();
    setIsSubmitting(true);

    const success =
      view === 'sign-in'
        ? await signInWithPassword(normalizedEmail, password)
        : await signUpWithPassword(normalizedEmail, password);

    if (success) {
      if (view === 'sign-up') {
        setMessage(t.auth.signUpSuccess);
      }
    }

    setIsSubmitting(false);
  };

  const handleMagicLink = async () => {
    const normalizedEmail = email.trim();
    if (!normalizedEmail) {
      return;
    }

    setMessage(null);
    clearError();
    setIsSubmitting(true);
    const success = await signInWithEmail(normalizedEmail);
    setIsSubmitting(false);

    if (success) {
      setMessage(t.auth.magicLinkSent);
    }
  };

  return (
    <div style={styles.page}>
      <div style={styles.backgroundGlow} />
      <div style={styles.languageSwitch}>
        <button
          type="button"
          style={{
            ...styles.languageButton,
            ...(language === 'ru' ? styles.languageButtonActive : {}),
          }}
          onClick={() => setLanguage('ru')}
        >
          RU
        </button>
        <button
          type="button"
          style={{
            ...styles.languageButton,
            ...(language === 'en' ? styles.languageButtonActive : {}),
          }}
          onClick={() => setLanguage('en')}
        >
          EN
        </button>
      </div>

      <div
        style={{
          ...styles.shell,
          ...(isCompact ? styles.shellCompact : {}),
        }}
      >
        <div
          style={{
            ...styles.hero,
            ...(isCompact ? styles.heroCompact : {}),
          }}
        >
          <div style={styles.brand}>Voca</div>
          <div style={styles.heroTitle}>{t.auth.authRequiredTitle}</div>
          <div style={styles.heroText}>{t.auth.authRequiredDesc}</div>
          <div style={styles.heroMeta}>
            <span style={styles.heroMetaLabel}>{t.auth.continueWith}</span>
            <span style={styles.heroMetaValue}>{t.auth.google}</span>
          </div>
        </div>

        <div style={styles.card}>
          <div style={styles.tabs}>
            <button
              type="button"
              style={{
                ...styles.tabButton,
                ...(view === 'sign-in' ? styles.tabButtonActive : {}),
              }}
              onClick={() => switchView('sign-in')}
            >
              {t.auth.signIn}
            </button>
            <button
              type="button"
              style={{
                ...styles.tabButton,
                ...(view === 'sign-up' ? styles.tabButtonActive : {}),
              }}
              onClick={() => switchView('sign-up')}
            >
              {t.auth.signUp}
            </button>
          </div>

          <div style={styles.cardTitle}>
            {view === 'sign-in' ? t.auth.signInTitle : t.auth.signUpTitle}
          </div>
          <div style={styles.cardText}>
            {view === 'sign-in' ? t.auth.signInDesc : t.auth.signUpDesc}
          </div>

          <div style={styles.primaryProvider}>
            <button
              type="button"
              style={styles.googleButton}
              onClick={() => handleProviderSignIn('google')}
              disabled={isSubmitting}
            >
              {t.auth.google}
            </button>
          </div>

          <div style={styles.secondaryLabel}>{t.auth.secondaryProviders}</div>
          <div style={styles.secondaryProviders}>
            <button
              type="button"
              style={styles.secondaryButton}
              onClick={() => handleProviderSignIn('apple')}
              disabled={isSubmitting}
            >
              {t.auth.apple}
            </button>
            {language === 'ru' && (
              <button
                type="button"
                style={styles.secondaryButton}
                onClick={() => {
                  setMessage(t.auth.yandexNotice);
                  clearError();
                }}
              >
                {t.auth.yandex}
              </button>
            )}
          </div>

          <form style={styles.form} onSubmit={handlePasswordSubmit}>
            <label style={styles.field}>
              <span style={styles.fieldLabel}>{t.auth.email}</span>
              <input
                type="email"
                value={email}
                onChange={(event) => setEmail(event.currentTarget.value)}
                placeholder={t.auth.emailPlaceholder}
                style={styles.input}
                autoComplete="email"
              />
            </label>

            <label style={styles.field}>
              <span style={styles.fieldLabel}>{t.auth.password}</span>
              <input
                type="password"
                value={password}
                onChange={(event) => setPassword(event.currentTarget.value)}
                placeholder={t.auth.passwordPlaceholder}
                style={styles.input}
                autoComplete={view === 'sign-in' ? 'current-password' : 'new-password'}
              />
            </label>

            <button type="submit" style={styles.submitButton} disabled={isSubmitting}>
              {isSubmitting
                ? '...'
                : view === 'sign-in'
                ? t.auth.signInWithPassword
                : t.auth.signUpWithPassword}
            </button>
          </form>

          <div style={styles.magicLinkRow}>
            <span style={styles.magicLinkHint}>{t.auth.magicLinkHint}</span>
            <button
              type="button"
              style={styles.linkButton}
              onClick={handleMagicLink}
              disabled={isSubmitting}
            >
              {t.auth.sendMagicLink}
            </button>
          </div>

          <button
            type="button"
            style={styles.localButton}
            onClick={() => {
              setMessage(null);
              clearError();
              continueLocally();
            }}
          >
            {t.auth.continueLocal}
          </button>
          <div style={styles.localHint}>{t.auth.continueLocalDesc}</div>

          {message && <div style={styles.message}>{message}</div>}
          {error && <div style={styles.error}>{error}</div>}
        </div>
      </div>
    </div>
  );
}

const styles = {
  page: {
    minHeight: '100vh',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    padding: '24px',
    position: 'relative' as const,
    overflow: 'hidden' as const,
    background:
      'radial-gradient(circle at top left, rgba(59,130,246,0.22), transparent 36%), radial-gradient(circle at bottom right, rgba(16,185,129,0.18), transparent 30%), linear-gradient(135deg, var(--surface) 0%, #121722 100%)',
  } as const,

  backgroundGlow: {
    position: 'absolute' as const,
    inset: '10% auto auto 8%',
    width: '280px',
    height: '280px',
    borderRadius: '50%',
    background: 'rgba(59,130,246,0.12)',
    filter: 'blur(50px)',
    pointerEvents: 'none' as const,
  } as const,

  languageSwitch: {
    position: 'absolute' as const,
    top: '20px',
    right: '20px',
    display: 'flex',
    gap: '6px',
    padding: '6px',
    borderRadius: '999px',
    background: 'rgba(15,23,42,0.65)',
    border: '1px solid rgba(148,163,184,0.2)',
    zIndex: 2,
  } as const,

  languageButton: {
    padding: '8px 10px',
    borderRadius: '999px',
    border: 'none',
    background: 'transparent',
    color: '#cbd5e1',
    fontSize: '11px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  languageButtonActive: {
    background: '#2563eb',
    color: 'white',
  } as const,

  shell: {
    width: '100%',
    maxWidth: '1040px',
    display: 'grid',
    gridTemplateColumns: 'minmax(280px, 1fr) minmax(320px, 440px)',
    gap: '20px',
    position: 'relative' as const,
    zIndex: 1,
  } as const,

  shellCompact: {
    gridTemplateColumns: '1fr',
    maxWidth: '520px',
  } as const,

  hero: {
    padding: '32px',
    borderRadius: '24px',
    background: 'rgba(15,23,42,0.78)',
    border: '1px solid rgba(148,163,184,0.18)',
    backdropFilter: 'blur(16px)',
    display: 'flex',
    flexDirection: 'column' as const,
    justifyContent: 'space-between' as const,
    minHeight: '480px',
  } as const,

  heroCompact: {
    minHeight: 'auto',
    padding: '24px',
  } as const,

  brand: {
    fontSize: '15px',
    fontWeight: 700,
    letterSpacing: '0.08em',
    textTransform: 'uppercase' as const,
    color: '#93c5fd',
  } as const,

  heroTitle: {
    marginTop: '24px',
    fontSize: '40px',
    lineHeight: 1.05,
    fontWeight: 700,
    color: '#f8fafc',
    maxWidth: '420px',
  } as const,

  heroText: {
    marginTop: '14px',
    fontSize: '15px',
    lineHeight: 1.7,
    color: '#cbd5e1',
    maxWidth: '460px',
  } as const,

  heroMeta: {
    marginTop: 'auto',
    display: 'inline-flex',
    alignItems: 'center' as const,
    gap: '10px',
    padding: '10px 12px',
    borderRadius: '12px',
    background: 'rgba(30,41,59,0.72)',
    border: '1px solid rgba(148,163,184,0.16)',
    width: 'fit-content',
  } as const,

  heroMetaLabel: {
    fontSize: '11px',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.08em',
    color: '#94a3b8',
  } as const,

  heroMetaValue: {
    fontSize: '13px',
    fontWeight: 600,
    color: '#f8fafc',
  } as const,

  card: {
    padding: '24px',
    borderRadius: '24px',
    background: 'rgba(255,255,255,0.96)',
    border: '1px solid rgba(226,232,240,0.9)',
    boxShadow: '0 24px 80px rgba(2, 8, 23, 0.28)',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '16px',
  } as const,

  tabs: {
    display: 'grid',
    gridTemplateColumns: '1fr 1fr',
    gap: '6px',
    padding: '4px',
    borderRadius: '14px',
    background: '#e2e8f0',
  } as const,

  tabButton: {
    padding: '10px 12px',
    borderRadius: '10px',
    border: 'none',
    background: 'transparent',
    color: '#475569',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  tabButtonActive: {
    background: 'white',
    color: '#0f172a',
    boxShadow: '0 1px 2px rgba(15, 23, 42, 0.08)',
  } as const,

  cardTitle: {
    fontSize: '22px',
    lineHeight: 1.15,
    fontWeight: 700,
    color: '#0f172a',
  } as const,

  cardText: {
    fontSize: '13px',
    lineHeight: 1.6,
    color: '#475569',
  } as const,

  primaryProvider: {
    display: 'flex',
  } as const,

  googleButton: {
    width: '100%',
    padding: '13px 14px',
    borderRadius: '14px',
    border: 'none',
    background: 'linear-gradient(135deg, #1d4ed8 0%, #2563eb 100%)',
    color: 'white',
    fontSize: '14px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  secondaryLabel: {
    fontSize: '11px',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.08em',
    color: '#64748b',
  } as const,

  secondaryProviders: {
    display: 'flex',
    gap: '8px',
    flexWrap: 'wrap' as const,
  } as const,

  secondaryButton: {
    flex: 1,
    minWidth: '120px',
    padding: '11px 12px',
    borderRadius: '12px',
    border: '1px solid #cbd5e1',
    background: '#f8fafc',
    color: '#0f172a',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  form: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '12px',
  } as const,

  field: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '6px',
  } as const,

  fieldLabel: {
    fontSize: '12px',
    fontWeight: 600,
    color: '#334155',
  } as const,

  input: {
    width: '100%',
    padding: '12px 14px',
    borderRadius: '12px',
    border: '1px solid #cbd5e1',
    background: 'white',
    color: '#0f172a',
    fontSize: '14px',
    fontFamily: 'inherit',
    outline: 'none',
    boxSizing: 'border-box' as const,
  } as const,

  submitButton: {
    marginTop: '4px',
    width: '100%',
    padding: '13px 14px',
    borderRadius: '14px',
    border: 'none',
    background: '#0f172a',
    color: 'white',
    fontSize: '14px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  magicLinkRow: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    gap: '12px',
    flexWrap: 'wrap' as const,
    paddingTop: '4px',
  } as const,

  magicLinkHint: {
    fontSize: '12px',
    color: '#64748b',
    lineHeight: 1.5,
  } as const,

  linkButton: {
    border: 'none',
    background: 'transparent',
    color: '#2563eb',
    fontSize: '12px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
    padding: 0,
  } as const,

  localButton: {
    width: '100%',
    padding: '12px 14px',
    borderRadius: '14px',
    border: '1px solid #cbd5e1',
    background: '#f8fafc',
    color: '#0f172a',
    fontSize: '13px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  localHint: {
    marginTop: '-6px',
    fontSize: '12px',
    lineHeight: 1.6,
    color: '#64748b',
  } as const,

  message: {
    padding: '12px 14px',
    borderRadius: '14px',
    background: 'rgba(34,197,94,0.12)',
    color: '#166534',
    fontSize: '12px',
    lineHeight: 1.6,
  } as const,

  error: {
    padding: '12px 14px',
    borderRadius: '14px',
    background: 'rgba(239,68,68,0.1)',
    color: '#b91c1c',
    fontSize: '12px',
    lineHeight: 1.6,
  } as const,
};
