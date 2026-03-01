import { useEffect, useRef, useState } from 'react';
import { listen } from '@tauri-apps/api/event';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { LogOut, SlidersHorizontal } from 'lucide-react';
import { MainLayout } from './components/layout/MainLayout';
import { DictationArea } from './components/dictation/DictationArea';
import { TranscriptBox } from './components/dictation/TranscriptBox';
import { History } from './components/history/History';
import { Stats } from './components/stats/Stats';
import { Settings } from './components/settings/Settings';
import { AuthScreen } from './components/auth/AuthScreen';
import { AuthButton } from './components/auth/AuthButton';
import { ThemeProvider } from './contexts/ThemeContext';
import { LanguageProvider, useLanguage } from './contexts/LanguageContext';
import { HotkeyProvider, useHotkey } from './contexts/HotkeyContext';
import { AppPreferencesProvider, useAppPreferences } from './contexts/AppPreferencesContext';
import { AuthProvider, useAuth } from './contexts/AuthContext';
import { RecordingProvider, useRecordingContext } from './contexts/RecordingContext';
import { QueueProvider } from './contexts/QueueContext';
import { invoke } from '@tauri-apps/api/core';
import { useRecordingIndicator } from './hooks/useRecordingIndicator';
import { type TabId } from '@voca/shared';
import { isHotkeyMember, matchesHotkey, normalizeKeyboardEventKey } from './constants/hotkeys';
import './styles/global.css';

function readIdentityAvatar(user: NonNullable<ReturnType<typeof useAuth>['user']>) {
  for (const identity of user.identities ?? []) {
    const identityData = identity.identity_data as Record<string, unknown> | null;
    const avatarUrl =
      (typeof identityData?.avatar_url === 'string' && identityData.avatar_url) ||
      (typeof identityData?.picture === 'string' && identityData.picture);

    if (avatarUrl) {
      return avatarUrl;
    }
  }

  return null;
}

