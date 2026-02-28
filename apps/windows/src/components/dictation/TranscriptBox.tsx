interface TranscriptBoxProps {
  text?: string;
  isLive?: boolean;
  aiEnabled?: boolean;
}

export function TranscriptBox({
  text = 'Начните говорить, и здесь появится текст...',
  isLive = false,
  aiEnabled = true
}: TranscriptBoxProps) {
  return (
    <div style={styles.container}>
      {/* Header */}
      <div style={styles.header}>
        <span style={styles.headerTitle}>Транскрипция</span>
        <div style={styles.tags}>
          {isLive && <span style={styles.tagLive}>● Live</span>}
          {aiEnabled && <span style={styles.tagAi}>AI-коррекция</span>}
        </div>
      </div>

      {/* Text */}
      <div style={styles.text}>
        {text}
        <span style={styles.cursor}></span>
      </div>

      {/* Actions */}
      <div style={styles.actions}>
        <button style={styles.btnGhost}>📋 Копировать</button>
        <button style={styles.btnGhost}>✏️ Вставить</button>
        <button style={styles.btnPrimary}>⚡ Улучшить AI</button>
      </div>
    </div>
  );
}

const styles = {
  container: {
    margin: '20px 24px 20px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    padding: '16px 18px',
    minHeight: '90px',
    fontSize: '14px',
    lineHeight: 1.7,
    color: '#d0d0e0',
    position: 'relative' as const,
  } as const,

  header: {
    display: 'flex',
    justifyContent: 'space-between' as const,
    alignItems: 'center' as const,
    marginBottom: '10px',
  } as const,

  headerTitle: {
    fontSize: '11px',
    color: 'var(--muted)',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.1em',
  } as const,

  tags: {
    display: 'flex',
    gap: '6px',
  } as const,

  tagLive: {
    fontSize: '10px',
    padding: '2px 8px',
    borderRadius: '4px',
    fontWeight: 500,
    background: 'rgba(239,68,68,0.15)',
    color: '#f87171',
  } as const,

  tagAi: {
    fontSize: '10px',
    padding: '2px 8px',
    borderRadius: '4px',
    fontWeight: 500,
    background: 'rgba(124,106,245,0.15)',
    color: 'var(--accent2)',
  } as const,

  text: {
    fontSize: '14px',
    lineHeight: 1.7,
    color: '#d0d0e0',
  } as const,

  cursor: {
    display: 'inline-block',
    width: '2px',
    height: '1em',
    background: 'var(--accent)',
    marginLeft: '2px',
    verticalAlign: 'text-bottom',
    animation: 'blink 0.8s step-end infinite',
  } as const,

  actions: {
    display: 'flex',
    justifyContent: 'flex-end',
    gap: '8px',
    marginTop: '12px',
    paddingTop: '12px',
    borderTop: '1px solid var(--border)',
  } as const,

  btnGhost: {
    padding: '5px 12px',
    borderRadius: '7px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border2)',
    transition: 'all 0.15s',
  } as const,

  btnPrimary: {
    padding: '5px 12px',
    borderRadius: '7px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    background: 'var(--accent)',
    color: 'white',
    transition: 'all 0.15s',
  } as const,
};
