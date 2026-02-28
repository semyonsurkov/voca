import { useState, useEffect } from 'react';
import { Mic } from 'lucide-react';
import { listen } from '@tauri-apps/api/event';

interface RecordingOverlayProps {
  isRecording: boolean;
  transcript?: string;
}

export function RecordingOverlay({ isRecording: _isRecording, transcript = '' }: RecordingOverlayProps) {
  const [currentTime, setCurrentTime] = useState(transcript);

  useEffect(() => {
    const unlisten = listen<string>('transcript-update', (event) => {
      setCurrentTime(event.payload);
    });

    return () => {
      unlisten.then((fn) => fn());
    };
  }, []);

  return (
    <div style={{
      width: '100vw',
      height: '100vh',
      background: 'transparent',
      display: 'flex',
      flexDirection: 'column' as const,
      alignItems: 'center' as const,
      justifyContent: 'flex-end' as const,
      paddingBottom: '16px',
    }}>
      <div style={{
        background: 'rgba(20, 20, 22, 0.92)',
        backdropFilter: 'blur(16px)',
        border: '1px solid rgba(255, 255, 255, 0.08)',
        borderRadius: '10px',
        padding: '8px 12px',
        display: 'flex',
        alignItems: 'center' as const,
        gap: '10px',
        boxShadow: '0 4px 16px rgba(0, 0, 0, 0.3)',
        width: 'fit-content',
      }}>
        {/* Recording indicator with centered mic */}
        <div style={{
          display: 'flex',
          alignItems: 'center' as const,
          justifyContent: 'center' as const,
          flexShrink: 0,
        }}>
          {/* Pulse rings */}
          <div style={{
            position: 'absolute' as const,
            width: '36px',
            height: '36px',
            borderRadius: '50%',
            border: '2px solid #7c6af5',
            opacity: 0,
            animation: 'pulse 1.5s ease-out infinite',
            transform: 'translate(0, 0)',
          }} />
          <div style={{
            position: 'absolute' as const,
            width: '36px',
            height: '36px',
            borderRadius: '50%',
            border: '2px solid #7c6af5',
            opacity: 0,
            animation: 'pulse 1.5s ease-out infinite',
            animationDelay: '0.5s',
            transform: 'translate(0, 0)',
          }} />

          {/* Mic circle */}
          <div style={{
            width: '32px',
            height: '32px',
            borderRadius: '50%',
            background: '#7c6af5',
            display: 'flex',
            alignItems: 'center' as const,
            justifyContent: 'center' as const,
            position: 'relative' as const,
          }}>
            <Mic size={16} style={{ color: 'white' }} />
          </div>
        </div>

        {/* Waveform visualization or transcript */}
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
      <div style={{
        width: '40px',
        height: '2px',
        background: 'rgba(255, 255, 255, 0.1)',
        borderRadius: '2px',
        marginTop: '6px',
        position: 'relative' as const,
        overflow: 'hidden',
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
