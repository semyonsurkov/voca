import { useState } from 'react';
import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import { Settings } from './components/settings/Settings';
import { ThemeProvider } from './contexts/ThemeContext';
import { LanguageProvider, useLanguage } from './contexts/LanguageContext';
import { type TabId } from '@voca/shared';
import './styles/global.css';

function AppContent() {
  const { t } = useLanguage();
  const [activeTab, setActiveTab] = useState<TabId>('dictation');

  const renderContent = () => {
    switch (activeTab) {
      case 'dictation':
        return (
          <>
            <div style={headerStyles.container}>
              <div style={headerStyles.logo}>Voca</div>
            </div>

            <DictationArea />

            <TranscriptBox
              text="Нужно сделать редизайн главной страницы до конца недели. Попроси Лёшу проверить API-интеграцию..."
              isLive={true}
              aiEnabled={true}
            />

            <Stats />
          </>
        );

      case 'history':
        return (
          <>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.history.title}</div>
                <div style={headerStyles.subtitle}>{t.history.subtitle}</div>
              </div>
            </div>
            <History />
          </>
        );

      case 'stats':
        return (
          <>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.stats.title ?? t.stats.wordsToday}</div>
                <div style={headerStyles.subtitle}>{t.stats.subtitle ?? 'Ваши показатели использования'}</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>📊</div>
              <div style={styles.placeholderTitle}>{t.common.inDevelopment}</div>
              <div style={styles.placeholderText}>{t.stats.totalWords ?? 'Здесь будет подробная статистика использования'}</div>
            </div>
          </>
        );

      case 'settings':
        return <Settings />;

      case 'integrations':
        return (
          <>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.integrations.title}</div>
                <div style={headerStyles.subtitle}>{t.integrations.subtitle}</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>🔌</div>
              <div style={styles.placeholderTitle}>{t.integrations.comingSoon}</div>
              <div style={styles.placeholderText}>{t.integrations.comingSoonDesc}</div>
            </div>
          </>
        );

      case 'ai-commands':
        return (
          <>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.aiCommands.title}</div>
                <div style={headerStyles.subtitle}>{t.aiCommands.subtitle}</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>✨</div>
              <div style={styles.placeholderTitle}>{t.aiCommands.comingSoon}</div>
              <div style={styles.placeholderText}>{t.aiCommands.comingSoonDesc}</div>
            </div>
          </>
        );

      default:
        return (
          <div style={styles.placeholder}>
            <div style={styles.placeholderIcon}>🚧</div>
            <div style={styles.placeholderTitle}>{t.common.inDevelopment}</div>
            <div style={styles.placeholderText}>
              {t.common.inDevelopmentDesc.replace('{{section}}', activeTab)}
            </div>
          </div>
        );
    }
  };

  return (
    <MainLayout activeTab={activeTab} onTabChange={setActiveTab}>
      {renderContent()}
    </MainLayout>
  );
}

function App() {
  return (
    <ThemeProvider>
      <LanguageProvider>
        <AppContent />
      </LanguageProvider>
    </ThemeProvider>
  );
}

const headerStyles = {
  container: {
    padding: '20px 24px 16px',
    borderBottom: '1px solid var(--border)',
    display: 'flex',
    alignItems: 'center' as const,
  } as const,

  logo: {
    fontSize: '20px',
    fontWeight: 600,
    letterSpacing: '-0.5px',
    color: 'var(--text)',
  } as const,

  title: {
    fontSize: '15px',
    fontWeight: 500,
    color: 'var(--text)',
  } as const,

  subtitle: {
    fontSize: '12px',
    color: 'var(--muted)',
    marginTop: '2px',
  } as const,
};

const styles = {
  placeholder: {
    display: 'flex',
    flexDirection: 'column' as const,
    alignItems: 'center',
    justifyContent: 'center',
    flex: 1,
    padding: '60px 20px',
  } as const,

  placeholderIcon: {
    fontSize: '48px',
    marginBottom: '16px',
  } as const,

  placeholderTitle: {
    fontSize: '18px',
    fontWeight: 500,
    marginBottom: '8px',
    color: 'var(--text)',
  } as const,

  placeholderText: {
    fontSize: '14px',
    color: 'var(--muted)',
    textAlign: 'center' as const,
    lineHeight: 1.6,
  } as const,
};

export default App;
