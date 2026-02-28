import { useState, useEffect } from 'react';
import { Mic } from 'lucide-react';
import { listen } from '@tauri-apps/api/event';
import { getCurrentWindow } from '@tauri-apps/api/window';

interface RecordingOverlayProps {
  isRecording: boolean;
}

export function RecordingOverlay({ isRecording }: RecordingOverlayProps) {
  const [currentTime, setCurrentTime] = useState('');

  const startDragging = () => {
    getCurrentWindow().startDragging().catch(() => {});
  };

  // Сбрасываем текст при остановке записи
  useEffect(() => {
    if (!isRecording) {
      setCurrentTime('');
    }
  }, [isRecording]);

  useEffect(() => {
    const unlisten = listen<string>('transcript-update', (event) => {
      // Обновляем только во время записи (таймер) или если есть реальный текст
      if (isRecording || event.payload) {
        setCurrentTime(event.payload);
      }
    });

    // Сбрасываем текст при остановке записи
    const unlistenStop = listen('recording-stop', () => {
      setCurrentTime('');
    });

    return () => {
      unlisten.then((fn) => fn());
      unlistenStop.then((fn) => fn());
    };
  }, [isRecording]);

  return (
    <div style={styles.wrap}>
      <div
        onMouseDown={startDragging}
        style={styles.pill}>
        {/* Recording indicator with centered mic */}
        <div style={styles.micWrap}>
          {/* Pulse rings */}
          <div style={styles.pulseRing} />
          <div style={{ ...styles.pulseRing, animationDelay: '0.5s' }} />

          {/* Mic circle */}
          <div style={styles.micCircle}>
            <Mic size={16} style={{ color: 'white', display: 'block' }} />
          </div>
        </div>

        {/* Waveform visualization or recognition text */}
        {currentTime ? (
          <div style={{
            fontSize: '13px',
            color: '#f0f0f0',
            lineHeight: 1.4,
            fontFamily: 'inherit',
            whiteSpace: 'pre-wrap' as const,
            overflowWrap: 'break-word' as const,
            maxWidth: '350px',
          }}>
            {currentTime}
            <span style={{
              display: 'inline-block',
              width: '2px',
              height: '1em',
              background: '#7c6af5',
              marginLeft: '2px',
              verticalAlign: 'text-bottom',
              animation: 'blink 0.8s step-end infinite',
            }}></span>
          </div>
        ) : (
          <div style={{
            display: 'flex',
            alignItems: 'center' as const,
            justifyContent: 'center',
            gap: '2px',
            height: '20px',
          }}>
            {[...Array(20)].map((_, i) => (
              <div
                key={i}
                style={{
                  width: '3px',
                  borderRadius: '2px',
                  background: '#7c6af5',
                  height: `${16 - Math.abs(i - 9.5) * 0.7}px`,
                  animation: 'wave 0.8s ease-in-out infinite',
                  animationDelay: `${i * 0.04}s`,
                }}
              />
            ))}
          </div>
        )}
      </div>

      {/* Animated bottom line */}
      <div
        onMouseDown={startDragging}
        style={{
        width: '40px',
        height: '2px',
        background: 'rgba(255, 255, 255, 0.1)',
        borderRadius: '2px',
        marginTop: '6px',
        position: 'relative' as const,
        overflow: 'hidden',
        cursor: 'grab',
      }}>
        <div style={{
          position: 'absolute' as const,
          left: '0',
          top: '0',
          width: '16px',
          height: '100%',
          background: '#7c6af5',
          borderRadius: '2px',
          animation: 'slide 1.2s ease-in-out infinite',
        }} />
      </div>
    </div>
  );
}

const styles = {
  wrap: {
    display: 'inline-flex',
    flexDirection: 'column' as const,
    alignItems: 'center' as const,
    justifyContent: 'flex-end' as const,
    padding: '6px 8px 10px',
    background: 'transparent',
  } as const,

  pill: {
    background: 'rgba(20, 20, 22, 0.92)',
    backdropFilter: 'blur(16px)',
    border: '1px solid rgba(255, 255, 255, 0.08)',
    borderRadius: '14px',
    padding: '10px 14px',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '12px',
    boxShadow: '0 6px 20px rgba(0, 0, 0, 0.28)',
    width: 'fit-content',
    cursor: 'grab',
    userSelect: 'none' as const,
  } as const,

  micWrap: {
    position: 'relative' as const,
    width: '40px',
    height: '40px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    flexShrink: 0,
  } as const,

  pulseRing: {
    position: 'absolute' as const,
    left: '50%',
    top: '50%',
    width: '38px',
    height: '38px',
    borderRadius: '50%',
    border: '2px solid rgba(124, 106, 245, 0.72)',
    opacity: 0,
    transform: 'translate(-50%, -50%) scale(0.9)',
    transformOrigin: 'center',
    animation: 'mic-pulse 1.5s ease-out infinite',
    pointerEvents: 'none' as const,
  } as const,

  micCircle: {
    position: 'relative' as const,
    zIndex: 1,
    width: '30px',
    height: '30px',
    borderRadius: '50%',
    background: '#7c6af5',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    boxShadow: 'inset 0 0 0 1px rgba(255, 255, 255, 0.1)',
  } as const,
};
