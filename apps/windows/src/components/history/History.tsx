import { useEffect, useState, type MouseEvent } from 'react';
import { ChevronDown, ChevronUp, Copy, Check, Trash2, FolderOpen, X } from 'lucide-react';
import { invoke } from '@tauri-apps/api/core';
import { useLanguage } from '../../contexts/LanguageContext';
import { useAuth } from '../../contexts/AuthContext';
import {
  listTranscriptHistory,
  searchTranscriptHistory,
  deleteTranscriptEntry,
  syncHistoryWithFileSystem,
  TRANSCRIPT_HISTORY_UPDATED_EVENT,
  type TranscriptHistoryEntry,
} from '../../lib/transcriptHistory';

type HistoryWindow = 'all' | 'today' | 'week' | 'month';

function formatRelativeTime(value: string, language: 'ru' | 'en') {
  const date = new Date(value);
  const now = new Date();
  const diffMs = now.getTime() - date.getTime();
  const diffDays = Math.floor(diffMs / (1000 * 60 * 60 * 24));

  // Сегодня — показываем время
  const isToday = date.toDateString() === now.toDateString();
  // Вчера
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const isYesterday = date.toDateString() === yesterday.toDateString();

  if (isToday) {
    // Формат: "Сегодня в 14:30" или просто "14:30"
    const time = date.toLocaleTimeString(language === 'ru' ? 'ru-RU' : 'en-US', {
      hour: '2-digit',
      minute: '2-digit',
    });
    return language === 'ru' ? `Сегодня, ${time}` : time;
  }

  if (isYesterday) {
    const time = date.toLocaleTimeString(language === 'ru' ? 'ru-RU' : 'en-US', {
      hour: '2-digit',
      minute: '2-digit',
    });
    return language === 'ru' ? `Вчера, ${time}` : (language === 'en' ? `Yesterday, ${time}` : time);
  }

  // Если меньше 7 дней — показываем день недели
  if (diffDays < 7) {
    const dayOfWeek = date.toLocaleDateString(language === 'ru' ? 'ru-RU' : 'en-US', {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
    });
    return dayOfWeek;
  }

  // Иначе — полная дата
  return date.toLocaleDateString(language === 'ru' ? 'ru-RU' : 'en-US', {
    day: '2-digit',
    month: '2-digit',
    year: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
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
  onDeleteClick,
}: {
  item: TranscriptHistoryEntry;
  language: 'ru' | 'en';
  wordsLabel: string;
  charactersLabel: string;
  modeOnlineLabel: string;
  modeOfflineLabel: string;
  onDeleteClick: (id: string) => void;
}) {
  const [isExpanded, setIsExpanded] = useState(false);
  const [copied, setCopied] = useState(false);
  const [showCopyPopup, setShowCopyPopup] = useState(false);
  const [hasAudioFile, setHasAudioFile] = useState(false);
  const displayText = item.transcript || (language === 'ru' ? 'Пустое распознавание' : 'Empty transcription');
  const canCopy = Boolean(item.transcript);
  const canExpand = displayText.length > 180;
  const appName = formatAppName(item.targetApp, language);

  // Check if transcript has audio file
  useEffect(() => {
    const checkAudioFile = async () => {
      try {
        await invoke('check_transcript_folder_exists', { id: item.id });
        setHasAudioFile(true);
      } catch {
        setHasAudioFile(false);
      }
    };
    checkAudioFile();
  }, [item.id]);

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

  const handleCopyMouseEnter = (e: React.MouseEvent<HTMLButtonElement>) => {
    if (!canCopy) return;
    e.currentTarget.style.background = 'var(--surface)';
    e.currentTarget.style.color = 'var(--text)';
    e.currentTarget.style.borderColor = 'var(--accent)';
  };

  const handleCopyMouseLeave = (e: React.MouseEvent<HTMLButtonElement>) => {
    e.currentTarget.style.background = 'transparent';
    e.currentTarget.style.color = 'var(--muted)';
    e.currentTarget.style.borderColor = 'var(--border2)';
  };

  const handleDelete = (event: MouseEvent<HTMLButtonElement>) => {
    event.stopPropagation();
    onDeleteClick(item.id);
  };

  const handleOpenFolder = async (event: MouseEvent<HTMLButtonElement>) => {
    event.stopPropagation();
    if (!hasAudioFile) return;
    try {
      await invoke('open_transcript_folder', { id: item.id });
    } catch (error) {
      console.error('Failed to open transcript folder:', error);
    }
  };

  const handleFolderMouseEnter = (e: React.MouseEvent<HTMLButtonElement>) => {
    if (!hasAudioFile) return;
    e.currentTarget.style.background = 'var(--surface)';
    e.currentTarget.style.color = 'var(--text)';
    e.currentTarget.style.borderColor = 'var(--accent)';
  };

  const handleFolderMouseLeave = (e: React.MouseEvent<HTMLButtonElement>) => {
    e.currentTarget.style.background = 'transparent';
    e.currentTarget.style.color = hasAudioFile ? 'var(--muted)' : 'var(--border)';
    e.currentTarget.style.borderColor = 'var(--border2)';
  };

  const handleDeleteMouseEnter = (e: React.MouseEvent<HTMLButtonElement>) => {
    e.currentTarget.style.background = 'rgba(239,68,68,0.2)';
    e.currentTarget.style.borderColor = 'rgba(239,68,68,0.5)';
    e.currentTarget.style.color = '#f87171';
  };

  const handleDeleteMouseLeave = (e: React.MouseEvent<HTMLButtonElement>) => {
    e.currentTarget.style.background = 'rgba(239,68,68,0.1)';
    e.currentTarget.style.borderColor = 'var(--border2)';
    e.currentTarget.style.color = '#f87171';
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
            onMouseEnter={handleCopyMouseEnter}
            onMouseLeave={handleCopyMouseLeave}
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

        <button
          type="button"
          style={{
            ...styles.copyIconButton,
            ...(!hasAudioFile && styles.copyButtonDisabled),
          }}
          onClick={handleOpenFolder}
          onMouseEnter={handleFolderMouseEnter}
          onMouseLeave={handleFolderMouseLeave}
          disabled={!hasAudioFile}
          title={hasAudioFile
            ? (language === 'ru' ? 'Открыть папку' : 'Open folder')
            : (language === 'ru' ? 'Нет аудио файла' : 'No audio file')}
        >
          <FolderOpen size={16} />
        </button>

        <button
          type="button"
          style={styles.deleteButton}
          onClick={handleDelete}
          onMouseEnter={handleDeleteMouseEnter}
          onMouseLeave={handleDeleteMouseLeave}
          title={language === 'ru' ? 'Удалить' : 'Delete'}
        >
          <Trash2 size={16} />
        </button>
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
  const [deleteConfirmId, setDeleteConfirmId] = useState<string | null>(null);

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
        // Сначала синхронизируем с файловой системой - удалим записи, папки которых удалены из проводника
        await syncHistoryWithFileSystem();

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

  const handleDeleteClick = (id: string) => {
    setDeleteConfirmId(id);
  };

  const handleConfirmDelete = async () => {
    if (!deleteConfirmId) return;

    try {
      await deleteTranscriptEntry(deleteConfirmId);
      setDeleteConfirmId(null);
      setRefreshTick((prev) => prev + 1);
    } catch (error) {
      setLoadError(error instanceof Error ? error.message : String(error));
    }
  };

  const handleCancelDelete = () => {
    setDeleteConfirmId(null);
  };

  const handleOpenFolder = async () => {
    try {
      await invoke('open_transcripts_folder');
    } catch (error) {
      console.error('Failed to open folder:', error);
    }
  };

  return (
    <>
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
                onDeleteClick={handleDeleteClick}
              />
            ))}
          </div>
        ) : (
          <div style={styles.emptyState}>
            {items.length === 0 ? t.history.empty : t.history.noResults}
          </div>
        )}

        {/* Кнопка открытия папки с записями */}
        <div style={styles.folderButtonContainer}>
          <button
            type="button"
            style={styles.folderButtonGlobal}
            onClick={handleOpenFolder}
          >
            <FolderOpen size={16} style={styles.folderButtonIcon} />
            {language === 'ru' ? 'Открыть папку с записями' : 'Open transcripts folder'}
          </button>
        </div>
      </div>

      {/* Модальное окно подтверждения удаления - вне контейнера */}
      {deleteConfirmId && (
        <div style={styles.modalOverlay} onClick={handleCancelDelete}>
          <div style={styles.modalContent} onClick={(e) => e.stopPropagation()}>
            <div style={styles.modalHeader}>
              <h3 style={styles.modalTitle}>
                {language === 'ru' ? 'Удалить запись?' : 'Delete entry?'}
              </h3>
              <button
                type="button"
                style={styles.modalClose}
                onClick={handleCancelDelete}
              >
                <X size={20} />
              </button>
            </div>
            <p style={styles.modalText}>
              {language === 'ru'
                ? 'Вы действительно хотите удалить эту запись? Это действие нельзя отменить.'
                : 'Are you sure you want to delete this entry? This action cannot be undone.'}
            </p>
            <div style={styles.modalActions}>
              <button
                type="button"
                style={styles.modalButtonCancel}
                onClick={handleCancelDelete}
              >
                {language === 'ru' ? 'Отмена' : 'Cancel'}
              </button>
              <button
                type="button"
                style={styles.modalButtonDelete}
                onClick={handleConfirmDelete}
              >
                {language === 'ru' ? 'Удалить' : 'Delete'}
              </button>
            </div>
          </div>
        </div>
      )}
    </>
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
    background: 'transparent',
    color: 'var(--muted)',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    transition: 'all 0.15s',
    marginLeft: '8px',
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

  deleteButtonWrapper: {
    position: 'relative' as const,
    display: 'inline-block',
    marginLeft: '8px',
  } as const,

  deleteIconButton: {
    padding: '8px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--muted)',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    transition: 'all 0.15s',
  } as const,

  deleteIconButtonConfirm: {
    background: 'rgba(239,68,68,0.15)',
    borderColor: 'rgba(239,68,68,0.4)',
    color: '#f87171',
  } as const,

  deletePopup: {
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

  deleteButton: {
    padding: '8px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'rgba(239,68,68,0.1)',
    color: '#f87171',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    transition: 'all 0.15s',
    marginLeft: '8px',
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

  folderButtonContainer: {
    display: 'flex',
    justifyContent: 'center' as const,
    padding: '16px 0 8px',
  } as const,

  folderButtonGlobal: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    padding: '10px 16px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    color: 'var(--text)',
    cursor: 'pointer',
    fontSize: '13px',
    fontFamily: 'inherit',
    transition: 'all 0.15s',
  } as const,

  folderButtonIcon: {
    flexShrink: 0,
  } as const,

  modalOverlay: {
    position: 'fixed' as const,
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    background: 'rgba(0, 0, 0, 0.6)',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    zIndex: 1000,
    padding: '20px',
  } as const,

  modalContent: {
    background: 'var(--surface)',
    borderRadius: '12px',
    border: '1px solid var(--border2)',
    padding: '24px',
    minWidth: '320px',
    maxWidth: '400px',
    width: '100%',
  } as const,

  modalHeader: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    marginBottom: '16px',
  } as const,

  modalTitle: {
    margin: 0,
    fontSize: '16px',
    fontWeight: 600,
    color: 'var(--text)',
  } as const,

  modalClose: {
    padding: '4px',
    borderRadius: '6px',
    border: 'none',
    background: 'transparent',
    color: 'var(--muted)',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    transition: 'all 0.15s',
  } as const,

  modalText: {
    margin: '0 0 20px',
    fontSize: '14px',
    lineHeight: 1.5,
    color: 'var(--text)',
  } as const,

  modalActions: {
    display: 'flex',
    gap: '10px',
    justifyContent: 'flex-end' as const,
  } as const,

  modalButtonCancel: {
    padding: '10px 16px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface2)',
    color: 'var(--text)',
    cursor: 'pointer',
    fontSize: '13px',
    fontFamily: 'inherit',
    transition: 'all 0.15s',
  } as const,

  modalButtonDelete: {
    padding: '10px 16px',
    borderRadius: '8px',
    border: '1px solid rgba(239,68,68,0.4)',
    background: 'rgba(239,68,68,0.15)',
    color: '#f87171',
    cursor: 'pointer',
    fontSize: '13px',
    fontFamily: 'inherit',
    transition: 'all 0.15s',
  } as const,
};
