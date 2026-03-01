import { useEffect, useRef } from 'react';
import { LogicalPosition, LogicalSize, currentMonitor } from '@tauri-apps/api/window';
import { WebviewWindow } from '@tauri-apps/api/webviewWindow';

let indicatorWindow: WebviewWindow | null = null;
let isCreating = false;

async function createIndicatorWindow() {
  if (indicatorWindow || isCreating) {
    return;
  }

  isCreating = true;

  try {
    const monitor = await currentMonitor();
    if (!monitor) {
      return;
    }

    const width = 172;
    const height = 54;
    const workAreaPos = monitor.workArea.position;
    const workAreaSize = monitor.workArea.size;

    // Магнитимся к рабочей области рядом с треем.
    const trayOffset = 10;
    const x = workAreaPos.x + workAreaSize.width - width - trayOffset;
    const y = workAreaPos.y + workAreaSize.height - height - trayOffset;

    const existing = await WebviewWindow.getByLabel('recording');
    if (existing) {
      existing.setFocusable(false).catch(() => {});
      existing.setSize(new LogicalSize(width, height)).catch(() => {});
      existing.setPosition(new LogicalPosition(x, y)).catch(() => {});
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
    }
  }, []);
}
