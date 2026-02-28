import { Copy, ClipboardEdit, FileText, Check } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useState } from 'react';

interface TranscriptBoxProps {
  text?: string;
  placeholder?: string;
  onChange?: (value: string) => void;
  readOnly?: boolean;
  isLive?: boolean;
}

export function TranscriptBox({
  text = '',
  placeholder = 'Нажмите в поле и начните диктовку...',
  onChange,
  readOnly = false,
  isLive = false
}: TranscriptBoxProps) {
  const { t } = useLanguage();
  const [isEditing, setIsEditing] = useState(false);
  const [showCopyToast, setShowCopyToast] = useState(false);

  const handleCopy = async () => {
    if (!text) return;

    try {
      await navigator.clipboard.writeText(text);
      setShowCopyToast(true);
      setTimeout(() => setShowCopyToast(false), 2000);
    } catch (err) {
      console.error('Failed to copy:', err);
    }
  };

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
        </div>
      </div>

      {/* Text */}
      <textarea
        value={text}
        placeholder={placeholder}
        readOnly={readOnly && !isEditing}
        onChange={(e) => onChange?.(e.currentTarget.value)}
        style={styles.textarea}
      />

      {/* Copy Toast */}
      {showCopyToast && (
        <div style={styles.toast}>
          <Check size={14} style={styles.toastIcon} />
          Скопировано
        </div>
      )}

      {/* Actions */}
      <div style={styles.actions}>
        <button
          style={styles.btnGhost}
          onClick={handleCopy}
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
        {text && text.trim().length > 0 && (
          <button
            style={styles.btnGhost}
            onClick={() => {
              setIsEditing(!isEditing);
              if (isEditing) {
                // При выходе из режима редактирования фокус на textarea
                const textarea = document.querySelector('textarea');
                if (textarea) textarea.blur();
              }
            }}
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
            {isEditing ? (
              <>
                <Check size={13} style={styles.btnIcon} />
                Готово
              </>
            ) : (
              <>
                <ClipboardEdit size={13} style={styles.btnIcon} />
                Редактировать
              </>
            )}
          </button>
        )}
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

  textarea: {
    width: '100%',
    minHeight: '120px',
    resize: 'none' as const,
    border: 'none',
    outline: 'none',
    background: 'transparent',
    fontSize: '14px',
    lineHeight: 1.7,
    color: 'var(--text)',
    fontFamily: 'inherit',
    padding: 0,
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

  toast: {
    position: 'fixed' as const,
    bottom: '20px',
    left: '50%',
    transform: 'translateX(-50%)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    padding: '10px 16px',
    background: 'var(--accent)',
    color: 'white',
    borderRadius: '8px',
    fontSize: '13px',
    fontWeight: 500,
    boxShadow: '0 4px 12px rgba(0, 0, 0, 0.3)',
    zIndex: 1000,
    animation: 'fadeInOut 2s ease-in-out',
  } as const,

  toastIcon: {
    flexShrink: 0,
  } as const,
};
