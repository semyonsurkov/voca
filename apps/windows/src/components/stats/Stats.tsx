import { useLanguage } from '../../contexts/LanguageContext';
import { useState, useEffect, useRef } from 'react';

interface StatItem {
  value: string;
  labelKey: 'wordsToday' | 'recordingTime';
}

const getStats = (language: 'ru' | 'en'): StatItem[] => [
  { value: '2 847', labelKey: 'wordsToday' },
  { value: language === 'en' ? '38 min' : '38 мин', labelKey: 'recordingTime' },
];

export function Stats() {
  const { t, language } = useLanguage();
  const stats = getStats(language);
  const [isCompact, setIsCompact] = useState(false);
  const containerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) {
      return;
    }

    const checkSize = () => {
      setIsCompact(container.clientWidth < 560);
    };

    checkSize();

    const observer = new ResizeObserver(() => {
      checkSize();
    });

    observer.observe(container);
    return () => observer.disconnect();
  }, []);

  return (
    <div ref={containerRef} style={{...styles.container, ...(isCompact && styles.containerCompact)}}>
      <div style={{...styles.card, ...(isCompact && styles.cardCompact)}}>
        {stats.map((stat, index) => (
          <div
            key={index}
            style={{
              ...styles.item,
              ...(isCompact && styles.itemCompact),
              ...(index === stats.length - 1
                ? (isCompact ? styles.itemLastCompact : styles.itemLast)
                : null),
            }}
          >
            <div style={{...styles.value, ...(isCompact && styles.valueCompact)}}>{stat.value}</div>
            <div style={{...styles.label, ...(isCompact && styles.labelCompact)}}>{t.stats[stat.labelKey]}</div>
          </div>
        ))}
      </div>
    </div>
  );
}

const styles = {
  container: {} as const,

  containerCompact: {} as const,

  card: {
    margin: '0 16px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    padding: '20px 24px',
    display: 'flex',
    gap: '0px',
  } as const,

  cardCompact: {
    margin: '0 16px',
    padding: '16px',
    flexDirection: 'column' as const,
  } as const,

  item: {
    flex: 1,
    textAlign: 'center' as const,
    borderRight: '1px solid var(--border)',
  } as const,

  itemCompact: {
    borderRight: 'none',
    borderBottom: '1px solid var(--border)',
    paddingBottom: '12px',
    marginBottom: '12px',
  } as const,

  itemLast: {
    borderRight: 'none',
  } as const,

  itemLastCompact: {
    borderRight: 'none',
    borderBottom: 'none',
    paddingBottom: 0,
    marginBottom: 0,
  } as const,

  value: {
    fontSize: '28px',
    fontWeight: 700,
    fontFamily: 'inherit',
    background: 'linear-gradient(135deg, var(--accent2), #c4b5fd)',
    WebkitBackgroundClip: 'text',
    WebkitTextFillColor: 'transparent',
    marginBottom: '4px',
  } as const,

  valueCompact: {
    fontSize: '22px',
  } as const,

  label: {
    fontSize: '12px',
    color: 'var(--muted)',
  } as const,

  labelCompact: {
    fontSize: '11px',
  } as const,
};
