import { LogIn } from 'lucide-react';
import { useAuth } from '../../contexts/AuthContext';
import { useLanguage } from '../../contexts/LanguageContext';

export function AuthButton() {
  const { language } = useLanguage();
  const { user, isConfigured, isReady, useAccountMode } = useAuth();

  if (!isConfigured) {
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
        onMouseEnter={(e) => {
          e.currentTarget.style.background = 'var(--accent)';
          e.currentTarget.style.color = '#ffffff';
          e.currentTarget.style.borderColor = 'var(--accent)';
        }}
        onMouseLeave={(e) => {
          e.currentTarget.style.background = 'var(--accent-muted, rgba(124,106,245,0.14))';
          e.currentTarget.style.color = 'var(--accent)';
          e.currentTarget.style.borderColor = 'var(--border2)';
        }}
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
    padding: '10px 14px',
    background: 'var(--accent-muted, rgba(124,106,245,0.14))',
    color: 'var(--accent)',
    border: '1px solid var(--border2)',
    borderRadius: '12px',
    fontSize: '13px',
    fontWeight: 600,
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
    transition: 'all 0.15s',
    fontFamily: 'inherit',
    boxShadow: '0 10px 24px rgba(0, 0, 0, 0.12)',
  } as const,

  icon: {
    flexShrink: 0,
  } as const,
};
