import { useState } from 'react';

export function DictationArea() {
  const [isRecording, setIsRecording] = useState(false);
  const [recordingTime, setRecordingTime] = useState(0);

  const toggleRecording = () => {
    setIsRecording(!isRecording);
  };

  return (
    <div style={styles.container}>
      {/* Waveform visualization */}
      <div style={styles.waveform}>
        {[...Array(12)].map((_, i) => (
          <div
            key={i}
            style={{
              ...styles.waveBar,
              ...(isRecording && styles.waveBarActive),
              height: `${10 + (i % 5) * 10}px`,
              animationDelay: `${i * 0.1}s`,
            }}
          />
        ))}
      </div>

      {/* Record controls */}
      <div style={styles.recordControls}>
        <button
          style={{
            ...styles.recordBtn,
            ...(isRecording && styles.recordBtnRecording),
          }}
          onClick={toggleRecording}
        >
          🎙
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
    gap: '20px',
    borderBottom: '1px solid var(--border)',
  } as const,

  waveform: {
    width: '100%',
    height: '52px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    gap: '3px',
    padding: '0 20px',
  } as const,

  waveBar: {
    width: '3px',
    borderRadius: '2px',
    background: 'var(--accent)',
    opacity: 0.5,
    transition: 'all 0.2s',
  } as const,

  waveBarActive: {
    opacity: 1,
    animation: 'wave 1.2s ease-in-out infinite',
  } as const,

  recordControls: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '16px',
  } as const,

  recordBtn: {
    width: '56px',
    height: '56px',
    borderRadius: '50%',
    border: 'none',
    cursor: 'pointer',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    fontSize: '22px',
    background: 'linear-gradient(135deg, var(--accent), #a855f7)',
    boxShadow: '0 0 30px rgba(124,106,245,0.4)',
    transition: 'all 0.2s',
  } as const,

  recordBtnRecording: {
    animation: 'pulse 2s ease-in-out infinite',
  } as const,

  recordInfo: {
    textAlign: 'left' as const,
  } as const,

  recordStatus: {
    fontSize: '13px',
    fontWeight: 500,
    color: 'var(--accent2)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
  } as const,

  recordDot: {
    width: '7px',
    height: '7px',
    borderRadius: '50%',
    background: 'var(--red)',
    animation: 'blink 1s ease-in-out infinite',
  } as const,

  recordTime: {
    fontSize: '12px',
    color: 'var(--muted)',
    marginTop: '2px',
    fontVariantNumeric: 'tabular-nums' as const,
  } as const,

  shortcutHint: {
    fontSize: '11px',
    color: 'var(--muted)',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
  } as const,

  kbd: {
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '4px',
    padding: '2px 6px',
    fontSize: '10px',
    color: '#aaa',
  } as const,
};

// Add animations to global CSS
const style = document.createElement('style');
style.textContent = `
  @keyframes wave {
    0%, 100% { transform: scaleY(1); }
    50% { transform: scaleY(2.5); }
  }
  @keyframes pulse {
    0%, 100% { box-shadow: 0 0 30px rgba(124,106,245,0.4); }
    50% { box-shadow: 0 0 50px rgba(124,106,245,0.7); }
  }
  @keyframes blink {
    0%, 100% { opacity: 1; }
    50% { opacity: 0.2; }
  }
`;
if (!document.head.querySelector('style[data-animations]')) {
  style.setAttribute('data-animations', 'true');
  document.head.appendChild(style);
}
