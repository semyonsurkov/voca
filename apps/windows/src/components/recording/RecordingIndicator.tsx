import { useEffect, useState } from 'react';
import { Mic } from 'lucide-react';
import { listen } from '@tauri-apps/api/event';

interface RecordingIndicatorProps {
  isRecording: boolean;
}

export function RecordingIndicator({ isRecording }: RecordingIndicatorProps) {
  const [currentTime, setCurrentTime] = useState('');
  const isTimePayload = (value: string) => /^\d+:\d{2}$/.test(value);

  useEffect(() => {
    if (!isRecording) setCurrentTime('');
  }, [isRecording]);

  useEffect(() => {
    const unlisten = listen<string>('transcript-update', (event) => {
      if (!event.payload) {
        return;
      }

      // В overlay показываем только таймер записи, а не финальный текст распознавания.
      if (isRecording || isTimePayload(event.payload)) {
        setCurrentTime(event.payload);
      }
    });

    return () => {
      unlisten.then((fn) => fn());
    };
  }, [isRecording]);

  return (
    <div
      data-tauri-drag-region
      style={{
        display: 'grid',
        gridTemplateColumns: '44px minmax(0, 1fr) 44px',
        alignItems: 'center',
        columnGap: '8px',
        boxSizing: 'border-box',
        padding: '8px 10px',
        background: 'rgba(20, 20, 22, 0.98)',
        backdropFilter: 'none',
        border: 'none',
        borderRadius: '16px',
        boxShadow: 'none',
        overflow: 'hidden',
        cursor: 'grab',
        userSelect: 'none',
        width: '100%',
        height: '100%',
      }}
    >
      <div style={{
        width: '44px',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
      }}>
        <div style={{
        width: '30px',
        height: '30px',
        borderRadius: '50%',
        border: isRecording ? '2px solid #f87171' : '2px solid rgba(255, 255, 255, 0.14)',
        background: isRecording ? 'rgba(248, 113, 113, 0.1)' : 'rgba(255, 255, 255, 0.06)',
        flexShrink: 0,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        transition: 'border-color 0.2s ease, background 0.2s ease',
      }}>
        <Mic
          size={13}
          style={{
            color: isRecording ? '#f0f0f0' : 'rgba(255, 255, 255, 0.8)',
            transition: 'color 0.2s ease',
          }}
        />
        </div>
      </div>

      <div
        data-tauri-drag-region
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: '2px',
          height: '16px',
          width: '100%',
          minWidth: 0,
        }}
      >
        {[...Array(10)].map((_, i) => (
          <div
            key={i}
            style={{
              width: '3px',
              borderRadius: '2px',
              background: isRecording ? '#6b6b7a' : 'rgba(255, 255, 255, 0.16)',
              height: `${12 - Math.abs(i - 4.5) * 0.9}px`,
              opacity: isRecording ? 1 : 0.45,
              animationName: isRecording ? 'wave' : 'none',
              animationDuration: '0.8s',
              animationTimingFunction: 'ease-in-out',
              animationIterationCount: 'infinite',
              animationDelay: `${i * 0.04}s`,
            }}
          />
        ))}
      </div>

      <div
        data-tauri-drag-region
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: '6px',
          minHeight: '14px',
          width: '44px',
          fontSize: '11px',
          fontWeight: 500,
          color: isRecording ? '#f0f0f0' : 'rgba(255, 255, 255, 0.52)',
          fontVariantNumeric: 'tabular-nums',
          lineHeight: 1,
          whiteSpace: 'nowrap',
        }}
      >
        {isRecording && (
          <div style={{
            width: '6px',
            height: '6px',
            borderRadius: '50%',
            background: '#f87171',
            animationName: 'blink',
            animationDuration: '1s',
            animationTimingFunction: 'ease-in-out',
            animationIterationCount: 'infinite',
            flexShrink: 0,
          }} />
        )}
        <span>{currentTime || '0:00'}</span>
      </div>

      <style>{`
        @keyframes blink {
          0%, 100% { opacity: 1; }
          50% { opacity: 0.3; }
        }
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
      `}</style>
    </div>
  );
}
