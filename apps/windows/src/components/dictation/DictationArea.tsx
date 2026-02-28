import { useState } from 'react';
import { Mic } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { invoke } from '@tauri-apps/api/core';

export function DictationArea() {
  const { t } = useLanguage();
  const [isRecording, setIsRecording] = useState(false);
  const [recordingTime, setRecordingTime] = useState(0);

  const toggleRecording = async () => {
    if (!isRecording) {
      // Открываем overlay окно для записи
      try {
        await invoke('open_recording_window');
      } catch (error) {
        console.error('Failed to open recording window:', error);
      }
    } else {
      // Закрываем overlay окно
      try {
        await invoke('close_recording_window');
      } catch (error) {
        console.error('Failed to close recording window:', error);
      }
    }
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
          aria-label={isRecording ? t.dictation.stopRecording : t.dictation.startRecording}
        >
          <div style={styles.recordBtnInner}>
            <Mic size={20} style={styles.micIcon} />
          </div>
        </button>
        <div style={styles.recordInfo}>
          <div style={styles.recordStatus}>
            {isRecording && <div style={styles.recordDot} />}
            {isRecording ? t.dictation.recordingInProgress : t.dictation.pressToRecord}
          </div>
          <div style={styles.recordTime}>
            {Math.floor(recordingTime / 60)}:{(recordingTime % 60).toString().padStart(2, '0')}
          </div>
        </div>
      </div>

      {/* Waveform visualization - always shown, but empty when not recording */}
      <div style={styles.waveform}>
        {isRecording && [...Array(40)].map((_, i) => (
          <div
            key={i}
            style={{
              ...styles.waveBar,
              height: `${25 - Math.abs(i - 19.5) * 0.6}px`,
              animationDelay: `${i * 0.04}s`,
            }}
          />
        ))}
      </div>

      {/* Shortcut hint */}
      <div style={styles.shortcutHint}>
        {t.dictation.shortcutHint} <kbd style={styles.kbd}>Alt</kbd> + <kbd style={styles.kbd}>Space</kbd> {t.dictation.forRecording}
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
    minWidth: '140px',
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
    height: '60px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    gap: '2px',
    padding: '0 20px',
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
