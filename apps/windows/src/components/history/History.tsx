import { useEffect, useState, type MouseEvent } from 'react';
import { ChevronDown, ChevronUp, Copy, Check } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useAuth } from '../../contexts/AuthContext';
import {
  listTranscriptHistory,
  searchTranscriptHistory,
  TRANSCRIPT_HISTORY_UPDATED_EVENT,
  type TranscriptHistoryEntry,
} from '../../lib/transcriptHistory';

type HistoryWindow = 'all' | 'today' | 'week' | 'month';

function formatRelativeTime(value: string, language: 'ru' | 'en') {
  const diffMs = new Date(value).getTime() - Date.now();
  const diffSeconds = Math.round(diffMs / 1000);
  const absSeconds = Math.abs(diffSeconds);
  const rtf = new Intl.RelativeTimeFormat(language === 'ru' ? 'ru-RU' : 'en-US', {
    numeric: 'auto',
  });

  if (absSeconds < 60) {
    return rtf.format(diffSeconds, 'second');
  }

  const diffMinutes = Math.round(diffSeconds / 60);
  if (Math.abs(diffMinutes) < 60) {
    return rtf.format(diffMinutes, 'minute');
  }

  const diffHours = Math.round(diffSeconds / 3600);
  if (Math.abs(diffHours) < 24) {
    return rtf.format(diffHours, 'hour');
  }

  const diffDays = Math.round(diffSeconds / 86400);
  if (Math.abs(diffDays) < 30) {
    return rtf.format(diffDays, 'day');
  }

  return new Intl.DateTimeFormat(language === 'ru' ? 'ru-RU' : 'en-US', {
    dateStyle: 'medium',
    timeStyle: 'short',
  }).format(new Date(value));
}

function isWithinWindow(value: string, timeframe: HistoryWindow) {
  if (timeframe === 'all') {
    return true;
  }

  const createdAt = new Date(value).getTime();
  const now = Date.now();
  const diffMs = now - createdAt;

  if (timeframe === 'today') {
    return diffMs <= 24 * 60 * 60 * 1000;
  }

  if (timeframe === 'week') {
    return diffMs <= 7 * 24 * 60 * 60 * 1000;
  }

  return diffMs <= 30 * 24 * 60 * 60 * 1000;
}

function formatAppName(appName: string | null, language: 'ru' | 'en'): string {
  if (!appName || appName === 'unknown') {
    return language === 'ru' ? 'Неизвестно' : 'Unknown';
  }
  // Если путь к exe, извлекаем только имя файла
  if (appName.includes('\\')) {
    const parts = appName.split('\\');
    const filename = parts[parts.length - 1];
    return filename.replace('.exe', '');
  }
  return appName;
}

