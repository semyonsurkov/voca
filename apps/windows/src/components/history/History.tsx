interface HistoryItem {
  id: string;
  icon: string;
  iconBg: string;
  text: string;
  time: string;
  app: string;
  duration: string;
}

const mockHistory: HistoryItem[] = [
  {
    id: '1',
    icon: '📩',
    iconBg: 'rgba(52,211,153,0.15)',
    text: 'Привет! Да, я видел твоё сообщение. Давай созвонимся в четверг в 15:00...',
    time: '12 мин назад',
    app: 'Telegram',
    duration: '0:12',
  },
  {
    id: '2',
    icon: '💡',
    iconBg: 'rgba(124,106,245,0.15)',
    text: 'Идея: добавить в приложение режим повторения слов по интервалу забывания...',
    time: '1 час назад',
    app: 'Notion',
    duration: '0:31',
  },
  {
    id: '3',
    icon: '📋',
    iconBg: 'rgba(251,191,36,0.15)',
    text: 'Task: реализовать экран онбординга с тремя шагами. Использовать Expo Router...',
    time: 'Вчера, 19:40',
    app: 'VS Code',
    duration: '0:45',
  },
];

export function History() {
  return (
    <div style={styles.container}>
      {/* Header */}
      <div style={styles.header}>
        <span style={styles.title}>Недавние записи</span>
        <button style={styles.viewAllBtn}>Вся история</button>
      </div>

      {/* List */}
      <div style={styles.list}>
        {mockHistory.map((item) => (
          <div key={item.id} style={styles.item}>
            <div style={{ ...styles.icon, background: item.iconBg }}>
              {item.icon}
            </div>
            <div style={styles.body}>
              <div style={styles.text}>{item.text}</div>
              <div style={styles.meta}>
                <span style={styles.time}>{item.time}</span>
                <span style={styles.app}>{item.app}</span>
                <span style={styles.duration}>{item.duration}</span>
              </div>
            </div>
            <div style={styles.copyBtn}>⎘</div>
          </div>
        ))}
      </div>
    </div>
  );
}

const styles = {
  container: {
    padding: '16px 24px 24px',
    flex: 1,
    display: 'flex',
    flexDirection: 'column' as const,
  } as const,

  header: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    marginBottom: '12px',
  } as const,

  title: {
    fontSize: '12px',
    fontWeight: 500,
    color: 'var(--muted)',
    letterSpacing: '0.05em',
    textTransform: 'uppercase' as const,
  } as const,

  viewAllBtn: {
    padding: '4px 10px',
    fontSize: '11px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border)',
    borderRadius: '5px',
  } as const,

  list: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '8px',
  } as const,

  item: {
    background: 'var(--surface2)',
    border: '1px solid var(--border)',
    borderRadius: '8px',
    padding: '12px 14px',
    cursor: 'pointer',
    transition: 'all 0.15s',
    display: 'flex',
    alignItems: 'flex-start' as const,
    gap: '12px',
  } as const,

  icon: {
    width: '30px',
    height: '30px',
    borderRadius: '7px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    fontSize: '13px',
    flexShrink: 0,
  } as const,

  body: {
    flex: 1,
    minWidth: 0,
  } as const,

  text: {
    fontSize: '12.5px',
    color: 'var(--text)',
    whiteSpace: 'nowrap' as const,
    overflow: 'hidden',
    textOverflow: 'ellipsis',
    lineHeight: 1.5,
  } as const,

  meta: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    marginTop: '4px',
  } as const,

  time: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  app: {
    fontSize: '10px',
    color: 'var(--muted)',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
    borderRadius: '4px',
    padding: '1px 6px',
  } as const,

  duration: {
    fontSize: '10px',
    color: 'var(--muted)',
  } as const,

  copyBtn: {
    fontSize: '16px',
    color: 'var(--muted)',
    cursor: 'pointer',
    padding: '4px',
    transition: 'color 0.15s',
    flexShrink: 0,
  } as const,
};
