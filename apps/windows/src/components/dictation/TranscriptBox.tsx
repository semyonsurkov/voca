import { Copy, ClipboardEdit, Zap, FileText } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';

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
  const { t } = useLanguage();

  return (
    <div style={styles.container}>
      {/* Header */}
      <div style={styles.header}>
        <div style={styles.headerTitle}>
          <FileText size={18} style={styles.headerIcon} />
          {t.transcript.title}
        </div>
        <div style={styles.tags}>
          {isLive && <span style={styles.tagLive}>● Live</span>}
          {aiEnabled && <span style={styles.tagAi}>{t.transcript.aiProcessing}</span>}
        </div>
      </div>

      {/* Text */}
      <div style={styles.text}>
        {text}
        <span style={styles.cursor}></span>
      </div>

      {/* Actions */}
      <div style={styles.actions}>
        <button
          style={styles.btnGhost}
          onMouseEnter={(e) => {
            e.currentTarget.style.background = 'var(--surface2)';
            e.currentTarget.style.color = 'var(--text)';
            e.currentTarget.style.borderColor = 'var(--accent)';
          }}
          onMouseLeave={(e) => {
            e.currentTarget.style.background = 'transparent';
            e.currentTarget.style.color = 'var(--muted)';
            e.currentTarget.style.borderColor = 'var(--border2)';
          }}
        >
          <Copy size={13} style={styles.btnIcon} />
          {t.transcript.copy}
        </button>
        <button
          style={styles.btnGhost}
          onMouseEnter={(e) => {
            e.currentTarget.style.background = 'var(--surface2)';
            e.currentTarget.style.color = 'var(--text)';
            e.currentTarget.style.borderColor = 'var(--accent)';
          }}
          onMouseLeave={(e) => {
            e.currentTarget.style.background = 'transparent';
            e.currentTarget.style.color = 'var(--muted)';
            e.currentTarget.style.borderColor = 'var(--border2)';
          }}
        >
          <ClipboardEdit size={13} style={styles.btnIcon} />
          Вставить
        </button>
        <button
          style={styles.btnPrimary}
          onMouseEnter={(e) => {
            e.currentTarget.style.background = 'var(--accent2)';
            e.currentTarget.style.transform = 'translateY(-1px)';
          }}
          onMouseLeave={(e) => {
            e.currentTarget.style.background = 'var(--accent)';
            e.currentTarget.style.transform = 'translateY(0)';
          }}
        >
          <Zap size={13} style={styles.btnIcon} />
          Улучшить AI
        </button>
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
    color: 'var(--text)',
    position: 'relative' as const,
  } as const,

  header: {
    display: 'flex',
    justifyContent: 'space-between' as const,
    alignItems: 'center' as const,
    marginBottom: '10px',
  } as const,

  headerTitle: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    fontSize: '14px',
    fontWeight: 500,
    color: 'var(--text)',
  } as const,

  headerIcon: {
    color: 'var(--accent)',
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
    color: 'var(--text)',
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
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
    padding: '5px 12px',
    borderRadius: '7px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border2)',
    transition: 'all 0.15s',
  } as const,

  btnPrimary: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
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

  btnIcon: {
    flexShrink: 0,
  } as const,
};
