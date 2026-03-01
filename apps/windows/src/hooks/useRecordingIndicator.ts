import { useEffect, useRef } from 'react';
import { LogicalPosition, LogicalSize, currentMonitor } from '@tauri-apps/api/window';
import { WebviewWindow } from '@tauri-apps/api/webviewWindow';

let indicatorWindow: WebviewWindow | null = null;
let isCreating = false;

async function getInitialOverlayPosition(width: number, height: number) {
  const trayOffset = 10;
  const monitor = await currentMonitor();

  if (monitor) {
    return {
      x: monitor.workArea.position.x + monitor.workArea.size.width - width - trayOffset,
      y: monitor.workArea.position.y + monitor.workArea.size.height - height - trayOffset,
    };
  }

  return {
    x: Math.max(0, window.screen.availWidth - width - trayOffset),
    y: Math.max(0, window.screen.availHeight - height - trayOffset),
  };
}

async function createIndicatorWindow() {
  if (indicatorWindow || isCreating) {
    return;
  }

  isCreating = true;

  try {
    const width = 172;
    const height = 54;
    const { x, y } = await getInitialOverlayPosition(width, height);

    const existing = await WebviewWindow.getByLabel('recording');
    if (existing) {
      existing.setFocusable(false).catch(() => {});
      existing.setAlwaysOnTop(true).catch(() => {});
      existing.setSize(new LogicalSize(width, height)).catch(() => {});
      existing.setPosition(new LogicalPosition(x, y)).catch(() => {});
      existing.unminimize().catch(() => {});
      existing.show().catch(() => {});
      indicatorWindow = existing;
      return;
    }

    const nextWindow = new WebviewWindow('recording', {
      title: 'Voca',
      url: '/recording.html',
      width,
      height,
      x,
      y,
      decorations: false,
      transparent: true,
      alwaysOnTop: true,
      focus: false,
      focusable: false,
      preventOverflow: true,
      skipTaskbar: true,
      resizable: false,
      visible: true,
    });

    nextWindow.once('tauri://created', () => {
      console.log('🎤 Indicator window created');
      nextWindow.setFocusable(false).catch(() => {});
      nextWindow.setAlwaysOnTop(true).catch(() => {});
      nextWindow.show().catch(() => {});
    });

    nextWindow.once('tauri://error', (event) => {
      console.error('🎤 Failed to create indicator window', event);
      console.error('🎤 Error payload:', JSON.stringify(event));
      indicatorWindow = null;
    });

    indicatorWindow = nextWindow;
  } finally {
    isCreating = false;
  }
}

export function useRecordingIndicator(_isRecording: boolean) {
  const initializedRef = useRef(false);

  useEffect(() => {
    if (!initializedRef.current) {
      initializedRef.current = true;
      createIndicatorWindow().catch((error) => {
        console.error('🎤 Indicator window bootstrap failed', error);
      });

      const retryTimer = window.setTimeout(() => {
        if (!indicatorWindow) {
          createIndicatorWindow().catch((error) => {
            console.error('🎤 Indicator window retry failed', error);
          });
        }
      }, 450);

      return () => {
        window.clearTimeout(retryTimer);
      };
    }
  }, []);
}
