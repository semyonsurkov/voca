import { useLanguage } from '../../contexts/LanguageContext';

interface StatItem {
  value: string;
  labelKey: keyof import('../../i18n/translations').Translations['ru']['stats'];
}

const getStats = (t: import('../../i18n/translations').Translations): StatItem[] => [
  { value: '2 847', labelKey: 'wordsToday' as const },
  { value: '38 мин', labelKey: 'recordingTime' as const },
];

export function Stats() {
  const { t } = useLanguage();
  const stats = getStats(t);

  return (
    <div style={styles.container}>
      <div style={styles.card}>
        {stats.map((stat, index) => (
          <div
            key={index}
            style={{
              ...styles.item,
              ...(index === stats.length - 1 && styles.itemLast),
            }}
          >
            <div style={styles.value}>{stat.value}</div>
            <div style={styles.label}>{t.stats[stat.labelKey]}</div>
          </div>
        ))}
      </div>
    </div>
  );
}

const styles = {
  container: {
    padding: '0 24px 24px',
  } as const,

  card: {
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '12px',
    padding: '20px 24px',
    display: 'flex',
    gap: 0,
  } as const,

  item: {
    flex: 1,
    textAlign: 'center' as const,
    borderRight: '1px solid var(--border)',
  } as const,

  itemLast: {
    borderRight: 'none',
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

  label: {
    fontSize: '12px',
    color: 'var(--muted)',
  } as const,
};