function HistoryItemCard({
  item,
  language,
  wordsLabel,
  charactersLabel,
  modeOnlineLabel,
  modeOfflineLabel,
}: {
  item: TranscriptHistoryEntry;
  language: 'ru' | 'en';
  wordsLabel: string;
  charactersLabel: string;
  modeOnlineLabel: string;
  modeOfflineLabel: string;
}) {
  const [isExpanded, setIsExpanded] = useState(false);
  const [copied, setCopied] = useState(false);
  const [showCopyPopup, setShowCopyPopup] = useState(false);
  const displayText = item.transcript || (language === 'ru' ? 'Пустое распознавание' : 'Empty transcription');
  const canCopy = Boolean(item.transcript);
  const canExpand = displayText.length > 180;
  const appName = formatAppName(item.targetApp, language);

  const handleCopy = async (event: MouseEvent<HTMLButtonElement>) => {
    event.stopPropagation();
    if (!canCopy) {
      return;
    }

    try {
      await navigator.clipboard.writeText(item.transcript);
      setCopied(true);
      setShowCopyPopup(true);
      window.setTimeout(() => {
        setCopied(false);
        setShowCopyPopup(false);
      }, 2000);
    } catch (error) {
      console.error('Failed to copy transcript:', error);
    }
  };

  return (
    <div
      style={styles.item}
      onClick={() => canExpand && setIsExpanded((value) => !value)}
    >
      <div style={styles.itemHeader}>
        <div style={styles.metaRow}>
          <span style={styles.time}>{formatRelativeTime(item.createdAt, language)}</span>
          {item.targetApp && (
            <span style={styles.appChip}>{appName}</span>
          )}
          <span style={styles.modeChip}>
            {item.transcriptionMode === 'offline' ? modeOfflineLabel : modeOnlineLabel}
          </span>
          <span style={styles.metaChip}>
            {item.wordCount} {wordsLabel}
          </span>
          <span style={styles.metaChip}>
            {item.characterCount} {charactersLabel}
          </span>
          <span style={styles.metaChip}>{item.durationSeconds}s</span>
        </div>
        {canExpand && (
          <span style={styles.expandIcon}>
            {isExpanded ? <ChevronUp size={16} /> : <ChevronDown size={16} />}
          </span>
        )}
      </div>

      <div
        style={{
          ...styles.text,
          ...(canExpand && !isExpanded ? styles.textCollapsed : {}),
          ...(!item.transcript ? styles.textEmpty : {}),
        }}
      >
        {displayText}
      </div>

      <div style={styles.itemActions}>
        <div style={styles.copyButtonWrapper}>
          <button
            type="button"
            style={{
              ...styles.copyIconButton,
              ...(canCopy ? {} : styles.copyButtonDisabled),
            }}
            onClick={handleCopy}
            disabled={!canCopy}
            title={canCopy ? (copied ? (language === 'ru' ? 'Скопировано!' : 'Copied!') : (language === 'ru' ? 'Копировать' : 'Copy')) : undefined}
          >
            {copied ? <Check size={16} /> : <Copy size={16} />}
          </button>
          {showCopyPopup && (
            <div style={styles.copyPopup}>
              {language === 'ru' ? 'Скопировано!' : 'Copied!'}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}

export function History() {
  const { t, language } = useLanguage();
  const { mode, user, useAccountMode } = useAuth();
  const [items, setItems] = useState<TranscriptHistoryEntry[]>([]);
  const [isLoading, setIsLoading] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [timeframe, setTimeframe] = useState<HistoryWindow>('all');
  const [refreshTick, setRefreshTick] = useState(0);

  useEffect(() => {
    const handleRefresh = () => setRefreshTick((value) => value + 1);
    window.addEventListener(TRANSCRIPT_HISTORY_UPDATED_EVENT, handleRefresh);
    return () => window.removeEventListener(TRANSCRIPT_HISTORY_UPDATED_EVENT, handleRefresh);
  }, []);

  // Загружаем историю с учетом поиска
  useEffect(() => {
    let cancelled = false;
    setIsLoading(true);
    setLoadError(null);

    const loadHistory = async () => {
      try {
        let history: TranscriptHistoryEntry[];
        if (search.trim()) {
          history = await searchTranscriptHistory(search);
        } else {
          history = await listTranscriptHistory();
        }

        if (!cancelled) {
          setItems(history);
        }
      } catch (error) {
        if (!cancelled) {
          setLoadError(error instanceof Error ? error.message : String(error));
          setItems([]);
        }
      } finally {
        if (!cancelled) {
          setIsLoading(false);
        }
      }
    };

    loadHistory();

    return () => {
      cancelled = true;
    };
  }, [mode, refreshTick, user?.id, search]);

  // Клиентская фильтрация по времени (так как поиск в БД не учитывает timeframe)
  const filteredItems = items.filter((item) => {
    return isWithinWindow(item.createdAt, timeframe);
  });

  const filters: Array<{ id: HistoryWindow; label: string }> = [
    { id: 'all', label: t.history.filterAll },
    { id: 'today', label: t.history.filterToday },
    { id: 'week', label: t.history.filterWeek },
    { id: 'month', label: t.history.filterMonth },
  ];

  const hasVisibleHistory = filteredItems.length > 0;

  return (
    <div style={styles.container}>
      {!user && (
        <div style={styles.localBanner}>
          <div>
            <div style={styles.localBannerTitle}>{t.auth.localModeTitle}</div>
            <div style={styles.localBannerText}>{t.auth.localModeDesc}</div>
          </div>
          <button
            type="button"
            style={styles.secondaryButton}
            onClick={() => useAccountMode()}
          >
            {t.auth.switchToAccount}
          </button>
        </div>
      )}

      <div style={styles.toolbar}>
        <input
          value={search}
          onChange={(event) => setSearch(event.currentTarget.value)}
          placeholder={t.history.search}
          style={styles.searchInput}
        />

        <div style={styles.filterGroup}>
          {filters.map((filter) => (
            <button
              key={filter.id}
              type="button"
              style={{
                ...styles.filterButton,
                ...(timeframe === filter.id ? styles.filterButtonActive : {}),
              }}
              onClick={() => setTimeframe(filter.id)}
            >
              {filter.label}
            </button>
          ))}
        </div>
      </div>

      {isLoading ? (
        <div style={styles.emptyState}>{t.history.loading}</div>
      ) : loadError ? (
        <div style={styles.error}>{loadError}</div>
      ) : hasVisibleHistory ? (
        <div style={styles.list}>
          {filteredItems.map((item) => (
            <HistoryItemCard
              key={item.id}
              item={item}
              language={language}
              wordsLabel={t.history.words}
              charactersLabel={t.history.characters}
              modeOnlineLabel={t.history.modeOnline}
              modeOfflineLabel={t.history.modeOffline}
            />
          ))}
        </div>
      ) : (
        <div style={styles.emptyState}>
          {items.length === 0 ? t.history.empty : t.history.noResults}
        </div>
      )}
    </div>
  );
}

const styles = {
  container: {
    padding: '16px 24px 24px',
    flex: 1,
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '16px',
  } as const,

  error: {
    padding: '10px 12px',
    borderRadius: '8px',
    background: 'rgba(239,68,68,0.12)',
    color: '#fda4af',
    fontSize: '12px',
    lineHeight: 1.5,
  } as const,

  localBanner: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    gap: '12px',
    padding: '14px 16px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    flexWrap: 'wrap' as const,
  } as const,

  localBannerTitle: {
    fontSize: '13px',
    fontWeight: 600,
    color: 'var(--text)',
    marginBottom: '4px',
  } as const,

  localBannerText: {
    fontSize: '12px',
    color: 'var(--muted)',
    lineHeight: 1.5,
    maxWidth: '620px',
  } as const,

  toolbar: {
    display: 'flex',
    gap: '8px',
    flexWrap: 'wrap' as const,
    alignItems: 'center' as const,
  } as const,

  searchInput: {
    flex: 1,
    minWidth: '220px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '8px',
    padding: '10px 12px',
    fontSize: '13px',
    color: 'var(--text)',
    fontFamily: 'inherit',
    outline: 'none',
  } as const,

  filterGroup: {
    display: 'flex',
    gap: '6px',
    flexWrap: 'wrap' as const,
  } as const,

  filterButton: {
    padding: '8px 12px',
    borderRadius: '999px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    color: 'var(--muted)',
    cursor: 'pointer',
    fontSize: '12px',
    fontFamily: 'inherit',
  } as const,

  filterButtonActive: {
    background: 'var(--accent)',
    color: 'white',
    borderColor: 'var(--accent)',
  } as const,

  secondaryButton: {
    padding: '10px 14px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    color: 'var(--text)',
    cursor: 'pointer',
    fontSize: '13px',
    fontFamily: 'inherit',
  } as const,

  list: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '10px',
  } as const,

  item: {
    width: '100%',
    textAlign: 'left' as const,
    padding: '14px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    cursor: 'pointer',
    fontFamily: 'inherit',
    color: 'inherit',
  } as const,

  itemHeader: {
    display: 'flex',
    alignItems: 'flex-start' as const,
    justifyContent: 'space-between' as const,
    gap: '8px',
    marginBottom: '10px',
  } as const,

  metaRow: {
    display: 'flex',
    gap: '6px',
    flexWrap: 'wrap' as const,
    alignItems: 'center' as const,
  } as const,

  time: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  modeChip: {
    fontSize: '10px',
    padding: '3px 8px',
    borderRadius: '999px',
    background: 'rgba(124,106,245,0.16)',
    color: 'var(--accent2)',
  } as const,

  appChip: {
    fontSize: '10px',
    padding: '3px 8px',
    borderRadius: '999px',
    background: 'rgba(34, 197, 94, 0.16)',
    color: '#22c55e',
    maxWidth: '120px',
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    whiteSpace: 'nowrap' as const,
  } as const,

  metaChip: {
    fontSize: '10px',
    padding: '3px 8px',
    borderRadius: '999px',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
    color: 'var(--muted)',
  } as const,

  expandIcon: {
    color: 'var(--muted)',
    flexShrink: 0,
    display: 'flex',
    alignItems: 'center' as const,
  } as const,

  text: {
    fontSize: '13px',
    color: 'var(--text)',
    lineHeight: 1.6,
    whiteSpace: 'pre-wrap' as const,
    overflowWrap: 'anywhere' as const,
  } as const,

  textCollapsed: {
    display: '-webkit-box',
    WebkitLineClamp: 3,
    WebkitBoxOrient: 'vertical',
    overflow: 'hidden',
  } as const,

  textEmpty: {
    color: 'var(--muted)',
    fontStyle: 'italic',
  } as const,

  itemActions: {
    display: 'flex',
    justifyContent: 'flex-end' as const,
    marginTop: '12px',
  } as const,

  copyButtonWrapper: {
    position: 'relative' as const,
    display: 'inline-block',
  } as const,

  copyIconButton: {
    padding: '8px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    transition: 'all 0.15s',
  } as const,

  copyButtonDisabled: {
    opacity: 0.45,
    cursor: 'default',
  } as const,

  copyPopup: {
    position: 'absolute' as const,
    top: '100%',
    right: 0,
    marginTop: '6px',
    padding: '6px 10px',
    borderRadius: '6px',
    background: 'var(--text)',
    color: 'var(--surface)',
    fontSize: '11px',
    fontWeight: 500,
    whiteSpace: 'nowrap' as const,
    animation: 'fadeIn 0.2s ease-out',
    pointerEvents: 'none' as const,
  } as const,

  copyButton: {
    padding: '8px 12px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    cursor: 'pointer',
    fontSize: '12px',
    fontFamily: 'inherit',
  } as const,

  emptyState: {
    padding: '20px',
    borderRadius: '10px',
    border: '1px dashed var(--border2)',
    color: 'var(--muted)',
    textAlign: 'center' as const,
    fontSize: '13px',
    background: 'var(--surface2)',
  } as const,
};
