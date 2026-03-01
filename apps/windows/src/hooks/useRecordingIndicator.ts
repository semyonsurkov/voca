import { useEffect, useRef } from 'react';
import { LogicalPosition, LogicalSize, currentMonitor } from '@tauri-apps/api/window';
import { WebviewWindow } from '@tauri-apps/api/webviewWindow';

let indicatorWindow: WebviewWindow | null = null;
let isCreating = false;

function reportWindowOpError(operation: string, error: unknown) {
  console.error(`🎤 Failed to ${operation} indicator window`, error);
}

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

async function createIndicatorWindow(shouldShow: boolean) {
  if (indicatorWindow || isCreating) {
    return indicatorWindow;
  }

  isCreating = true;

  try {
    const width = 172;
    const height = 54;
    const { x, y } = await getInitialOverlayPosition(width, height);

    const existing = await WebviewWindow.getByLabel('recording');
    if (existing) {
      existing.setFocusable(false).catch(() => {});
      existing.setAlwaysOnTop(true).catch((error) => reportWindowOpError('pin', error));
      existing.setSize(new LogicalSize(width, height)).catch(() => {});
      existing.setPosition(new LogicalPosition(x, y)).catch(() => {});
      if (shouldShow) {
        existing.unminimize().catch((error) => reportWindowOpError('restore', error));
        existing.show().catch((error) => reportWindowOpError('show', error));
      } else {
        existing.hide().catch((error) => reportWindowOpError('hide', error));
      }
      indicatorWindow = existing;
      return existing;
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
      visible: shouldShow,
    });

    nextWindow.once('tauri://created', () => {
      console.log('🎤 Indicator window created');
      nextWindow.setFocusable(false).catch(() => {});
      nextWindow.setAlwaysOnTop(true).catch((error) => reportWindowOpError('pin', error));
      if (shouldShow) {
        nextWindow.show().catch((error) => reportWindowOpError('show', error));
      }
    });

    nextWindow.once('tauri://error', (event) => {
      console.error('🎤 Failed to create indicator window', event);
      console.error('🎤 Error payload:', JSON.stringify(event));
      indicatorWindow = null;
    });

    indicatorWindow = nextWindow;
    return nextWindow;
  } finally {
    isCreating = false;
  }
}

async function syncIndicatorVisibility(isRecording: boolean, showFlowBarAlways: boolean) {
  const shouldShow = showFlowBarAlways || isRecording;
  const windowHandle = indicatorWindow ?? await createIndicatorWindow(shouldShow);

  if (!windowHandle) {
    return;
  }

  if (shouldShow) {
    windowHandle.unminimize().catch((error) => reportWindowOpError('restore', error));
    windowHandle.show().catch((error) => reportWindowOpError('show', error));
    windowHandle.setAlwaysOnTop(true).catch((error) => reportWindowOpError('pin', error));
  } else {
    windowHandle.hide().catch((error) => reportWindowOpError('hide', error));
  }
}

export function useRecordingIndicator(isRecording: boolean, showFlowBarAlways: boolean) {
  const initializedRef = useRef(false);

  useEffect(() => {
    if (!initializedRef.current) {
      initializedRef.current = true;
      const shouldShow = showFlowBarAlways || isRecording;

      createIndicatorWindow(shouldShow).catch((error) => {
        console.error('🎤 Indicator window bootstrap failed', error);
      });

      const retryTimer = window.setTimeout(() => {
        if (!indicatorWindow) {
          createIndicatorWindow(shouldShow).catch((error) => {
            console.error('🎤 Indicator window retry failed', error);
          });
        }
      }, 450);

      return () => {
        window.clearTimeout(retryTimer);
      };
    }
  }, [isRecording, showFlowBarAlways]);

  useEffect(() => {
    if (!initializedRef.current) {
      return;
    }

    syncIndicatorVisibility(isRecording, showFlowBarAlways).catch((error) => {
      console.error('🎤 Failed to update indicator visibility', error);
    });
  }, [isRecording, showFlowBarAlways]);
}
