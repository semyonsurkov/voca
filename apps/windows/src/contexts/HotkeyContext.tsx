import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { invoke } from '@tauri-apps/api/core';
import {
  createRecordingHotkeyConfig,
  DEFAULT_RECORDING_HOTKEY,
  loadRecordingHotkeyConfig,
  persistRecordingHotkeyConfig,
  type RecordingHotkeyConfig,
} from '../constants/hotkeys';

interface HotkeyContextType {
  recordingHotkey: RecordingHotkeyConfig;
  setRecordingHotkey: (hotkey: RecordingHotkeyConfig) => void;
  resetRecordingHotkey: () => void;
}

const HotkeyContext = createContext<HotkeyContextType | undefined>(undefined);

export function useHotkey() {
  const context = useContext(HotkeyContext);
  if (!context) {
    throw new Error('useHotkey must be used within HotkeyProvider');
  }

  return context;
}

interface HotkeyProviderProps {
  children: ReactNode;
}

export function HotkeyProvider({ children }: HotkeyProviderProps) {
  const [recordingHotkey, setRecordingHotkeyState] = useState<RecordingHotkeyConfig>(() => loadRecordingHotkeyConfig());

  useEffect(() => {
    persistRecordingHotkeyConfig(recordingHotkey);

    void invoke('set_recording_hotkey', { config: recordingHotkey }).catch((error) => {
      console.error('Failed to sync recording hotkey with native runtime:', error);
    });
  }, [recordingHotkey]);

  const setRecordingHotkey = (hotkey: RecordingHotkeyConfig) => {
    setRecordingHotkeyState(createRecordingHotkeyConfig(hotkey.keys));
  };

  const resetRecordingHotkey = () => {
    setRecordingHotkeyState(DEFAULT_RECORDING_HOTKEY);
  };

  return (
    <HotkeyContext.Provider value={{ recordingHotkey, setRecordingHotkey, resetRecordingHotkey }}>
      {children}
    </HotkeyContext.Provider>
  );
}
