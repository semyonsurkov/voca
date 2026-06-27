import { useEffect, useState, type FormEvent } from 'react';
import { HardDrive, KeyRound, Mail } from 'lucide-react';
import { FaGithub, FaGoogle } from 'react-icons/fa';
import { useAuth } from '../../contexts/AuthContext';
import { useLanguage } from '../../contexts/LanguageContext';

type AuthView = 'sign-in' | 'sign-up';
type AuthMethod = 'provider' | 'email';

export function AuthScreen() {
  const { t, language, setLanguage } = useLanguage();
  const {
    error,
    clearError,
    continueLocally,
    signInWithProvider,
    signInWithPassword,
    signUpWithPassword,
  } = useAuth();
  const [view, setView] = useState<AuthView>('sign-in');
  const [method, setMethod] = useState<AuthMethod>('provider');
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

  const openEmailForm = () => {
    setMethod('email');
    setMessage(null);
    clearError();
  };

  const handleProviderSignIn = async (provider: 'google' | 'github') => {
    setMethod('provider');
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

  return (
    <div
      style={{
        ...styles.page,
        ...(isCompact ? styles.pageCompact : {}),
      }}
    >
      <div style={styles.backgroundGlow} />
      <div style={styles.backgroundGlowWarm} />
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
            ...styles.card,
            ...(isCompact ? styles.cardCompact : {}),
          }}
        >
          <div style={styles.cardHeader}>
            <div style={styles.brand}>Voca</div>
            <div style={styles.cardTitle}>{t.auth.authRequiredTitle}</div>
            <div style={styles.cardText}>{t.auth.authRequiredDesc}</div>
          </div>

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
          <div style={styles.sectionHeader}>
            <div style={styles.sectionTitle}>
              {view === 'sign-in' ? t.auth.signInTitle : t.auth.signUpTitle}
            </div>
            <div style={styles.sectionText}>
              {view === 'sign-in' ? t.auth.signInDesc : t.auth.signUpDesc}
            </div>
          </div>

          <div style={styles.primaryProvider}>
            <button
              type="button"
              style={{
                ...styles.googleButton,
                ...(isSubmitting ? styles.buttonDisabled : {}),
              }}
              onClick={() => handleProviderSignIn('google')}
              disabled={isSubmitting}
            >
              <FaGoogle size={16} style={styles.googleBrandIcon} />
              {t.auth.google}
            </button>
          </div>

          <div style={styles.secondaryLabel}>{t.auth.secondaryProviders}</div>
          <div style={styles.secondaryProviders}>
            <button
              type="button"
              style={{
                ...styles.secondaryButton,
                ...(isSubmitting ? styles.buttonDisabled : {}),
              }}
              onClick={() => handleProviderSignIn('github')}
              disabled={isSubmitting}
            >
              <FaGithub size={16} style={styles.brandIcon} />
              {t.auth.github}
            </button>
            <button
              type="button"
              style={{
                ...styles.secondaryButton,
                ...(method === 'email' ? styles.secondaryButtonActive : {}),
              }}
              onClick={openEmailForm}
            >
              <Mail size={15} style={styles.buttonIcon} />
              {t.auth.email}
            </button>
          </div>

          {method === 'email' && (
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
                <KeyRound size={16} style={styles.buttonIcon} />
                {isSubmitting
                  ? '...'
                  : view === 'sign-in'
                  ? t.auth.signInWithPassword
                  : t.auth.signUpWithPassword}
              </button>
            </form>
          )}

          <button
            type="button"
            style={styles.localButton}
            onClick={() => {
              setMessage(null);
              clearError();
              continueLocally();
            }}
          >
            <HardDrive size={16} style={styles.buttonIcon} />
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
    background: 'var(--surface)',
  } as const,

  pageCompact: {
    padding: '16px',
  } as const,

  backgroundGlow: {
    position: 'absolute' as const,
    top: '-90px',
    left: '-80px',
    width: '280px',
    height: '280px',
    borderRadius: '50%',
    background: 'var(--accent-glow)',
    filter: 'blur(70px)',
    pointerEvents: 'none' as const,
  } as const,

  backgroundGlowWarm: {
    position: 'absolute' as const,
    right: '-70px',
    bottom: '-80px',
    width: '240px',
    height: '240px',
    borderRadius: '50%',
    background: 'var(--accent-warm-glow)',
    filter: 'blur(76px)',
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
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    zIndex: 2,
  } as const,

  languageButton: {
    padding: '8px 10px',
    borderRadius: '999px',
    border: 'none',
    background: 'transparent',
    color: 'var(--muted)',
    fontSize: '11px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  languageButtonActive: {
    background: 'var(--accent)',
    color: 'white',
  } as const,

  shell: {
    width: '100%',
    maxWidth: '560px',
    display: 'flex',
    justifyContent: 'center' as const,
    position: 'relative' as const,
    zIndex: 1,
  } as const,

  shellCompact: {
    maxWidth: '100%',
  } as const,

  brand: {
    fontSize: '14px',
    fontWeight: 700,
    letterSpacing: '0.06em',
    textTransform: 'uppercase' as const,
    color: 'var(--accent)',
  } as const,

  cardHeader: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '10px',
  } as const,

  card: {
    padding: '24px',
    borderRadius: '12px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    boxShadow: '0 10px 28px rgba(0, 0, 0, 0.10)',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '16px',
  } as const,

  cardCompact: {
    padding: '18px',
    gap: '14px',
  } as const,

  tabs: {
    display: 'grid',
    gridTemplateColumns: '1fr 1fr',
    gap: '6px',
    padding: '3px',
    borderRadius: '10px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
  } as const,

  tabButton: {
    padding: '10px 12px',
    borderRadius: '10px',
    border: '1px solid transparent',
    background: 'transparent',
    color: 'var(--muted)',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    fontFamily: 'inherit',
    boxSizing: 'border-box' as const,
  } as const,

  tabButtonActive: {
    background: 'var(--surface2)',
    color: 'var(--text)',
    borderColor: 'var(--border)',
  } as const,

  cardTitle: {
    fontSize: '22px',
    lineHeight: 1.15,
    fontWeight: 700,
    color: 'var(--text)',
  } as const,

  cardText: {
    fontSize: '13px',
    lineHeight: 1.6,
    color: 'var(--muted)',
  } as const,

  sectionHeader: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '6px',
  } as const,

  sectionTitle: {
    fontSize: '18px',
    lineHeight: 1.2,
    fontWeight: 700,
    color: 'var(--text)',
  } as const,

  sectionText: {
    fontSize: '13px',
    lineHeight: 1.6,
    color: 'var(--muted)',
  } as const,

  primaryProvider: {
    display: 'flex',
  } as const,

  googleButton: {
    width: '100%',
    padding: '12px 14px',
    borderRadius: '10px',
    border: '1px solid var(--accent)',
    background: 'var(--accent)',
    color: 'white',
    fontSize: '14px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
    display: 'inline-flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    gap: '8px',
    boxShadow: '0 8px 18px rgba(255, 95, 109, 0.16)',
  } as const,

  secondaryLabel: {
    fontSize: '11px',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.08em',
    color: 'var(--muted)',
  } as const,

  secondaryProviders: {
    display: 'flex',
    gap: '8px',
    flexWrap: 'wrap' as const,
  } as const,

  secondaryButton: {
    flex: 1,
    minWidth: '100px',
    padding: '11px 12px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    fontFamily: 'inherit',
    display: 'inline-flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    gap: '8px',
  } as const,

  secondaryButtonActive: {
    borderColor: 'var(--accent)',
    background: 'var(--accent-active)',
    color: 'var(--text)',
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
    color: 'var(--muted)',
  } as const,

  input: {
    width: '100%',
    padding: '10px 12px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    fontSize: '13px',
    fontFamily: 'inherit',
    outline: 'none',
    boxSizing: 'border-box' as const,
  } as const,

  submitButton: {
    marginTop: '4px',
    width: '100%',
    padding: '12px 14px',
    borderRadius: '10px',
    border: '1px solid var(--accent)',
    background: 'var(--accent)',
    color: 'white',
    fontSize: '14px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
    display: 'inline-flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    gap: '8px',
  } as const,

  buttonDisabled: {
    opacity: 0.6,
    cursor: 'not-allowed',
  } as const,

  localButton: {
    width: '100%',
    padding: '12px 14px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    fontSize: '13px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
    display: 'inline-flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    gap: '8px',
  } as const,

  localHint: {
    marginTop: '-6px',
    fontSize: '12px',
    lineHeight: 1.6,
    color: 'var(--muted)',
  } as const,

  message: {
    padding: '12px 14px',
    borderRadius: '10px',
    background: 'rgba(34,197,94,0.12)',
    border: '1px solid rgba(34,197,94,0.18)',
    color: '#166534',
    fontSize: '12px',
    lineHeight: 1.6,
  } as const,

  error: {
    padding: '12px 14px',
    borderRadius: '10px',
    background: 'rgba(239,68,68,0.1)',
    border: '1px solid rgba(239,68,68,0.18)',
    color: '#b91c1c',
    fontSize: '12px',
    lineHeight: 1.6,
  } as const,

  buttonIcon: {
    flexShrink: 0,
  } as const,

  brandIcon: {
    flexShrink: 0,
  } as const,

  googleBrandIcon: {
    flexShrink: 0,
    color: 'white',
  } as const,
};
