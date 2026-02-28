interface StatItem {
  value: string;
  label: string;
}

const stats: StatItem[] = [
  { value: '2 847', label: 'Слов сегодня' },
  { value: '38 мин', label: 'Время записи' },
  { value: '98.4%', label: 'Точность' },
  { value: '7 апп', label: 'Использовано' },
  { value: '×3.2', label: 'Быстрее набора' },
];

export function Stats() {
  return (
    <div style={styles.container}>
      {stats.map((stat, index) => (
        <div key={index} style={styles.item}>
          <div style={styles.value}>{stat.value}</div>
          <div style={styles.label}>{stat.label}</div>
        </div>
      ))}
    </div>
  );
}

const styles = {
  container: {
    display: 'flex',
    gap: 0,
    borderBottom: '1px solid var(--border)',
  } as const,

  item: {
    flex: 1,
    padding: '14px 20px',
    borderRight: '1px solid var(--border)',
    textAlign: 'center' as const,
  } as const,

  value: {
    fontSize: '22px',
    fontWeight: 600,
    fontFamily: 'Instrument Serif, serif',
    background: 'linear-gradient(135deg, var(--accent2), #c4b5fd)',
    WebkitBackgroundClip: 'text',
    WebkitTextFillColor: 'transparent',
  } as const,

  label: {
    fontSize: '11px',
    color: 'var(--muted)',
    marginTop: '2px',
  } as const,
};
