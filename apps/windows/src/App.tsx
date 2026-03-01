import { useEffect, useRef, useState } from 'react';
import { listen } from '@tauri-apps/api/event';
import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import { Settings } from './components/settings/Settings';
import { AuthScreen } from './components/auth/AuthScreen';
import { ThemeProvider } from './contexts/ThemeContext';
import { LanguageProvider, useLanguage } from './contexts/LanguageContext';
import { AuthProvider, useAuth } from './contexts/AuthContext';
import { RecordingProvider, useRecordingContext } from './contexts/RecordingContext';
import { initAudioContext } from './utils/soundEffects';
import { invoke } from '@tauri-apps/api/core';
import { useRecordingIndicator } from './hooks/useRecordingIndicator';
import { type TabId } from '@voca/shared';
import './styles/global.css';

function AppContent() {
  const { t } = useLanguage();
  const { isConfigured, isReady, mode, user } = useAuth();
  const { isRecording, transcript, setTranscript, isLoading, error, startRecording, stopRecording } = useRecordingContext();
  const [activeTab, setActiveTab] = useState<TabId>('dictation');
  const uiText = t.sidebar.dictation === 'Dictation'
    ? {
        transcribing: 'Recognizing...',
        transcriptPlaceholder: 'Click the field below and start dictating...',
        statsSubtitle: 'Your usage metrics',
        statsPlaceholder: 'Detailed usage statistics will appear here.',
      }
    : {
        transcribing: 'Распознаю...',
        transcriptPlaceholder: 'Нажмите в поле ниже и начните диктовку...',
        statsSubtitle: 'Ваши показатели использования',
        statsPlaceholder: 'Здесь будет подробная статистика использования',
      };

  // Показываем индикатор записи при старте
  useRecordingIndicator(isRecording);

  // Рефы на актуальные функции — без перерегистрации слушателей при каждом рендере
  const startRef = useRef(startRecording);
  const stopRef = useRef(stopRecording);
  useEffect(() => { startRef.current = startRecording; }, [startRecording]);
  useEffect(() => { stopRef.current = stopRecording; }, [stopRecording]);

  // Инициализация AudioContext при первом рендере
  useEffect(() => {
    initAudioContext();
  }, []);

  // Проверяем наличие whisper runtime на старте, но ставим его по требованию
  // прямо перед первым оффлайн-распознаванием. Так избегаем дублей/гонок в dev.
  useEffect(() => {
    const checkWhisperAvailability = async () => {
      try {
        const hasWhisper = await invoke<boolean>('check_whisper');
        console.log(
          hasWhisper
            ? '✅ whisper runtime already exists'
            : 'ℹ️ whisper runtime missing, it will be installed on first offline transcription'
        );
      } catch (error) {
        console.error('❌ Failed to check whisper runtime:', error);
      }
    };

    checkWhisperAvailability();
  }, []);

  // Push-to-talk: Pressed → старт, Released → стоп
  // 1. Глобальный хук от Rust (работает во всех приложениях)
  useEffect(() => {
    let unlistenStart: (() => void) | undefined;
    let unlistenStop: (() => void) | undefined;
    let disposed = false;

    console.log('🎤 Setting up hotkey listeners for Ctrl+Win...');

    listen('recording-start', () => {
      console.log('🎤 recording-start event received from Rust!');
      return startRef.current();
    }).then((fn) => {
      if (disposed) {
        fn();
      } else {
        unlistenStart = fn;
        console.log('🎤 recording-start listener attached');
      }
    });
    listen('recording-stop', () => {
      console.log('🎤 recording-stop event received from Rust!');
      return stopRef.current();
    }).then((fn) => {
      if (disposed) {
        fn();
      } else {
        unlistenStop = fn;
        console.log('🎤 recording-stop listener attached');
      }
    });

    return () => {
      disposed = true;
      unlistenStart?.();
      unlistenStop?.();
    };
  }, []);

  // 2. Локальный хук для случая когда фокус на приложении WebView
  // Используем ref для отслеживания состояния без перерегистрации
  useEffect(() => {
    // Отслеживаем состояние нажатия локально
    let ctrlPressed = false;
    let winPressed = false;

    const handleKeyDown = (e: KeyboardEvent) => {
      // Отслеживаем Ctrl
      if (e.key === 'Control') {
        ctrlPressed = true;
      }
      // Отслеживаем Win (Meta)
      if (e.key === 'Meta' || e.key === 'Process') {
        winPressed = true;
      }

      // Если обе нажаты и запись не активна - стартуем
      if (ctrlPressed && winPressed && !isRecording && !isLoading) {
        console.log('🎤 Ctrl+Win pressed locally in WebView');
        e.preventDefault();
        startRef.current();
      }
    };

    const handleKeyUp = (e: KeyboardEvent) => {
      // Обновляем состояние
      if (e.key === 'Control') {
        ctrlPressed = false;
      }
      if (e.key === 'Meta' || e.key === 'Process') {
        winPressed = false;
      }

      // Если запись активна и отпустили любую из клавиш - стоп
      if (isRecording && (!ctrlPressed || !winPressed)) {
        console.log('🎤 Ctrl or Win released locally in WebView');
        e.preventDefault();
        stopRef.current();
      }
    };

    // Сбрасываем состояние при потере фокуса окна
    const handleBlur = () => {
      ctrlPressed = false;
      winPressed = false;
    };

    window.addEventListener('keydown', handleKeyDown);
    window.addEventListener('keyup', handleKeyUp);
    window.addEventListener('blur', handleBlur);

    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      window.removeEventListener('keyup', handleKeyUp);
      window.removeEventListener('blur', handleBlur);
    };
  }, [isRecording, isLoading]);

  const statusMessage = isLoading
    ? uiText.transcribing
    : error
    ? error
    : '';

  const placeholderText = uiText.transcriptPlaceholder;

  const renderContent = () => {
    switch (activeTab) {
      case 'dictation':
        return (
          <div style={pageStyles.container}>
            <div style={headerStyles.container}>
              <div style={headerStyles.logo}>Voca</div>
            </div>

            <DictationArea />

            <TranscriptBox
              text={transcript}
              placeholder={placeholderText}
              statusMessage={statusMessage}
              statusTone={error ? 'error' : 'default'}
              onChange={setTranscript}
              readOnly={isLoading}
              isLive={isRecording}
            />

            <Stats />
          </div>
        );

      case 'history':
        return (
          <div style={pageStyles.container}>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.history.title}</div>
                <div style={headerStyles.subtitle}>{t.history.subtitle}</div>
              </div>
            </div>
            <History />
          </div>
        );

      case 'stats':
        return (
          <div style={pageStyles.container}>
            <div style={headerStyles.container}>
              <div>
                <div style={headerStyles.title}>{t.stats.title}</div>
                <div style={headerStyles.subtitle}>{t.stats.subtitle ?? uiText.statsSubtitle}</div>
              </div>
            </div>
            <Stats />
          </div>
        );

      case 'settings':
        return <Settings />;

      case 'integrations':
        return (
          <div style={pageStyles.container}>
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
          </div>
        );

      case 'ai-commands':
        return (
          <div style={pageStyles.container}>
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
          </div>
        );

      default:
        return (
          <div style={pageStyles.container}>
            <div style={styles.placeholder}>
              <div style={styles.placeholderIcon}>🚧</div>
              <div style={styles.placeholderTitle}>{t.common.inDevelopment}</div>
              <div style={styles.placeholderText}>
                {t.common.inDevelopmentDesc.replace('{{section}}', activeTab)}
              </div>
            </div>
          </div>
        );
    }
  };

  if (isConfigured && mode === 'account' && !isReady) {
    return (
      <div style={styles.authState}>
        <div style={styles.authStateTitle}>{t.auth.loading}</div>
      </div>
    );
  }

  if (isConfigured && mode === 'account' && !user) {
    return <AuthScreen />;
  }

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
        <AuthProvider>
          <RecordingProvider>
            <AppContent />
          </RecordingProvider>
        </AuthProvider>
      </LanguageProvider>
    </ThemeProvider>
  );
}

const headerStyles = {
  container: {
    padding: '16px 20px 12px',
    borderBottom: '1px solid var(--border)',
    display: 'flex',
    alignItems: 'center' as const,
  } as const,

  logo: {
    fontSize: '18px',
    fontWeight: 600,
    letterSpacing: '-0.5px',
    color: 'var(--text)',
  } as const,

  title: {
    fontSize: '14px',
    fontWeight: 500,
    color: 'var(--text)',
  } as const,

  subtitle: {
    fontSize: '11px',
    color: 'var(--muted)',
    marginTop: '2px',
  } as const,
};

const pageStyles = {
  container: {
    display: 'flex',
    flexDirection: 'column' as const,
    width: '100%',
    minWidth: 0,
    maxWidth: '100%',
    overflowX: 'hidden' as const,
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

  authState: {
    minHeight: '100vh',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    background: 'linear-gradient(135deg, var(--surface) 0%, var(--surface2) 100%)',
    color: 'var(--text)',
    padding: '24px',
  } as const,

  authStateTitle: {
    fontSize: '16px',
    fontWeight: 600,
  } as const,
};

export default App;
