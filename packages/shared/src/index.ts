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
  globalHotkey: 'Win+Alt+V'
};
