import { useEffect, useMemo, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
import { Mic } from 'lucide-react';
import { listen } from '@tauri-apps/api/event';
import { PhysicalPosition, currentMonitor } from '@tauri-apps/api/window';
import { getCurrentWebviewWindow } from '@tauri-apps/api/webviewWindow';

interface RecordingIndicatorProps {
  isRecording: boolean;
  onToggleRecording: () => void;
}

export function RecordingIndicator({ isRecording, onToggleRecording }: RecordingIndicatorProps) {
  const [currentTime, setCurrentTime] = useState('');
  const isTimePayload = (value: string) => /^\d+:\d{2}$/.test(value);
  const overlayWindow = useMemo(() => getCurrentWebviewWindow(), []);
  const pointerStateRef = useRef<{
    pointerId: number;
    startedOnMic: boolean;
    startScreenX: number;
    startScreenY: number;
    originWindowX: number | null;
    originWindowY: number | null;
    windowWidth: number;
    windowHeight: number;
    scaleFactor: number;
    dragStarted: boolean;
  } | null>(null);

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

  const primeDragState = async (pointerId: number) => {
    try {
      const [position, size, scaleFactor] = await Promise.all([
        overlayWindow.outerPosition(),
        overlayWindow.outerSize(),
        overlayWindow.scaleFactor(),
      ]);

      const pointerState = pointerStateRef.current;
      if (!pointerState || pointerState.pointerId !== pointerId) {
        return;
      }

      pointerState.originWindowX = position.x;
      pointerState.originWindowY = position.y;
      pointerState.windowWidth = size.width;
      pointerState.windowHeight = size.height;
      pointerState.scaleFactor = scaleFactor;
    } catch (error) {
      console.error('Failed to prepare overlay drag state:', error);
    }
  };

  const moveOverlay = async (pointerId: number, screenX: number, screenY: number) => {
    const pointerState = pointerStateRef.current;
    if (!pointerState || pointerState.pointerId !== pointerId) {
      return;
    }

    if (pointerState.originWindowX === null || pointerState.originWindowY === null) {
      return;
    }

    try {
      const monitor = await currentMonitor();

      const deltaX = Math.round((screenX - pointerState.startScreenX) * pointerState.scaleFactor);
      const deltaY = Math.round((screenY - pointerState.startScreenY) * pointerState.scaleFactor);

      let nextX = pointerState.originWindowX + deltaX;
      let nextY = pointerState.originWindowY + deltaY;

      if (monitor) {
        const minX = monitor.workArea.position.x;
        const minY = monitor.workArea.position.y;
        const maxX = monitor.workArea.position.x + monitor.workArea.size.width - pointerState.windowWidth;
        const maxY = monitor.workArea.position.y + monitor.workArea.size.height - pointerState.windowHeight;

        nextX = Math.min(Math.max(nextX, minX), maxX);
        nextY = Math.min(Math.max(nextY, minY), maxY);
      }

      await overlayWindow.setPosition(new PhysicalPosition(nextX, nextY));
    } catch (error) {
      console.error('Failed to move overlay window:', error);
    }
  };

  const handlePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) {
      return;
    }

    event.currentTarget.setPointerCapture(event.pointerId);

    pointerStateRef.current = {
      pointerId: event.pointerId,
      startedOnMic: false,
      startScreenX: event.screenX,
      startScreenY: event.screenY,
      originWindowX: null,
      originWindowY: null,
      windowWidth: 0,
      windowHeight: 0,
      scaleFactor: 1,
      dragStarted: false,
    };

    void primeDragState(event.pointerId);
  };

  const handlePointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    const pointerState = pointerStateRef.current;
    if (!pointerState || pointerState.pointerId !== event.pointerId || pointerState.startedOnMic) {
      return;
    }

    pointerState.dragStarted = true;
    void moveOverlay(event.pointerId, event.screenX, event.screenY);
  };

  const handlePointerUp = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }
    pointerStateRef.current = null;
  };

  const handleMicPointerDown = (event: ReactPointerEvent<HTMLButtonElement>) => {
    if (event.button !== 0) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.setPointerCapture(event.pointerId);

    pointerStateRef.current = {
      pointerId: event.pointerId,
      startedOnMic: true,
      startScreenX: event.screenX,
      startScreenY: event.screenY,
      originWindowX: null,
      originWindowY: null,
      windowWidth: 0,
      windowHeight: 0,
      scaleFactor: 1,
      dragStarted: false,
    };

    void primeDragState(event.pointerId);
  };

  const handleMicPointerMove = (event: ReactPointerEvent<HTMLButtonElement>) => {
    const pointerState = pointerStateRef.current;
    if (!pointerState || pointerState.pointerId !== event.pointerId || !pointerState.startedOnMic) {
      return;
    }

    const deltaX = event.screenX - pointerState.startScreenX;
    const deltaY = event.screenY - pointerState.startScreenY;
    const distance = Math.hypot(deltaX, deltaY);

    if (distance < 4) {
      return;
    }

    pointerState.dragStarted = true;
    void moveOverlay(event.pointerId, event.screenX, event.screenY);
  };

  const handleMicPointerUp = (event: ReactPointerEvent<HTMLButtonElement>) => {
    const pointerState = pointerStateRef.current;
    if (!pointerState || pointerState.pointerId !== event.pointerId || !pointerState.startedOnMic) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }

    if (!pointerState.dragStarted) {
      onToggleRecording();
    }

    pointerStateRef.current = null;
  };

  const handlePointerCancel = () => {
    pointerStateRef.current = null;
  };

  return (
    <div
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={handlePointerUp}
      onPointerCancel={handlePointerCancel}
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
      <button
        type="button"
        onPointerDown={handleMicPointerDown}
        onPointerMove={handleMicPointerMove}
        onPointerUp={handleMicPointerUp}
        onPointerCancel={handlePointerCancel}
        aria-label={isRecording ? 'Stop recording' : 'Start recording'}
        style={{
        width: '44px',
        height: '44px',
        padding: 0,
        border: 'none',
        background: 'transparent',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        cursor: 'pointer',
      }}
      >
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
      </button>

      <div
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
