import { useState } from 'react';
import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import { Settings } from './components/settings/Settings';
import { type TabId } from '@voca/shared';
import './styles/global.css';

function App() {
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
                <div style={headerStyles.title}>История записей</div>
                <div style={headerStyles.subtitle}>Все ваши голосовые записи в одном месте</div>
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
                <div style={headerStyles.title}>Статистика</div>
                <div style={headerStyles.subtitle}>Ваши показатели использования</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>📊</div>
              <div style={styles.placeholderTitle}>Статистика в разработке</div>
              <div style={styles.placeholderText}>Здесь будет подробная статистика использования</div>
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
                <div style={headerStyles.title}>Интеграции</div>
                <div style={headerStyles.subtitle}>Подключите внешние сервисы</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>🔌</div>
              <div style={styles.placeholderTitle}>Интеграции в разработке</div>
              <div style={styles.placeholderText}>Здесь будут интеграции с Notion, Trello и другими сервисами</div>
            </div>
          </>
        );

      case 'ai-commands':
        return (
          <>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>AI-команды</div>
                <div style={headerStyles.subtitle}>Создавайте голосовые команды для AI</div>
              </div>
            </div>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>✨</div>
              <div style={styles.placeholderTitle}>AI-команды в разработке</div>
              <div style={styles.placeholderText}>Здесь будут ваши персональные голосовые команды</div>
            </div>
          </>
        );

      default:
        return (
          <div style={styles.placeholder}>
            <div style={styles.placeholderIcon}>🚧</div>
            <div style={styles.placeholderTitle}>Раздел в разработке</div>
            <div style={styles.placeholderText}>
              Раздел "<strong>{activeTab}</strong>" пока в разработке. Выберите другой раздел в меню слева.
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
  } as const,

  title: {
    fontSize: '15px',
    fontWeight: 500,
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
  } as const,

  placeholderText: {
    fontSize: '14px',
    color: 'var(--muted)',
    textAlign: 'center' as const,
    lineHeight: 1.6,
  } as const,
};

export default App;
