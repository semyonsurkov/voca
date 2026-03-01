import { LogIn } from 'lucide-react';
import { useAuth } from '../../contexts/AuthContext';
import { useLanguage } from '../../contexts/LanguageContext';

export function AuthButton() {
  const { language } = useLanguage();
  const { user, isConfigured, isReady, mode, useAccountMode } = useAuth();

  // Если Supabase не настроен или режим локальный — не показываем кнопку
  if (!isConfigured || mode === 'local') {
    return null;
  }

  // Ещё не готовы
  if (!isReady) {
    return null;
  }

  // Пользователь не вошёл — показываем кнопку входа
  if (!user) {
    return (
      <button
        style={styles.button}
        onClick={useAccountMode}
        onMouseEnter={(e) => e.currentTarget.style.background = 'var(--accent)'}
        onMouseLeave={(e) => e.currentTarget.style.background = 'var(--accent-muted, rgba(124,106,245,0.15))'}
      >
        <LogIn size={16} style={styles.icon} />
        {!language || language === 'ru' ? 'Войти' : 'Sign In'}
      </button>
    );
  }

  return null;
}

const styles = {
  button: {
    padding: '8px 12px',
    background: 'var(--accent-muted, rgba(124,106,245,0.15))',
    color: 'var(--accent)',
    border: 'none',
    borderRadius: '8px',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
    transition: 'all 0.15s',
    fontFamily: 'inherit',
    margin: '8px',
  } as const,

  icon: {
    flexShrink: 0,
  } as const,
};
