/**
 * Горячие клавиши приложения
 * TODO: в будущем делать их настраиваемыми через UI
 */

export interface HotkeyConfig {
  id: string;
  keys: string[];
  display: string;
}

export const HOTKEYS = {
  RECORDING: {
    id: 'recording',
    keys: ['Ctrl', 'Win'],
    display: 'Ctrl + Win',
  } as HotkeyConfig,
} as const;

export type HotkeyId = keyof typeof HOTKEYS;
