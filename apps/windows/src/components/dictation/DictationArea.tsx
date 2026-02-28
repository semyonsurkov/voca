import { useState } from 'react';
import { Mic } from 'lucide-react';

export function DictationArea() {
  const [isRecording, setIsRecording] = useState(false);
  const [recordingTime, setRecordingTime] = useState(0);

  const toggleRecording = () => {
    setIsRecording(!isRecording);
  };

  return (
    <div style={styles.container}>
      {/* Record controls */}
      <div style={styles.recordControls}>
        <button
          style={{
            ...styles.recordBtn,
            ...(isRecording && styles.recordBtnRecording),
          }}
          onClick={toggleRecording}
          aria-label={isRecording ? 'Остановить запись' : 'Начать запись'}
        >
          <div style={styles.recordBtnInner}>
            <Mic size={20} style={styles.micIcon} />
          </div>
        </button>
        <div style={styles.recordInfo}>
          <div style={styles.recordStatus}>
            {isRecording && <div style={styles.recordDot} />}
            {isRecording ? 'Идёт запись...' : 'Нажмите для записи'}
          </div>
          <div style={styles.recordTime}>
            {Math.floor(recordingTime / 60)}:{(recordingTime % 60).toString().padStart(2, '0')}
          </div>
        </div>
      </div>

      {/* Waveform visualization - only show when recording */}
      {isRecording && (
        <div style={styles.waveform}>
          {[...Array(20)].map((_, i) => (
            <div
              key={i}
              style={{
                ...styles.waveBar,
                height: `${4 + Math.sin(i * 0.5) * 8 + Math.random() * 4}px`,
                animationDelay: `${i * 0.05}s`,
              }}
            />
          ))}
        </div>
      )}

      {/* Shortcut hint */}
      <div style={styles.shortcutHint}>
        Удерживайте <kbd style={styles.kbd}>Alt</kbd> + <kbd style={styles.kbd}>Space</kbd> для записи
      </div>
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
    borderBottom: '1px solid var(--border)',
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

  recordBtnRecording: {
    borderColor: 'var(--red)',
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
  } as const,

  recordDot: {
    width: '8px',
    height: '8px',
    borderRadius: '50%',
    background: 'var(--red)',
    animation: 'blink 1s ease-in-out infinite',
  } as const,

  recordTime: {
    fontSize: '13px',
    color: 'var(--muted)',
    marginTop: '4px',
    fontVariantNumeric: 'tabular-nums' as const,
  } as const,

  waveform: {
    width: '100%',
    height: '40px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    gap: '3px',
    padding: '0 40px',
  } as const,

  waveBar: {
    width: '3px',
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
    color: '#aaa',
    fontFamily: 'inherit',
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
`;
if (!document.head.querySelector('style[data-animations]')) {
  style.setAttribute('data-animations', 'true');
  document.head.appendChild(style);
}
