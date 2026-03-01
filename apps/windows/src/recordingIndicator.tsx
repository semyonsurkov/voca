import { useEffect, useState } from 'react';
import ReactDOM from 'react-dom/client';
import { RecordingIndicator } from './components/recording/RecordingIndicator';
import { emit, listen } from '@tauri-apps/api/event';
import { PhysicalPosition, currentMonitor } from '@tauri-apps/api/window';
import { getCurrentWebviewWindow } from '@tauri-apps/api/webviewWindow';

function App() {
  const [isRecording, setIsRecording] = useState(false);

  useEffect(() => {
    // Слушаем события записи от main окна
    const unlistenStart = listen('recording-start', () => setIsRecording(true));
    const unlistenStop = listen('recording-stop', () => setIsRecording(false));
    const unlistenState = listen<boolean>('recording-state-changed', (e) => setIsRecording(e.payload));

    return () => {
      unlistenStart.then((fn) => fn());
      unlistenStop.then((fn) => fn());
      unlistenState.then((fn) => fn());
    };
  }, []);

  useEffect(() => {
    const overlayWindow = getCurrentWebviewWindow();
    const snapDistance = 20;
    let isAdjustingPosition = false;
    let ctrlPressed = false;
    let winPressed = false;

    const clampToMonitor = async (x: number, y: number) => {
      const monitor = await currentMonitor();
      if (!monitor) {
        return { x, y };
      }

      const size = await overlayWindow.outerSize();
      const minX = monitor.workArea.position.x;
      const minY = monitor.workArea.position.y;
      const maxX = monitor.workArea.position.x + monitor.workArea.size.width - size.width;
      const maxY = monitor.workArea.position.y + monitor.workArea.size.height - size.height;

      let nextX = Math.min(Math.max(x, minX), maxX);
      let nextY = Math.min(Math.max(y, minY), maxY);

      if (Math.abs(nextX - minX) <= snapDistance) nextX = minX;
      if (Math.abs(nextX - maxX) <= snapDistance) nextX = maxX;
      if (Math.abs(nextY - minY) <= snapDistance) nextY = minY;
      if (Math.abs(nextY - maxY) <= snapDistance) nextY = maxY;

      return { x: nextX, y: nextY };
    };

    overlayWindow.setFocusable(false).catch(() => {});

    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Control') ctrlPressed = true;
      if (e.key === 'Meta' || e.key === 'Process') winPressed = true;

      if (ctrlPressed && winPressed && !isRecording) {
        e.preventDefault();
        emit('recording-start').catch(() => {});
      }
    };

    const onKeyUp = (e: KeyboardEvent) => {
      if (e.key === 'Control') ctrlPressed = false;
      if (e.key === 'Meta' || e.key === 'Process') winPressed = false;

      if (isRecording && (!ctrlPressed || !winPressed)) {
        e.preventDefault();
        emit('recording-stop').catch(() => {});
      }
    };

    const onBlur = () => {
      ctrlPressed = false;
      winPressed = false;
    };

    const setupMoveClamp = async () => overlayWindow.onMoved(async ({ payload }) => {
      if (isAdjustingPosition) {
        isAdjustingPosition = false;
        return;
      }

      const nextPosition = await clampToMonitor(payload.x, payload.y);
      if (nextPosition.x === payload.x && nextPosition.y === payload.y) {
        return;
      }

      isAdjustingPosition = true;
      await overlayWindow.setPosition(new PhysicalPosition(nextPosition.x, nextPosition.y));
    });

    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('blur', onBlur);

    let unlistenMoved: (() => void) | undefined;
    setupMoveClamp()
      .then((fn) => {
        unlistenMoved = fn;
      })
      .catch(() => {});

    return () => {
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('blur', onBlur);
      unlistenMoved?.();
    };
  }, [isRecording]);

  return <RecordingIndicator isRecording={isRecording} />;
}

ReactDOM.createRoot(document.getElementById('root')!).render(<App />);
