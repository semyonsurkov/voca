import { useState } from 'react';
import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import { type TabId } from '@voca/shared';
import './styles/global.css';

function App() {
  const [activeTab, setActiveTab] = useState<TabId>('dictation');

  const renderContent = () => {
    switch (activeTab) {
      case 'dictation':
        return (
          <>
            {/* Header */}
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>Голосовая диктовка</div>
                <div style={headerStyles.subtitle}>Нажмите и говорите — текст появится там, где вы работаете</div>
              </div>
              <div style={headerStyles.actions}>
                <button style={buttonStyles.btnGhost}>🌐 Русский</button>
                <button style={buttonStyles.btnPrimary}>+ Новая запись</button>
              </div>
            </div>

            {/* Dictation Area */}
            <DictationArea />

            {/* Transcript Box */}
            <TranscriptBox
              text="Нужно сделать редизайн главной страницы до конца недели. Попроси Лёшу проверить API-интеграцию..."
              isLive={true}
              aiEnabled={true}
            />

            {/* Stats */}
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
    justifyContent: 'space-between' as const,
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

  actions: {
    display: 'flex',
    gap: '8px',
  } as const,
};

const buttonStyles = {
  btnGhost: {
    padding: '7px 14px',
    borderRadius: '7px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    transition: 'all 0.15s',
    fontWeight: 500,
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border2)',
  } as const,

  btnPrimary: {
    padding: '7px 14px',
    borderRadius: '7px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    transition: 'all 0.15s',
    fontWeight: 500,
    background: 'var(--accent)',
    color: 'white',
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
