import { useEffect, useRef, useState } from 'react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useAuth } from '../../contexts/AuthContext';
import {
  EMPTY_USAGE_STATS,
  getUserUsageStats,
  getAppUsageStats,
  TRANSCRIPT_HISTORY_UPDATED_EVENT,
  type UserUsageStats,
  type AppUsageEntry,
} from '../../lib/transcriptHistory';

function formatRecordingTime(totalSeconds: number, language: 'ru' | 'en') {
  if (totalSeconds <= 0) {
    return language === 'ru' ? '0 мин' : '0 min';
  }

  if (totalSeconds < 3600) {
    const minutes = Math.max(1, Math.round(totalSeconds / 60));
    return language === 'ru' ? `${minutes} мин` : `${minutes} min`;
  }

  const hours = totalSeconds / 3600;
  return language === 'ru' ? `${hours.toFixed(1)} ч` : `${hours.toFixed(1)} h`;
}

function formatLastSync(value: string, language: 'ru' | 'en') {
  return new Intl.DateTimeFormat(language === 'ru' ? 'ru-RU' : 'en-US', {
    dateStyle: 'medium',
    timeStyle: 'short',
  }).format(new Date(value));
}

export function Stats() {
  const { t, language } = useLanguage();
  const { mode, user } = useAuth();
  const [stats, setStats] = useState<UserUsageStats>(EMPTY_USAGE_STATS);
  const [appUsage, setAppUsage] = useState<AppUsageEntry[]>([]);
  const [isCompact, setIsCompact] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [refreshTick, setRefreshTick] = useState(0);
  const containerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) {
      return;
    }

    const checkSize = () => {
      setIsCompact(container.clientWidth < 720);
    };

    checkSize();

    const observer = new ResizeObserver(() => {
      checkSize();
    });

    observer.observe(container);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const handleRefresh = () => setRefreshTick((value) => value + 1);
    window.addEventListener(TRANSCRIPT_HISTORY_UPDATED_EVENT, handleRefresh);
    return () => window.removeEventListener(TRANSCRIPT_HISTORY_UPDATED_EVENT, handleRefresh);
  }, []);

  useEffect(() => {
    let cancelled = false;
    setIsLoading(true);
    setLoadError(null);

    getUserUsageStats()
      .then((nextStats) => {
        if (cancelled) {
          return;
        }

        setStats(nextStats ?? EMPTY_USAGE_STATS);
      })
      .catch((error) => {
        if (cancelled) {
          return;
        }

        setLoadError(error instanceof Error ? error.message : String(error));
        setStats(EMPTY_USAGE_STATS);
      })
      .finally(() => {
        if (!cancelled) {
          setIsLoading(false);
        }
      });

    return () => {
      cancelled = true;
    };
  }, [mode, refreshTick, user?.id]);

  useEffect(() => {
    let cancelled = false;

    getAppUsageStats()
      .then((data) => {
        if (cancelled) {
          return;
        }
        setAppUsage(data);
      })
      .catch((error) => {
        if (cancelled) {
          return;
        }
        console.error('Failed to load app usage:', error);
      });

    return () => {
      cancelled = true;
    };
  }, [mode, refreshTick, user?.id]);

  const statItems = [
    { value: String(stats.wordsToday), label: t.stats.wordsToday },
    { value: String(stats.requestsToday), label: t.stats.requestsToday },
    { value: String(stats.totalWords), label: t.stats.totalWords },
    { value: String(stats.totalCharacters), label: t.stats.totalCharacters },
    { value: formatRecordingTime(stats.totalRecordingSeconds, language), label: t.stats.recordingTime },
  ];

  let footerText = '';
  if (loadError) {
    footerText = loadError;
  } else if (!user) {
    footerText = t.auth.localModeDesc;
  } else if (stats.lastRequestAt) {
    footerText =
      language === 'ru'
        ? `Последняя синхронизация: ${formatLastSync(stats.lastRequestAt, language)}`
        : `Last sync: ${formatLastSync(stats.lastRequestAt, language)}`;
  } else {
    footerText = t.history.empty;
  }

  // Форматируем название приложения для отображения
  const formatAppName = (appName: string) => {
    if (appName === 'unknown' || !appName) {
      return language === 'ru' ? 'Неизвестно' : 'Unknown';
    }
    // Если путь к exe, извлекаем только имя файла
    if (appName.includes('\\')) {
      const parts = appName.split('\\');
      const filename = parts[parts.length - 1];
      return filename.replace('.exe', '');
    }
    return appName;
  };

  return (
    <div ref={containerRef} style={{ ...styles.container, ...(isCompact ? styles.containerCompact : {}) }}>
      <div style={{ ...styles.card, ...(isCompact && styles.cardCompact) }}>
        {statItems.map((stat) => (
          <div key={stat.label} style={styles.item}>
            <div style={styles.value}>{isLoading ? '...' : stat.value}</div>
            <div style={styles.label}>{stat.label}</div>
          </div>
        ))}
      </div>

      {/* Статистика по приложениям */}
      {appUsage.length > 0 && (
        <div style={styles.appUsageCard}>
          <div style={styles.appUsageHeader}>{t.stats.appUsage}</div>
          <div style={styles.appUsageList}>
            {appUsage.slice(0, 5).map((app) => (
              <div key={app.targetApp} style={styles.appUsageItem}>
                <div style={styles.appUsageName}>{formatAppName(app.targetApp)}</div>
                <div style={styles.appUsageCount}>{app.usageCount}</div>
              </div>
            ))}
          </div>
        </div>
      )}

      <div style={styles.footer}>{footerText}</div>
    </div>
  );
}

const styles = {
  container: {
    margin: '0 24px 20px',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '10px',
  } as const,

  containerCompact: {
    margin: '0 16px 20px',
  } as const,

  card: {
    margin: '0',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    padding: '18px',
    display: 'grid',
    gridTemplateColumns: 'repeat(auto-fit, minmax(140px, 1fr))',
    gridAutoRows: '1fr',
    gap: '12px',
  } as const,

  cardCompact: {
    gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))',
    padding: '14px',
  } as const,

  item: {
    display: 'flex',
    flexDirection: 'column' as const,
    justifyContent: 'center' as const,
    padding: '12px',
    borderRadius: '8px',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
    minHeight: '70px',
  } as const,

  value: {
    fontSize: '24px',
    fontWeight: 700,
    color: 'var(--text)',
    marginBottom: '4px',
    lineHeight: 1.1,
  } as const,

  label: {
    fontSize: '11px',
    color: 'var(--muted)',
    lineHeight: 1.4,
    textTransform: 'uppercase' as const,
    letterSpacing: '0.04em',
  } as const,

  footer: {
    fontSize: '12px',
    color: 'var(--muted)',
    lineHeight: 1.5,
    padding: '0 4px',
  } as const,

  appUsageCard: {
    margin: '0',
    marginBottom: '10px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    padding: '16px',
  } as const,

  appUsageHeader: {
    fontSize: '13px',
    fontWeight: 600,
    color: 'var(--text)',
    marginBottom: '12px',
  } as const,

  appUsageList: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '8px',
  } as const,

  appUsageItem: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    padding: '10px 12px',
    borderRadius: '8px',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
  } as const,

  appUsageName: {
    fontSize: '13px',
    color: 'var(--text)',
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    whiteSpace: 'nowrap' as const,
  } as const,

  appUsageCount: {
    fontSize: '12px',
    fontWeight: 600,
    color: 'var(--muted)',
    flexShrink: 0,
    marginLeft: '12px',
  } as const,
};
