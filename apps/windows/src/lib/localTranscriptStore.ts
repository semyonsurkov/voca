/**
 * Локальное хранилище транскрипций на основе SQLite
 *
 * Заменяет localStorage для хранения истории транскрипций.
 * Данные синхронизируются с Supabase при наличии сети.
 */

import { getTranscripts, saveTranscript as dbSaveTranscript, type TranscriptRecord } from './database';
import { getSupabaseClient } from './supabase';

const STATS_KEY = 'voca_usage_stats';

// ---------------------------------------------------------------------------
// Legacy Types (для совместимости со старым кодом)
// ---------------------------------------------------------------------------

export interface TranscriptRequest {
  transcript: string;
  durationSeconds: number;
  transcriptionMode: 'online' | 'offline';
  recognitionLanguage: string | null;
  targetApp: string | null;
  id?: string;
  createdAt?: string;
}

// ---------------------------------------------------------------------------
// Stats (пока остаются в localStorage)
// ---------------------------------------------------------------------------

interface UsageStats {
  totalWords: number;
  totalCharacters: number;
  totalHours: number;
  requestsToday: number;
  wordsToday: number;
  lastResetDate: string;
}

export function getStats(): UsageStats {
  const stored = localStorage.getItem(STATS_KEY);
  if (stored) {
    try {
      return JSON.parse(stored);
    } catch {
      // Fall through to defaults
    }
  }

  return {
    totalWords: 0,
    totalCharacters: 0,
    totalHours: 0,
    requestsToday: 0,
    wordsToday: 0,
    lastResetDate: new Date().toDateString(),
  };
}

function saveStats(stats: UsageStats): void {
  localStorage.setItem(STATS_KEY, JSON.stringify(stats));
}

export function updateStats(wordCount: number, charCount: number, durationSeconds: number): void {
  const stats = getStats();
  const today = new Date().toDateString();

  // Сбрасываем дневные счётчики если наступил новый день
  if (stats.lastResetDate !== today) {
    stats.requestsToday = 0;
    stats.wordsToday = 0;
    stats.lastResetDate = today;
  }

  stats.totalWords += wordCount;
  stats.totalCharacters += charCount;
  stats.totalHours += durationSeconds / 3600;
  stats.requestsToday += 1;
  stats.wordsToday += wordCount;

  saveStats(stats);
}

// ---------------------------------------------------------------------------
// Transcripts (SQLite + Supabase sync)
// ---------------------------------------------------------------------------

/**
 * Получить все транскрипции (объединяет локальные и облачные)
 */
export async function getAllTranscripts(): Promise<TranscriptRecord[]> {
  const local = await getTranscripts();

  // Если есть Supabase - получаем облачные данные
  const supabase = getSupabaseClient();
  if (supabase) {
    try {
      const { data: { user } } = await supabase.auth.getUser();
      if (user) {
        const { data: cloudData } = await supabase
          .from('transcripts')
          .select('*')
          .eq('user_id', user.id)
          .order('created_at', { ascending: false });

        if (cloudData) {
          // Объединяем локальные и облачные данные
          // Локальные имеют приоритет
          const cloudIds = new Set(cloudData.map((t: any) => t.id));
          const localOnly = local.filter(t => !cloudIds.has(t.id));

          // Преобразуем облачные данные в наш формат
          const cloudRecords: TranscriptRecord[] = cloudData.map((t: any) => ({
            id: t.id,
            transcript: t.transcript,
            word_count: t.word_count || 0,
            character_count: t.character_count || 0,
            duration_seconds: t.duration_seconds || 0,
            transcription_mode: t.transcription_mode || 'offline',
            recognition_language: t.recognition_language,
            target_app: t.target_app,
            created_at: t.created_at,
            synced: true,
          }));

          return [...cloudRecords, ...localOnly];
        }
      }
    } catch (error) {
      console.error('Failed to fetch cloud transcripts:', error);
    }
  }

  return local;
}

/**
 * Сохранить транскрипцию (локально + облако если доступно)
 */
export async function saveTranscriptRequest(request: TranscriptRequest): Promise<void> {
  const id = request.id || crypto.randomUUID();
  const createdAt = request.createdAt || new Date().toISOString();

  const wordCount = request.transcript.split(/\s+/).filter(Boolean).length;
  const characterCount = request.transcript.length;

  // 1. Сохраняем в локальную SQLite базу
  await dbSaveTranscript({
    id,
    transcript: request.transcript,
    word_count: wordCount,
    character_count: characterCount,
    duration_seconds: request.durationSeconds,
    transcription_mode: request.transcriptionMode,
    recognition_language: request.recognitionLanguage || undefined,
    target_app: request.targetApp || undefined,
    created_at: createdAt,
  });

  // 2. Обновляем статистику
  updateStats(wordCount, characterCount, request.durationSeconds);

  // 3. Синхронизируем с Supabase если доступно
  const supabase = getSupabaseClient();
  if (supabase) {
    try {
      const { data: { user } } = await supabase.auth.getUser();
      if (user) {
        await supabase
          .from('transcripts')
          .upsert({
            id,
            user_id: user.id,
            transcript: request.transcript,
            word_count: wordCount,
            character_count: characterCount,
            duration_seconds: request.durationSeconds,
            transcription_mode: request.transcriptionMode,
            recognition_language: request.recognitionLanguage || undefined,
            target_app: request.targetApp || undefined,
            created_at: createdAt,
            updated_at: new Date().toISOString(),
          });

        // Отмечаем как синхронизированную
        const { markAsSynced } = await import('./database');
        await markAsSynced(id);
      }
    } catch (error) {
      console.error('Failed to sync to cloud:', error);
      // Ошибка синхронизации не критична - данные сохранены локально
    }
  }
}

/**
 * Синхронизировать локальные данные с облаком
 */
export async function syncLocalHistoryToCloud(): Promise<number> {
  const { getPendingSync, markAsSynced } = await import('./database');
  const supabase = getSupabaseClient();

  if (!supabase) {
    return 0;
  }

  const { data: { user } } = await supabase.auth.getUser();
  if (!user) {
    return 0;
  }

  const pending = await getPendingSync();
  let synced = 0;

  for (const transcript of pending) {
    try {
      await supabase
        .from('transcripts')
        .upsert({
          id: transcript.id,
          user_id: user.id,
          transcript: transcript.transcript,
          word_count: transcript.word_count,
          character_count: transcript.character_count,
          duration_seconds: transcript.duration_seconds,
          transcription_mode: transcript.transcription_mode,
          recognition_language: transcript.recognition_language || undefined,
          target_app: transcript.target_app || undefined,
          created_at: transcript.created_at,
          updated_at: new Date().toISOString(),
        });

      await markAsSynced(transcript.id);
      synced++;
    } catch (error) {
      console.error(`Failed to sync transcript ${transcript.id}:`, error);
    }
  }

  return synced;
}