function AppContent() {
  const { t } = useLanguage();
  const { recordingHotkey } = useHotkey();
  const { showFlowBarAlways, showAppInTaskbar } = useAppPreferences();
  const {
    isConfigured,
    isReady,
    mode,
    user,
    signOut,
    pendingLocalImportCount,
    isImportingLocalHistory,
    syncLocalHistoryIntoAccount,
    dismissLocalHistoryImport,
  } = useAuth();
  const { isRecording, transcript, setTranscript, isLoading, error, startRecording, stopRecording } = useRecordingContext();
  const [activeTab, setActiveTab] = useState<TabId>('dictation');
  const [isAccountMenuOpen, setIsAccountMenuOpen] = useState(false);
  const [hasAvatarLoadError, setHasAvatarLoadError] = useState(false);
  const accountMenuRef = useRef<HTMLDivElement | null>(null);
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
  useRecordingIndicator(isRecording, showFlowBarAlways);

  useEffect(() => {
    if (typeof window === 'undefined' || !('__TAURI_INTERNALS__' in window)) {
      return;
    }

    void getCurrentWindow().setSkipTaskbar(!showAppInTaskbar).catch((taskbarError) => {
      console.error('Failed to update taskbar visibility:', taskbarError);
    });
  }, [showAppInTaskbar]);

  useEffect(() => {
    const handleClickOutside = (event: MouseEvent) => {
      if (!accountMenuRef.current) {
        return;
      }

      if (!accountMenuRef.current.contains(event.target as Node)) {
        setIsAccountMenuOpen(false);
      }
    };

    window.addEventListener('mousedown', handleClickOutside);
    return () => window.removeEventListener('mousedown', handleClickOutside);
  }, []);

  // Рефы на актуальные функции — без перерегистрации слушателей при каждом рендере
  const startRef = useRef(startRecording);
  const stopRef = useRef(stopRecording);
  useEffect(() => { startRef.current = startRecording; }, [startRecording]);
  useEffect(() => { stopRef.current = stopRecording; }, [stopRecording]);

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

    console.log('🎤 Setting up hotkey listeners for the configured shortcut...');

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
    const pressedKeys = new Set<string>();

    const handleKeyDown = (e: KeyboardEvent) => {
      const key = normalizeKeyboardEventKey(e.key);
      if (!key) {
        return;
      }

      pressedKeys.add(key);

      if (matchesHotkey(pressedKeys, recordingHotkey) && !isRecording && !isLoading) {
        console.log('🎤 Recording shortcut pressed locally in WebView');
        e.preventDefault();
        startRef.current();
      }
    };

    const handleKeyUp = (e: KeyboardEvent) => {
      const key = normalizeKeyboardEventKey(e.key);
      if (!key) {
        return;
      }

      pressedKeys.delete(key);

      if (isRecording && isHotkeyMember(key, recordingHotkey)) {
        console.log('🎤 Recording shortcut released locally in WebView');
        e.preventDefault();
        stopRef.current();
      }
    };

    const handleBlur = () => {
      pressedKeys.clear();
    };

    window.addEventListener('keydown', handleKeyDown);
    window.addEventListener('keyup', handleKeyUp);
    window.addEventListener('blur', handleBlur);

    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      window.removeEventListener('keyup', handleKeyUp);
      window.removeEventListener('blur', handleBlur);
    };
  }, [isLoading, isRecording, recordingHotkey]);

  const statusMessage = isLoading
    ? uiText.transcribing
    : error
    ? error
    : '';

  const placeholderText = uiText.transcriptPlaceholder;

  const userName =
    user?.user_metadata?.full_name ||
    user?.user_metadata?.name ||
    user?.email ||
    'User';
  const userMetadataAvatarUrl =
    typeof user?.user_metadata?.avatar_url === 'string'
      ? user.user_metadata.avatar_url
      : null;
  const userMetadataPicture =
    typeof user?.user_metadata?.picture === 'string'
      ? user.user_metadata.picture
      : null;
  const identityAvatarUrl = user ? readIdentityAvatar(user) : null;
  const userAvatarUrl =
    userMetadataAvatarUrl ||
    userMetadataPicture ||
    identityAvatarUrl ||
    null;
  const userInitials = userName
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part: string) => part[0]?.toUpperCase() ?? '')
    .join('') || 'U';

  useEffect(() => {
    setHasAvatarLoadError(false);
  }, [userAvatarUrl]);

  useEffect(() => {
    if (!user) {
      return;
    }

    console.log('Supabase auth user payload:', user);
    console.log('Avatar candidates:', {
      userMetadataAvatarUrl,
      userMetadataPicture,
      identityAvatarUrl,
      selectedAvatarUrl: userAvatarUrl,
      identities: user.identities?.map((identity) => ({
        provider: identity.provider,
        identityData: identity.identity_data,
      })),
    });
  }, [identityAvatarUrl, user, userAvatarUrl, userMetadataAvatarUrl, userMetadataPicture]);

  const renderAvatar = (
    size: { width: string; height: string },
    fallbackStyle: Record<string, unknown>,
  ) => {
    if (userAvatarUrl && !hasAvatarLoadError) {
      return (
        <img
          src={userAvatarUrl}
          alt={userName}
          style={{ ...accountStyles.avatarImageBase, ...size }}
          referrerPolicy="no-referrer"
          onLoad={() => {
            console.log('Avatar loaded successfully:', userAvatarUrl);
          }}
          onError={() => {
            console.error('Failed to load avatar image:', userAvatarUrl);
            setHasAvatarLoadError(true);
          }}
        />
      );
    }

    return <div style={fallbackStyle}>{userInitials}</div>;
  };

  const renderHeaderAction = () => {
    if (!user || mode !== 'account') {
      return <AuthButton />;
    }

    return (
      <div ref={accountMenuRef} style={accountStyles.wrapper}>
        <button
          type="button"
          style={accountStyles.trigger}
          onClick={() => setIsAccountMenuOpen((value) => !value)}
          aria-label={t.auth.accountMenuLabel}
        >
          {renderAvatar(
            { width: '36px', height: '36px' },
            accountStyles.avatarFallback,
          )}
        </button>

        {isAccountMenuOpen && (
          <div style={accountStyles.menu}>
            <div style={accountStyles.menuProfile}>
              {renderAvatar(
                { width: '40px', height: '40px' },
                accountStyles.menuAvatarFallback,
              )}
              <div style={accountStyles.meta}>
                <div style={accountStyles.name}>{userName}</div>
                <div style={accountStyles.email}>{user.email}</div>
              </div>
            </div>
            <button
              type="button"
              style={accountStyles.menuButton}
              onMouseEnter={(event) => {
                event.currentTarget.style.background = 'var(--surface2)';
              }}
              onMouseLeave={(event) => {
                event.currentTarget.style.background = 'transparent';
              }}
              onClick={() => {
                setActiveTab('settings');
                setIsAccountMenuOpen(false);
              }}
            >
              <SlidersHorizontal size={15} style={accountStyles.menuIcon} />
              {t.auth.accountSettings}
            </button>
            <button
              type="button"
              style={accountStyles.menuButton}
              onMouseEnter={(event) => {
                event.currentTarget.style.background = 'var(--surface2)';
              }}
              onMouseLeave={(event) => {
                event.currentTarget.style.background = 'transparent';
              }}
              onClick={() => {
                setIsAccountMenuOpen(false);
                void signOut();
              }}
            >
              <LogOut size={15} style={accountStyles.menuIcon} />
              {t.auth.signOut}
            </button>
          </div>
        )}
      </div>
    );
  };

  const renderLocalImportBanner = () => {
    if (mode !== 'account' || !user || pendingLocalImportCount === 0) {
      return null;
    }

    const count = pendingLocalImportCount;
    const description = t.auth.localImportDesc
      .replace('{{count}}', String(count))
      .replace('{{ending}}', count === 1 ? '' : 's');

    return (
      <div style={localImportStyles.banner}>
        <div style={localImportStyles.content}>
          <div style={localImportStyles.title}>{t.auth.localImportTitle}</div>
          <div style={localImportStyles.text}>{description}</div>
        </div>
        <div style={localImportStyles.actions}>
          <button
            type="button"
            style={localImportStyles.secondaryButton}
            onClick={dismissLocalHistoryImport}
            disabled={isImportingLocalHistory}
          >
            {t.auth.localImportSkip}
          </button>
          <button
            type="button"
            style={localImportStyles.primaryButton}
            onClick={() => {
              void syncLocalHistoryIntoAccount();
            }}
            disabled={isImportingLocalHistory}
          >
            {isImportingLocalHistory ? t.auth.localImportSyncing : t.auth.localImportSync}
          </button>
        </div>
      </div>
    );
  };

  const renderPageHeader = (title?: string, subtitle?: string) => (
    <div style={headerStyles.container}>
      {title ? (
        <div>
          <div style={headerStyles.title}>{title}</div>
          {subtitle ? <div style={headerStyles.subtitle}>{subtitle}</div> : null}
        </div>
      ) : (
        <div />
      )}
      {renderHeaderAction()}
    </div>
  );

  const renderContent = () => {
    switch (activeTab) {
      case 'dictation':
        return (
          <div style={pageStyles.container}>
            {renderPageHeader()}
            {renderLocalImportBanner()}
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
            {renderPageHeader(t.history.title, t.history.subtitle)}
            {renderLocalImportBanner()}
            <History />
          </div>
        );

      case 'stats':
        return (
          <div style={pageStyles.container}>
            {renderPageHeader(t.stats.title, t.stats.subtitle ?? uiText.statsSubtitle)}
            {renderLocalImportBanner()}
            <Stats />
          </div>
        );

      case 'settings':
        return (
          <div style={pageStyles.container}>
            {renderPageHeader()}
            {renderLocalImportBanner()}
            <Settings />
          </div>
        );

      case 'integrations':
        return (
          <div style={pageStyles.container}>
            {renderPageHeader(t.integrations.title, t.integrations.subtitle)}
            {renderLocalImportBanner()}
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
            {renderPageHeader(t.aiCommands.title, t.aiCommands.subtitle)}
            {renderLocalImportBanner()}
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
            {renderPageHeader()}
            {renderLocalImportBanner()}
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
        <HotkeyProvider>
          <AppPreferencesProvider>
            <AuthProvider>
              <RecordingProvider>
                <QueueProvider>
                  <AppContent />
                </QueueProvider>
              </RecordingProvider>
            </AuthProvider>
          </AppPreferencesProvider>
        </HotkeyProvider>
      </LanguageProvider>
    </ThemeProvider>
  );
}

const headerStyles = {
  container: {
    padding: '16px 20px 12px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    gap: '16px',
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

const accountStyles = {
  wrapper: {
    position: 'relative' as const,
    display: 'flex',
    justifyContent: 'flex-end' as const,
  } as const,

  trigger: {
    width: '38px',
    height: '38px',
    padding: 0,
    borderRadius: '999px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    cursor: 'pointer',
    fontFamily: 'inherit',
    boxShadow: '0 10px 24px rgba(0, 0, 0, 0.22)',
  } as const,

  avatarImageBase: {
    borderRadius: '50%',
    objectFit: 'cover' as const,
    flexShrink: 0,
  } as const,

  avatarFallback: {
    width: '100%',
    height: '100%',
    borderRadius: '50%',
    background: 'linear-gradient(135deg, var(--accent) 0%, var(--accent2) 100%)',
    color: 'white',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    fontSize: '11px',
    fontWeight: 700,
    flexShrink: 0,
  } as const,

  menuAvatarImage: {
    width: '40px',
    height: '40px',
    borderRadius: '50%',
    objectFit: 'cover' as const,
    flexShrink: 0,
  } as const,

  menuAvatarFallback: {
    width: '40px',
    height: '40px',
    borderRadius: '50%',
    background: 'linear-gradient(135deg, var(--accent) 0%, var(--accent2) 100%)',
    color: 'white',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    fontSize: '13px',
    fontWeight: 700,
    flexShrink: 0,
  } as const,

  meta: {
    minWidth: 0,
    flex: 1,
    textAlign: 'left' as const,
  } as const,

  name: {
    fontSize: '13px',
    fontWeight: 700,
    color: 'var(--text)',
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    whiteSpace: 'nowrap' as const,
  } as const,

  email: {
    marginTop: '2px',
    fontSize: '11px',
    color: 'var(--muted)',
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    whiteSpace: 'nowrap' as const,
  } as const,

  menu: {
    position: 'absolute' as const,
    top: 'calc(100% + 10px)',
    right: 0,
    width: '280px',
    padding: '10px',
    borderRadius: '16px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    boxShadow: '0 16px 40px rgba(0, 0, 0, 0.14)',
    zIndex: 20,
  } as const,

  menuProfile: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    padding: '8px 10px 12px',
    marginBottom: '6px',
    borderBottom: '1px solid var(--border)',
  } as const,

  menuButton: {
    width: '100%',
    padding: '10px 12px',
    borderRadius: '10px',
    border: 'none',
    background: 'transparent',
    color: 'var(--text)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    cursor: 'pointer',
    fontFamily: 'inherit',
    fontSize: '13px',
    fontWeight: 600,
    textAlign: 'left' as const,
    transition: 'background 0.15s ease',
  } as const,

  menuIcon: {
    flexShrink: 0,
    color: 'var(--muted)',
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

const localImportStyles = {
  banner: {
    margin: '0 20px 16px',
    padding: '14px 16px',
    borderRadius: '14px',
    border: '1px solid var(--border2)',
    background: 'linear-gradient(135deg, var(--surface2) 0%, var(--surface) 100%)',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    gap: '14px',
    flexWrap: 'wrap' as const,
  } as const,

  content: {
    minWidth: 0,
    flex: 1,
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '4px',
  } as const,

  title: {
    fontSize: '13px',
    fontWeight: 700,
    color: 'var(--text)',
  } as const,

  text: {
    fontSize: '12px',
    lineHeight: 1.55,
    color: 'var(--muted)',
  } as const,

  actions: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    flexWrap: 'wrap' as const,
  } as const,

  secondaryButton: {
    padding: '9px 12px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    fontSize: '12px',
    fontWeight: 600,
    cursor: 'pointer',
    fontFamily: 'inherit',
  } as const,

  primaryButton: {
    padding: '9px 12px',
    borderRadius: '10px',
    border: '1px solid var(--accent)',
    background: 'var(--accent)',
    color: 'white',
    fontSize: '12px',
    fontWeight: 700,
    cursor: 'pointer',
    fontFamily: 'inherit',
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
