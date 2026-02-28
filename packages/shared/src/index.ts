// Shared types and utilities for Voca

export interface Transcript {
  id: string;
  text: string;
  timestamp: number;
  language?: string;
}

export interface RecordingState {
  isRecording: boolean;
  duration: number;
  audioBlob?: Blob;
}

export interface AppSettings {
  apiKey?: string;
  language: 'en' | 'ru' | 'auto';
  enableAI: boolean;
  globalHotkey: string;
}

export const DEFAULT_SETTINGS: AppSettings = {
  language: 'auto',
  enableAI: true,
  globalHotkey: 'Alt+Space'
};

// Available tabs in sidebar
export type TabId = 'dictation' | 'history' | 'ai-commands' | 'stats' | 'integrations' | 'settings';

export interface TabConfig {
  id: TabId;
  label: string;
  icon: string;
  section?: string;
}

export const TABS: TabConfig[] = [
  { id: 'dictation', label: 'Диктовка', icon: 'Mic', section: 'Основное' },
  { id: 'history', label: 'История', icon: 'History', section: 'Основное' },
  { id: 'ai-commands', label: 'AI-команды', icon: 'Sparkles', section: 'Основное' },
  { id: 'stats', label: 'Статистика', icon: 'BarChart3', section: 'Основное' },
  { id: 'integrations', label: 'Интеграции', icon: 'Plug', section: 'Интеграции' },
  { id: 'settings', label: 'Настройки', icon: 'Settings', section: 'Настройки' },
];
