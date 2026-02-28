import React, { useEffect, useState } from 'react';
import ReactDOM from 'react-dom/client';
import { RecordingOverlay } from './components/recording/RecordingOverlay';
import { listen } from '@tauri-apps/api/event';
import { LogicalPosition, LogicalSize, currentMonitor, getCurrentWindow } from '@tauri-apps/api/window';
import './styles/global.css';

function App() {
  const [isRecording, setIsRecording] = useState(true);

  useEffect(() => {
    let disposed = false;

    // Слушаем событие начала записи
    const unlistenStart = listen('recording-start', () => {
      setIsRecording(true);
    });

    // Слушаем событие остановки записи
    const unlistenStop = listen('recording-stop', () => {
      setIsRecording(false);
    });

    return () => {
      disposed = true;
      unlistenStart.then((fn) => {
        if (disposed) {
          fn();
        }
      });
      unlistenStop.then((fn) => {
        if (disposed) {
          fn();
        }
      });
    };
  }, []);

  useEffect(() => {
    document.documentElement.style.background = 'transparent';
    document.body.style.background = 'transparent';
    document.body.style.margin = '0';
    document.body.style.overflow = 'hidden';

    const root = document.getElementById('root');
    if (root) {
      root.style.width = 'auto';
      root.style.height = 'auto';
      root.style.minWidth = '0';
      root.style.minHeight = '0';
      root.style.overflow = 'visible';
      root.style.display = 'inline-block';
    }
  }, []);

  useEffect(() => {
    const positionWindow = async () => {
      const appWindow = getCurrentWindow();
      await appWindow.setSize(new LogicalSize(320, 92));

      const [monitor, size] = await Promise.all([
        currentMonitor(),
        appWindow.innerSize(),
      ]);

      if (!monitor) {
        return;
      }

      const workAreaPos = monitor.workArea.position;
      const workAreaSize = monitor.workArea.size;
      const x = workAreaPos.x + Math.round((workAreaSize.width - size.width) / 2);
      const y = workAreaPos.y + workAreaSize.height - size.height - 24;

      await appWindow.setPosition(new LogicalPosition(x, y));
    };

    positionWindow().catch(() => {});
  }, []);

  return <RecordingOverlay isRecording={isRecording} />;
}

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
