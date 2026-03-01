import { Copy, FileText, Check } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useEffect, useRef, useState } from 'react';

interface TranscriptBoxProps {
  text?: string;
  placeholder?: string;
  onChange?: (value: string) => void;
  readOnly?: boolean;
  isLive?: boolean;
  statusMessage?: string;
  statusTone?: 'default' | 'error';
}

export function TranscriptBox({
  text = '',
  placeholder,
  onChange,
  readOnly = false,
  isLive = false,
  statusMessage = '',
  statusTone = 'default',
}: TranscriptBoxProps) {
  const { t } = useLanguage();
  const [showCopyToast, setShowCopyToast] = useState(false);
  const [isCompact, setIsCompact] = useState(false);
  const [isVeryCompact, setIsVeryCompact] = useState(false);
  const [containerWidth, setContainerWidth] = useState(0);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const textareaRef = useRef<HTMLTextAreaElement | null>(null);
  const shouldShowStatusMessage = !text && Boolean(statusMessage);
  const resolvedPlaceholder = placeholder || t.transcript.placeholder;

  useEffect(() => {
    const container = containerRef.current;
    if (!container) {
      return;
    }

    const updateCompact = () => {
      const nextWidth = container.clientWidth;
      setContainerWidth(nextWidth);
      setIsCompact(nextWidth < 560);
      setIsVeryCompact(nextWidth < 420);
    };

    updateCompact();

    const observer = new ResizeObserver(() => {
      updateCompact();
    });

    observer.observe(container);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const textarea = textareaRef.current;
    if (!textarea || shouldShowStatusMessage) {
      return;
    }

    textarea.style.height = '0px';
    const nextHeight = Math.min(Math.max(textarea.scrollHeight, 140), 360);
    textarea.style.height = `${nextHeight}px`;
    textarea.style.overflowY = textarea.scrollHeight > 360 ? 'auto' : 'hidden';
  }, [text, resolvedPlaceholder, shouldShowStatusMessage, containerWidth]);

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
    <div
      ref={containerRef}
      style={{
        ...styles.container,
        ...(isCompact && styles.containerCompact),
        ...(isVeryCompact && styles.containerVeryCompact),
      }}
    >
      {/* Header */}
      <div
        style={{
          ...styles.header,
          ...(isCompact && styles.headerCompact),
        }}
      >
        <div
          style={{
            ...styles.headerMain,
            ...(isCompact && styles.headerMainCompact),
          }}
        >
          <div
            style={{
              ...styles.headerTitle,
              ...(isCompact && styles.headerTitleCompact),
            }}
          >
            <FileText size={18} style={styles.headerIcon} />
            {t.transcript.title}
            {isLive && <span style={styles.tagLiveInline}>● Live</span>}
          </div>
          <button
            style={{
              ...styles.copyIconButton,
              ...(!text && styles.copyIconButtonDisabled),
            }}
            disabled={!text}
            onClick={handleCopy}
            onMouseEnter={(e) => {
              if (!text) {
                return;
              }
              e.currentTarget.style.background = 'var(--surface)';
              e.currentTarget.style.color = 'var(--text)';
              e.currentTarget.style.borderColor = 'var(--accent)';
            }}
            onMouseLeave={(e) => {
              if (!text) {
                return;
              }
              e.currentTarget.style.background = 'transparent';
              e.currentTarget.style.color = 'var(--muted)';
              e.currentTarget.style.borderColor = 'var(--border2)';
            }}
            aria-label={t.transcript.copy}
            title={t.transcript.copy}
          >
            <Copy size={14} style={styles.btnIcon} />
          </button>
        </div>
        <div style={styles.tags}>
        </div>
      </div>

      {/* Text */}
      {shouldShowStatusMessage ? (
        <div
          style={{
            ...styles.statusMessage,
            ...(isCompact && styles.statusMessageCompact),
            ...(isVeryCompact && styles.statusMessageVeryCompact),
            ...(statusTone === 'error' ? styles.statusMessageError : styles.statusMessageDefault),
          }}
        >
          {statusMessage}
        </div>
      ) : (
        <textarea
          ref={textareaRef}
          value={text}
          placeholder={resolvedPlaceholder}
          readOnly={readOnly}
          onChange={(e) => onChange?.(e.currentTarget.value)}
          style={{
            ...styles.textarea,
            ...(isCompact && styles.textareaCompact),
            ...(isVeryCompact && styles.textareaVeryCompact),
          }}
        />
      )}

      {/* Copy Toast */}
      {showCopyToast && (
        <div style={styles.toast}>
          <Check size={14} style={styles.toastIcon} />
          {t.transcript.copied}
        </div>
      )}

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
    display: 'flex',
    flexDirection: 'column' as const,
    minWidth: 0,
    width: 'auto',
    maxWidth: '100%',
    boxSizing: 'border-box' as const,
  } as const,

  containerCompact: {
    margin: '16px',
    padding: '14px 14px 12px',
  } as const,

  containerVeryCompact: {
    margin: '12px',
    padding: '12px',
  } as const,

  header: {
    display: 'flex',
    justifyContent: 'space-between' as const,
    alignItems: 'center' as const,
    marginBottom: '10px',
    gap: '8px',
    minWidth: 0,
  } as const,

  headerCompact: {
    flexWrap: 'wrap' as const,
    alignItems: 'center' as const,
  } as const,

  headerMain: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    minWidth: 0,
    flex: 1,
  } as const,

  headerMainCompact: {
    minWidth: '100%',
  } as const,

  headerTitle: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    fontSize: '14px',
    fontWeight: 500,
    color: 'var(--text)',
    minWidth: 0,
  } as const,

  headerTitleCompact: {
    width: '100%',
  } as const,

  headerIcon: {
    color: 'var(--accent)',
  } as const,

  tags: {
    display: 'flex',
    gap: '6px',
    flexWrap: 'wrap' as const,
    minWidth: 0,
  } as const,

  tagLive: {
    fontSize: '10px',
    padding: '2px 8px',
    borderRadius: '4px',
    fontWeight: 500,
    background: 'rgba(239,68,68,0.15)',
    color: '#f87171',
  } as const,

  tagLiveInline: {
    fontSize: '10px',
    padding: '2px 8px',
    borderRadius: '4px',
    fontWeight: 500,
    background: 'rgba(239,68,68,0.15)',
    color: '#f87171',
    marginLeft: '8px',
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
    maxWidth: '100%',
    minHeight: '140px',
    resize: 'none' as const,
    border: 'none',
    outline: 'none',
    background: 'transparent',
    fontSize: '14px',
    lineHeight: 1.7,
    color: 'var(--text)',
    fontFamily: 'inherit',
    padding: 0,
    boxSizing: 'border-box' as const,
    overflowX: 'hidden' as const,
    overflowY: 'hidden' as const,
    overflowWrap: 'anywhere' as const,
    minWidth: 0,
  } as const,

  textareaCompact: {
    minHeight: '120px',
    fontSize: '13px',
  } as const,

  textareaVeryCompact: {
    minHeight: '104px',
  } as const,

  statusMessage: {
    minHeight: '140px',
    fontSize: '14px',
    lineHeight: 1.7,
    whiteSpace: 'pre-wrap' as const,
    overflowWrap: 'anywhere' as const,
    wordBreak: 'break-word' as const,
    padding: '2px 0',
    minWidth: 0,
    maxWidth: '100%',
  } as const,

  statusMessageCompact: {
    minHeight: '120px',
    fontSize: '13px',
  } as const,

  statusMessageVeryCompact: {
    minHeight: '104px',
  } as const,

  statusMessageDefault: {
    color: 'var(--muted)',
  } as const,

  statusMessageError: {
    color: 'var(--text)',
  } as const,

  copyIconButton: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    width: '28px',
    height: '28px',
    borderRadius: '7px',
    cursor: 'pointer',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border2)',
    transition: 'all 0.15s',
    flexShrink: 0,
  } as const,

  copyIconButtonDisabled: {
    opacity: 0.45,
    cursor: 'default',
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
