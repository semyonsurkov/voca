export interface RecordingHotkeyConfig {
  keys: string[];
  display: string;
}

const RECORDING_HOTKEY_STORAGE_KEY = 'recording_hotkey';
const MODIFIER_ORDER = ['Ctrl', 'Alt', 'Shift', 'Win'] as const;
const MODIFIER_KEYS = new Set<string>(MODIFIER_ORDER);

/** True when running inside a macOS WebView. */
export const IS_MAC =
  typeof navigator !== 'undefined' &&
  (navigator.platform.startsWith('Mac') || /Mac/.test(navigator.userAgent));

/** Human-readable label for a single key token, platform-aware. */
export function getKeyLabel(key: string): string {
  if (IS_MAC) {
    switch (key) {
      case 'Win': return '⌘';
      case 'Ctrl': return '⌃';
      case 'Alt': return '⌥';
      case 'Shift': return '⇧';
    }
  }
  return key;
}

export const DEFAULT_RECORDING_HOTKEY: RecordingHotkeyConfig = {
  keys: ['Ctrl', 'Win'],
  display: 'Ctrl + Win',
};

export const HOTKEYS = {
  RECORDING: DEFAULT_RECORDING_HOTKEY,
} as const;

function normalizeSingleHotkeyKey(value: string): string | null {
  const trimmed = value.trim();
  if (!trimmed) {
    return null;
  }

  const lowered = trimmed.toLowerCase();

  switch (lowered) {
    case 'control':
    case 'ctrl':
      return 'Ctrl';
    case 'alt':
    case 'altgr':
      return 'Alt';
    case 'shift':
      return 'Shift';
    case 'meta':
    case 'win':
    case 'super':
    case 'os':
    case 'process':
      return 'Win';
    case 'space':
    case 'spacebar':
      return 'Space';
    case 'enter':
    case 'return':
      return 'Enter';
    case 'escape':
    case 'esc':
      return 'Escape';
    case 'tab':
      return 'Tab';
    case 'backspace':
      return 'Backspace';
    case 'delete':
    case 'del':
      return 'Delete';
    case 'insert':
    case 'ins':
      return 'Insert';
    case 'home':
      return 'Home';
    case 'end':
      return 'End';
    case 'pageup':
      return 'PageUp';
    case 'pagedown':
      return 'PageDown';
    case 'arrowup':
    case 'up':
      return 'ArrowUp';
    case 'arrowdown':
    case 'down':
      return 'ArrowDown';
    case 'arrowleft':
    case 'left':
      return 'ArrowLeft';
    case 'arrowright':
    case 'right':
      return 'ArrowRight';
    default:
      break;
  }

  if (trimmed === ' ') {
    return 'Space';
  }

  if (/^[a-z]$/i.test(trimmed)) {
    return trimmed.toUpperCase();
  }

  if (/^[0-9]$/.test(trimmed)) {
    return trimmed;
  }

  const functionMatch = /^f([1-9]|1[0-2])$/i.exec(trimmed);
  if (functionMatch) {
    return `F${functionMatch[1]}`;
  }

  return null;
}

export function isModifierHotkeyKey(value: string): boolean {
  const normalized = normalizeSingleHotkeyKey(value);
  return normalized ? MODIFIER_KEYS.has(normalized) : false;
}

export function normalizeHotkeyKeys(keys: Iterable<string>): string[] {
  const seen = new Set<string>();
  const modifiers: string[] = [];
  const primaryKeys: string[] = [];

  for (const key of keys) {
    const normalized = normalizeSingleHotkeyKey(key);
    if (!normalized || seen.has(normalized)) {
      continue;
    }

    seen.add(normalized);

    if (MODIFIER_KEYS.has(normalized)) {
      modifiers.push(normalized);
    } else {
      primaryKeys.push(normalized);
    }
  }

  modifiers.sort(
    (left, right) => MODIFIER_ORDER.indexOf(left as (typeof MODIFIER_ORDER)[number]) - MODIFIER_ORDER.indexOf(right as (typeof MODIFIER_ORDER)[number]),
  );

  if (primaryKeys.length > 1) {
    return [...modifiers, primaryKeys[primaryKeys.length - 1]];
  }

  return [...modifiers, ...primaryKeys];
}

export function formatHotkeyDisplay(keys: Iterable<string>): string {
  const normalized = normalizeHotkeyKeys(keys);
  if (IS_MAC) {
    return normalized.map(getKeyLabel).join('');
  }
  return normalized.join(' + ');
}

export function createRecordingHotkeyConfig(keys: Iterable<string>): RecordingHotkeyConfig {
  const normalized = normalizeHotkeyKeys(keys);

  if (!normalized.length) {
    return DEFAULT_RECORDING_HOTKEY;
  }

  return {
    keys: normalized,
    display: normalized.join(' + '),
  };
}

export function parseRecordingHotkeyConfig(value: string | null): RecordingHotkeyConfig {
  if (!value) {
    return DEFAULT_RECORDING_HOTKEY;
  }

  try {
    const parsed = JSON.parse(value) as Partial<RecordingHotkeyConfig>;
    if (!Array.isArray(parsed.keys)) {
      return DEFAULT_RECORDING_HOTKEY;
    }

    return createRecordingHotkeyConfig(parsed.keys);
  } catch {
    return DEFAULT_RECORDING_HOTKEY;
  }
}

export function loadRecordingHotkeyConfig(): RecordingHotkeyConfig {
  if (typeof window === 'undefined') {
    return DEFAULT_RECORDING_HOTKEY;
  }

  return parseRecordingHotkeyConfig(window.localStorage.getItem(RECORDING_HOTKEY_STORAGE_KEY));
}

export function persistRecordingHotkeyConfig(config: RecordingHotkeyConfig) {
  if (typeof window === 'undefined') {
    return;
  }

  window.localStorage.setItem(
    RECORDING_HOTKEY_STORAGE_KEY,
    JSON.stringify(createRecordingHotkeyConfig(config.keys)),
  );
}

export function normalizeKeyboardEventKey(key: string): string | null {
  return normalizeSingleHotkeyKey(key);
}

export function matchesHotkey(pressedKeys: ReadonlySet<string>, hotkey: RecordingHotkeyConfig): boolean {
  return hotkey.keys.length > 0 && hotkey.keys.every((key) => pressedKeys.has(key));
}

export function isHotkeyMember(key: string, hotkey: RecordingHotkeyConfig): boolean {
  return hotkey.keys.includes(key);
}
