import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import './styles/global.css';

function App() {
  return (
    <MainLayout>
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

      {/* History */}
      <History />

      {/* Stats */}
      <Stats />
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

export default App;
