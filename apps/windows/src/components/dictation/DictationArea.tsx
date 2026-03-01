import { Mic, Loader2 } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useHotkey } from '../../contexts/HotkeyContext';
import { useRecordingContext } from '../../contexts/RecordingContext';
import { useQueue } from '../../contexts/QueueContext';
import { useState, useEffect } from 'react';

export function DictationArea() {
  const { t } = useLanguage();
  const { recordingHotkey } = useHotkey();
  const { isRecording, isLoading, duration, toggle, queueLength } = useRecordingContext();
  const { queue } = useQueue();
  const [isCompact, setIsCompact] = useState(false);
  const transcribingText = t.dictation.startRecording === 'Start recording'
    ? 'Recognizing...'
    : 'Распознаю...';
  const processingText = t.dictation.startRecording === 'Start recording'
    ? 'Processing...'
    : 'Обработка...';

  useEffect(() => {
    const checkSize = () => {
      setIsCompact(window.innerWidth < 480);
    };
    checkSize();
    window.addEventListener('resize', checkSize);
    return () => window.removeEventListener('resize', checkSize);
  }, []);

  const waveBars = isCompact ? 20 : 40;

  return (
    <div style={{...styles.container, ...(isCompact && styles.containerCompact)}}>
      {/* Record controls */}
      <div style={styles.recordControls}>
        <button
          style={{
            ...styles.recordBtn,
            ...(isRecording && styles.recordBtnRecording),
            ...(isCompact && styles.recordBtnCompact),
          }}
          onClick={toggle}
          disabled={isLoading}
          aria-label={isRecording ? t.dictation.stopRecording : t.dictation.startRecording}
        >
          <div style={styles.recordBtnInner}>
            <Mic size={isCompact ? 16 : 20} style={styles.micIcon} />
          </div>
        </button>
        <div style={styles.recordInfo}>
          <div style={{...styles.recordStatus, ...(isCompact && styles.recordStatusCompact)}}>
            {isRecording && <div style={{...styles.recordDot, ...(isCompact && styles.recordDotCompact)}} />}
            {isLoading
              ? transcribingText
              : isRecording
              ? t.dictation.recordingInProgress
              : isCompact
              ? t.dictation.pressToRecord.split(' ')[0] // Сокращаем текст на мобильных
              : t.dictation.pressToRecord}
          </div>
          <div style={{...styles.recordTime, ...(isCompact && styles.recordTimeCompact)}}>
            {Math.floor(duration / 60)}:{(duration % 60).toString().padStart(2, '0')}
          </div>
        </div>

        {/* Queue status indicator */}
        {queueLength > 0 && (
          <div style={styles.queueStatus}>
            {queue.isProcessing ? (
              <Loader2 size={12} style={styles.queueSpinner} />
            ) : (
              <div style={styles.queueDot} />
            )}
            <span style={styles.queueText}>
              {queueLength === 1
                ? (queue.isProcessing ? processingText : '1 в очереди')
                : `${queueLength} в очереди`}
            </span>
          </div>
        )}
      </div>

      {/* Waveform visualization — shown during recording */}
      <div style={{...styles.waveform, ...(isCompact && styles.waveformCompact)}}>
        {isRecording && [...Array(waveBars)].map((_, i) => (
          <div
            key={i}
            style={{
              ...styles.waveBar,
              height: `${isCompact ? 15 : 25 - Math.abs(i - (waveBars - 1) / 2) * (isCompact ? 0.5 : 0.6)}px`,
              animationDelay: `${i * 0.04}s`,
            }}
          />
        ))}
      </div>

      {/* Shortcut hint - hide on very small screens */}
      {!isCompact && (
        <div style={styles.shortcutHint}>
          {t.dictation.shortcutHint} <kbd style={styles.kbd}>{recordingHotkey.display}</kbd> {t.dictation.forRecording}
        </div>
      )}
    </div>
  );
}

const styles = {
  container: {
    padding: '32px 24px 24px',
    display: 'flex',
    flexDirection: 'column' as const,
    alignItems: 'center',
    gap: '24px',
  } as const,

  containerCompact: {
    padding: '20px 16px 16px',
    gap: '16px',
  } as const,

  recordControls: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '16px',
  } as const,

  recordBtn: {
    width: '52px',
    height: '52px',
    borderRadius: '50%',
    border: '2px solid var(--border2)',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    background: 'transparent',
    transition: 'all 0.2s ease',
    flexShrink: 0,
  } as const,

  recordBtnCompact: {
    width: '44px',
    height: '44px',
  } as const,

  recordBtnRecording: {
    border: '2px solid var(--red)',
    background: 'rgba(248,113,113,0.1)',
  } as const,

  recordBtnInner: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
  } as const,

  micIcon: {
    color: 'var(--text)',
    transition: 'color 0.2s ease',
  } as const,

  recordInfo: {
    textAlign: 'left' as const,
  } as const,

  recordStatus: {
    fontSize: '14px',
    fontWeight: 500,
    color: 'var(--text)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    minWidth: '140px',
  } as const,

  recordStatusCompact: {
    fontSize: '12px',
    minWidth: 'auto',
  } as const,

  recordDot: {
    width: '8px',
    height: '8px',
    borderRadius: '50%',
    background: 'var(--red)',
    animation: 'blink 1s ease-in-out infinite',
  } as const,

  recordDotCompact: {
    width: '6px',
    height: '6px',
  } as const,

  recordTime: {
    fontSize: '13px',
    color: 'var(--muted)',
    marginTop: '4px',
    fontVariantNumeric: 'tabular-nums' as const,
  } as const,

  recordTimeCompact: {
    fontSize: '11px',
    marginTop: '2px',
  } as const,

  waveform: {
    width: '100%',
    height: '60px',
    minHeight: '60px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    gap: '2px',
    padding: '0 20px',
  } as const,

  waveformCompact: {
    height: '40px',
    padding: '0 12px',
  } as const,

  waveBar: {
    width: '4px',
    borderRadius: '2px',
    background: 'var(--muted)',
    animation: 'wave 0.8s ease-in-out infinite',
  } as const,

  shortcutHint: {
    fontSize: '12px',
    color: 'var(--muted)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
  } as const,

  kbd: {
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '4px',
    padding: '3px 7px',
    fontSize: '11px',
    color: 'var(--muted)',
    fontFamily: 'inherit',
  } as const,

  queueStatus: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
    padding: '4px 10px',
    borderRadius: '12px',
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    fontSize: '12px',
    color: 'var(--muted)',
  } as const,

  queueDot: {
    width: '6px',
    height: '6px',
    borderRadius: '50%',
    background: 'var(--muted)',
  } as const,

  queueDotProcessing: {
    background: 'var(--blue)',
    animation: 'blink 1s ease-in-out infinite',
  } as const,

  queueText: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  queueSpinner: {
    color: 'var(--blue)',
    animation: 'spin 1s linear infinite',
  } as const,
};

// Add animations to global CSS
const style = document.createElement('style');
style.textContent = `
  @keyframes wave {
    0%, 100% {
      transform: scaleY(1);
      opacity: 0.4;
    }
    50% {
      transform: scaleY(1.8);
      opacity: 1;
    }
  }
  @keyframes blink {
    0%, 100% { opacity: 1; }
    50% { opacity: 0.3; }
  }
  @keyframes spin {
    from { transform: rotate(0deg); }
    to { transform: rotate(360deg); }
  }
`;
if (!document.head.querySelector('style[data-animations]')) {
  style.setAttribute('data-animations', 'true');
  document.head.appendChild(style);
}
