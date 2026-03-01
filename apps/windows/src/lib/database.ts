/**
 * Local SQLite Database API
 *
 * Все данные транскрипций хранятся локально в SQLite.
 * При наличии сети синхронизируются с Supabase.
 */

import { invoke } from '@tauri-apps/api/core';

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

export interface TranscriptRecord {
  id: string;
  transcript: string;
  word_count: number;
  character_count: number;
  duration_seconds: number;
  transcription_mode: 'online' | 'offline';
  recognition_language: string | null;
  target_app: string | null;
  created_at: string;
  synced: boolean;
}

export interface StatsRecord {
  total_words: number;
  total_characters: number;
  total_duration: number;
  total_count: number;
}

// ---------------------------------------------------------------------------
// Database API
// ---------------------------------------------------------------------------

/**
 * Инициализировать базу данных (вызывается автоматически при старте приложения)
 */
export async function initDatabase(): Promise<void> {
  return invoke('db_init');
}

/**
 * Сохранить транскрипцию в локальную базу данных
 */
export async function saveTranscript(data: {
  id: string;
  transcript: string;
  word_count: number;
  character_count: number;
  duration_seconds: number;
  transcription_mode: string;
  recognition_language?: string;
  target_app?: string;
  created_at: string;
}): Promise<void> {
  return invoke('db_save_transcript', {
    id: data.id,
    transcript: data.transcript,
    wordCount: data.word_count,
    characterCount: data.character_count,
    durationSeconds: data.duration_seconds,
    transcriptionMode: data.transcription_mode,
    recognitionLanguage: data.recognition_language || null,
    targetApp: data.target_app || null,
    createdAt: data.created_at,
  });
}

/**
 * Получить все транскрипции из локальной базы
 */
export async function getTranscripts(options?: {
  limit?: number;
  offset?: number;
}): Promise<TranscriptRecord[]> {
  return invoke('db_get_transcripts', {
    limit: options?.limit,
    offset: options?.offset,
  });
}

/**
 * Получить транскрипцию по ID
 */
export async function getTranscript(id: string): Promise<TranscriptRecord | null> {
  return invoke('db_get_transcript', { id });
}

/**
 * Удалить транскрипцию из локальной базы
 */
export async function deleteTranscript(id: string): Promise<boolean> {
  return invoke('db_delete_transcript', { id });
}

/**
 * Получить несинхронизированные транскрипции
 */
export async function getPendingSync(): Promise<TranscriptRecord[]> {
  return invoke('db_get_pending_sync');
}

/**
 * Отметить транскрипцию как синхронизированную
 */
export async function markAsSynced(id: string): Promise<void> {
  return invoke('db_mark_as_synced', { id });
}

/**
 * Получить статистику из локальной базы
 */
export async function getStats(): Promise<StatsRecord> {
  return invoke('db_get_stats');
}
