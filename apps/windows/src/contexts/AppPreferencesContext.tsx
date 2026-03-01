import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { disable, enable, isEnabled } from '@tauri-apps/plugin-autostart';

interface AppPreferencesContextType {
  launchAtLogin: boolean;
  showFlowBarAlways: boolean;
  showAppInTaskbar: boolean;
  dictationSoundEffects: boolean;
  muteMusicWhileDictating: boolean;
  setLaunchAtLogin: (value: boolean) => Promise<void>;
  setShowFlowBarAlways: (value: boolean) => void;
  setShowAppInTaskbar: (value: boolean) => void;
  setDictationSoundEffects: (value: boolean) => void;
  setMuteMusicWhileDictating: (value: boolean) => void;
}

const AppPreferencesContext = createContext<AppPreferencesContextType | undefined>(undefined);

function readBooleanPreference(key: string, fallback: boolean) {
  const saved = localStorage.getItem(key);
  if (saved === null) {
    return fallback;
  }

  return saved === 'true';
}

function canUseTauriApis() {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}

export function AppPreferencesProvider({ children }: { children: ReactNode }) {
  const [launchAtLogin, setLaunchAtLoginState] = useState(() => readBooleanPreference('launch_at_login', false));
  const [showFlowBarAlways, setShowFlowBarAlwaysState] = useState(() => readBooleanPreference('show_flow_bar_always', true));
  const [showAppInTaskbar, setShowAppInTaskbarState] = useState(() => readBooleanPreference('show_app_in_taskbar', true));
  const [dictationSoundEffects, setDictationSoundEffectsState] = useState(() => readBooleanPreference('dictation_sound_effects', true));
  const [muteMusicWhileDictating, setMuteMusicWhileDictatingState] = useState(() => readBooleanPreference('mute_music_while_dictating', false));

  useEffect(() => {
    localStorage.setItem('launch_at_login', String(launchAtLogin));
  }, [launchAtLogin]);

  useEffect(() => {
    localStorage.setItem('show_flow_bar_always', String(showFlowBarAlways));
  }, [showFlowBarAlways]);

  useEffect(() => {
    localStorage.setItem('show_app_in_taskbar', String(showAppInTaskbar));
  }, [showAppInTaskbar]);

  useEffect(() => {
    localStorage.setItem('dictation_sound_effects', String(dictationSoundEffects));
  }, [dictationSoundEffects]);

  useEffect(() => {
    localStorage.setItem('mute_music_while_dictating', String(muteMusicWhileDictating));
  }, [muteMusicWhileDictating]);

  useEffect(() => {
    if (!canUseTauriApis()) {
      return;
    }

    let cancelled = false;

    isEnabled()
      .then((enabled) => {
        if (!cancelled) {
          setLaunchAtLoginState(enabled);
        }
      })
      .catch((error) => {
        console.error('Failed to read autostart state:', error);
      });

    return () => {
      cancelled = true;
    };
  }, []);

  const value = useMemo<AppPreferencesContextType>(() => ({
    launchAtLogin,
    showFlowBarAlways,
    showAppInTaskbar,
    dictationSoundEffects,
    muteMusicWhileDictating,
    async setLaunchAtLogin(nextValue: boolean) {
      const previousValue = launchAtLogin;
      setLaunchAtLoginState(nextValue);

      if (!canUseTauriApis()) {
        return;
      }

      try {
        if (nextValue) {
          await enable();
        } else {
          await disable();
        }
      } catch (error) {
        console.error('Failed to toggle autostart:', error);
        setLaunchAtLoginState(previousValue);
      }
    },
    setShowFlowBarAlways: setShowFlowBarAlwaysState,
    setShowAppInTaskbar: setShowAppInTaskbarState,
    setDictationSoundEffects: setDictationSoundEffectsState,
    setMuteMusicWhileDictating: setMuteMusicWhileDictatingState,
  }), [
    dictationSoundEffects,
    launchAtLogin,
    muteMusicWhileDictating,
    showAppInTaskbar,
    showFlowBarAlways,
  ]);

  return (
    <AppPreferencesContext.Provider value={value}>
      {children}
    </AppPreferencesContext.Provider>
  );
}

export function useAppPreferences() {
  const context = useContext(AppPreferencesContext);
  if (!context) {
    throw new Error('useAppPreferences must be used within AppPreferencesProvider');
  }

  return context;
}
