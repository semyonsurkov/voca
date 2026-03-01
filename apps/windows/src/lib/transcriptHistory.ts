import { getSupabaseClient } from './supabase';
import { getTranscriptMetrics } from './transcriptMetrics';

export type TranscriptionMode = 'online' | 'offline';
export const TRANSCRIPT_HISTORY_UPDATED_EVENT = 'voca:history-updated';
const LOCAL_HISTORY_STORAGE_KEY = 'voca_local_transcript_history';

export interface TranscriptHistoryEntry {
  id: string;
  transcript: string;
  wordCount: number;
  characterCount: number;
  durationSeconds: number;
  transcriptionMode: TranscriptionMode;
  recognitionLanguage: string | null;
  targetApp: string | null;
  createdAt: string;
}

export interface UserUsageStats {
  totalRequests: number;
  totalWords: number;
  totalCharacters: number;
  totalRecordingSeconds: number;
  requestsToday: number;
  wordsToday: number;
  lastRequestAt: string | null;
}

export const EMPTY_USAGE_STATS: UserUsageStats = {
  totalRequests: 0,
  totalWords: 0,
  totalCharacters: 0,
  totalRecordingSeconds: 0,
  requestsToday: 0,
  wordsToday: 0,
  lastRequestAt: null,
};

export interface AppUsageEntry {
  targetApp: string;
  usageCount: number;
  lastUsedAt: string;
}

interface SaveTranscriptRequestInput {
  transcript: string;
  durationSeconds: number;
  transcriptionMode: TranscriptionMode;
  recognitionLanguage: string | null;
  targetApp?: string | null;
  id?: string; // Опциональный ID для записи (используется timestamp из Rust)
  transcriptTimestampId?: string; // ID папки с аудио (timestamp) для оффлайн режима
}

function emitHistoryUpdated() {
  if (typeof window !== 'undefined') {
    window.dispatchEvent(new CustomEvent(TRANSCRIPT_HISTORY_UPDATED_EVENT));
  }
}

function createLocalHistoryId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }

  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function readLocalHistory(): TranscriptHistoryEntry[] {
  if (typeof window === 'undefined') {
    return [];
  }

  try {
    const parsed = JSON.parse(localStorage.getItem(LOCAL_HISTORY_STORAGE_KEY) ?? '[]');
    if (!Array.isArray(parsed)) {
      return [];
    }

    return parsed
      .filter((entry): entry is TranscriptHistoryEntry => Boolean(entry && typeof entry === 'object'))
      .map((entry) => {
        const transcriptionMode: TranscriptionMode =
          entry.transcriptionMode === 'offline' ? 'offline' : 'online';

        return {
          id: String(entry.id ?? createLocalHistoryId()),
          transcript: String(entry.transcript ?? ''),
          wordCount: Number(entry.wordCount ?? 0),
          characterCount: Number(entry.characterCount ?? 0),
          durationSeconds: Number(entry.durationSeconds ?? 0),
          transcriptionMode,
          recognitionLanguage:
            typeof entry.recognitionLanguage === 'string' ? entry.recognitionLanguage : null,
          targetApp: typeof entry.targetApp === 'string' ? entry.targetApp : null,
          createdAt:
            typeof entry.createdAt === 'string' ? entry.createdAt : new Date().toISOString(),
        };
      })
      .sort((left, right) => new Date(right.createdAt).getTime() - new Date(left.createdAt).getTime());
  } catch (error) {
    console.error('Failed to read local transcript history:', error);
    return [];
  }
}

function writeLocalHistory(entries: TranscriptHistoryEntry[]) {
  if (typeof window === 'undefined') {
    return;
  }

  localStorage.setItem(LOCAL_HISTORY_STORAGE_KEY, JSON.stringify(entries));
}

function isSameLocalDay(left: Date, right: Date) {
  return (
    left.getFullYear() === right.getFullYear() &&
    left.getMonth() === right.getMonth() &&
    left.getDate() === right.getDate()
  );
}

function buildLocalUsageStats(entries: TranscriptHistoryEntry[]): UserUsageStats {
  if (entries.length === 0) {
    return EMPTY_USAGE_STATS;
  }

  const now = new Date();
  let totalWords = 0;
  let totalCharacters = 0;
  let totalRecordingSeconds = 0;
  let requestsToday = 0;
  let wordsToday = 0;

  for (const entry of entries) {
    totalWords += entry.wordCount;
    totalCharacters += entry.characterCount;
    totalRecordingSeconds += entry.durationSeconds;

    if (isSameLocalDay(new Date(entry.createdAt), now)) {
      requestsToday += 1;
      wordsToday += entry.wordCount;
    }
  }

  return {
    totalRequests: entries.length,
    totalWords,
    totalCharacters,
    totalRecordingSeconds,
    requestsToday,
    wordsToday,
    lastRequestAt: entries[0]?.createdAt ?? null,
  };
}

async function getAuthenticatedClient() {
  const supabase = getSupabaseClient();
  if (!supabase) {
    return null;
  }

  const {
    data: { session },
    error,
  } = await supabase.auth.getSession();

  const user = session?.user ?? null;
  if (error || !user) {
    return null;
  }

  return { supabase, user };
}

export async function saveTranscriptRequest(input: SaveTranscriptRequestInput): Promise<boolean> {
  const transcript = input.transcript.trim();
  const metrics = getTranscriptMetrics(transcript);
  const auth = await getAuthenticatedClient();

  // Используем переданный ID или генерируем новый
  const id = input.id || createLocalHistoryId();

  if (!auth) {
    const nextEntry: TranscriptHistoryEntry = {
      id,
      transcript,
      wordCount: metrics.wordCount,
      characterCount: metrics.characterCount,
      durationSeconds: Math.max(0, Math.round(input.durationSeconds)),
      transcriptionMode: input.transcriptionMode,
      recognitionLanguage: input.recognitionLanguage,
      targetApp: input.targetApp ?? null,
      createdAt: new Date().toISOString(),
    };

    const currentEntries = readLocalHistory();
    writeLocalHistory([nextEntry, ...currentEntries]);
    emitHistoryUpdated();
    return true;
  }

  const { error } = await auth.supabase.from('transcript_requests').insert({
    id, // Используем тот же ID
    user_id: auth.user.id,
    transcript,
    word_count: metrics.wordCount,
    character_count: metrics.characterCount,
    duration_seconds: Math.max(0, Math.round(input.durationSeconds)),
    transcription_mode: input.transcriptionMode,
    recognition_language: input.recognitionLanguage,
    target_app: input.targetApp ?? null,
  });

  if (error) {
    console.error('Failed to store transcript history:', error.message);
    return false;
  }

  emitHistoryUpdated();

  return true;
}

export async function listTranscriptHistory(): Promise<TranscriptHistoryEntry[]> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    return readLocalHistory();
  }

  const { data, error } = await auth.supabase
    .from('transcript_requests')
    .select('id, transcript, word_count, character_count, duration_seconds, transcription_mode, recognition_language, target_app, created_at')
    .order('created_at', { ascending: false });

  if (error) {
    throw new Error(error.message);
  }

  return (data ?? []).map((entry) => ({
    id: entry.id,
    transcript: entry.transcript,
    wordCount: entry.word_count,
    characterCount: entry.character_count,
    durationSeconds: entry.duration_seconds,
    transcriptionMode: entry.transcription_mode,
    recognitionLanguage: entry.recognition_language,
    targetApp: entry.target_app,
    createdAt: entry.created_at,
  }));
}

// Поиск по истории с фильтрацией
export async function searchTranscriptHistory(query: string): Promise<TranscriptHistoryEntry[]> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    // Локальный поиск
    const entries = readLocalHistory();
    if (!query.trim()) {
      return entries;
    }
    const normalizedQuery = query.trim().toLowerCase();
    return entries.filter((entry) =>
      entry.transcript.toLowerCase().includes(normalizedQuery)
    );
  }

  // Поиск в БД через Supabase
  let dbQuery = auth.supabase
    .from('transcript_requests')
    .select('id, transcript, word_count, character_count, duration_seconds, transcription_mode, recognition_language, target_app, created_at');

  if (query.trim()) {
    dbQuery = dbQuery.ilike('transcript', `%${query.trim()}%`);
  }

  const { data, error } = await dbQuery.order('created_at', { ascending: false });

  if (error) {
    throw new Error(error.message);
  }

  return (data ?? []).map((entry) => ({
    id: entry.id,
    transcript: entry.transcript,
    wordCount: entry.word_count,
    characterCount: entry.character_count,
    durationSeconds: entry.duration_seconds,
    transcriptionMode: entry.transcription_mode,
    recognitionLanguage: entry.recognition_language,
    targetApp: entry.target_app,
    createdAt: entry.created_at,
  }));
}

export async function getUserUsageStats(): Promise<UserUsageStats | null> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    return buildLocalUsageStats(readLocalHistory());
  }

  const { data, error } = await auth.supabase
    .from('user_usage_stats')
    .select('total_requests, total_words, total_characters, total_recording_seconds, requests_today, words_today, last_request_at')
    .maybeSingle();

  if (error) {
    throw new Error(error.message);
  }

  if (!data) {
    return EMPTY_USAGE_STATS;
  }

  return {
    totalRequests: data.total_requests,
    totalWords: data.total_words,
    totalCharacters: data.total_characters,
    totalRecordingSeconds: data.total_recording_seconds,
    requestsToday: data.requests_today,
    wordsToday: data.words_today,
    lastRequestAt: data.last_request_at,
  };
}

// Синхронизирует локальные записи с облаком после логина
export async function syncLocalHistoryToCloud(): Promise<number> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    return 0;
  }

  const localEntries = readLocalHistory();
  if (localEntries.length === 0) {
    return 0;
  }

  let syncedCount = 0;

  for (const entry of localEntries) {
    // Проверяем, есть ли уже запись с таким id в БД
    const { data: existing } = await auth.supabase
      .from('transcript_requests')
      .select('id')
      .eq('id', entry.id)
      .maybeSingle();

    if (existing) {
      // Запись уже существует, пропускаем
      continue;
    }

    // Вставляем новую запись
    const { error } = await auth.supabase.from('transcript_requests').insert({
      id: entry.id,
      user_id: auth.user.id,
      transcript: entry.transcript,
      word_count: entry.wordCount,
      character_count: entry.characterCount,
      duration_seconds: entry.durationSeconds,
      transcription_mode: entry.transcriptionMode,
      recognition_language: entry.recognitionLanguage,
      target_app: entry.targetApp,
      created_at: entry.createdAt,
    });

    if (!error) {
      syncedCount++;
    }
  }

  if (syncedCount > 0) {
    emitHistoryUpdated();
  }

  return syncedCount;
}

// Получить статистику использования по приложениям
export async function getAppUsageStats(): Promise<AppUsageEntry[]> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    // Для локального режима считаем из localStorage
    const entries = readLocalHistory();
    const appMap = new Map<string, number>();

    for (const entry of entries) {
      const app = entry.targetApp || 'unknown';
      appMap.set(app, (appMap.get(app) || 0) + 1);
    }

    return Array.from(appMap.entries())
      .map(([targetApp, usageCount]) => ({
        targetApp,
        usageCount,
        lastUsedAt: entries.find((e) => (e.targetApp || 'unknown') === targetApp)?.createdAt || new Date().toISOString(),
      }))
      .sort((a, b) => b.usageCount - a.usageCount);
  }

  const { data, error } = await auth.supabase
    .from('user_app_stats')
    .select('target_app, usage_count, last_used_at')
    .order('usage_count', { ascending: false });

  if (error) {
    throw new Error(error.message);
  }

  return (data ?? []).map((entry) => ({
    targetApp: entry.target_app,
    usageCount: entry.usage_count,
    lastUsedAt: entry.last_used_at,
  }));
}

// Удалить запись из истории
export async function deleteTranscriptEntry(id: string): Promise<boolean> {
  const auth = await getAuthenticatedClient();

  // Сначала удаляем файлы из файловой системы
  try {
    const { invoke } = await import('@tauri-apps/api/core');
    await invoke('delete_transcript', { id });
    console.log('✅ Deleted transcript files from file system');
  } catch (error) {
    console.error('Failed to delete transcript files:', error);
    // Продолжаем удаление даже если файлы не удалились
  }

  if (!auth) {
    // Локальное удаление из localStorage
    const entries = readLocalHistory();
    const filteredEntries = entries.filter((entry) => entry.id !== id);

    if (filteredEntries.length === entries.length) {
      return false; // Запись не найдена
    }

    writeLocalHistory(filteredEntries);
    emitHistoryUpdated();
    return true;
  }

  // Удаление из Supabase
  const { error } = await auth.supabase
    .from('transcript_requests')
    .delete()
    .eq('id', id);

  if (error) {
    throw new Error(error.message);
  }

  emitHistoryUpdated();
  return true;
}

// Синхронизировать историю с файловой системой - удалить записи, папки которых не существуют
export async function syncHistoryWithFileSystem(): Promise<number> {
  const auth = await getAuthenticatedClient();

  // Получаем список реально существующих папок
  let existingIds: string[] = [];
  try {
    const { invoke } = await import('@tauri-apps/api/core');
    existingIds = await invoke<string[]>('get_existing_transcript_ids');
  } catch (error) {
    console.error('Failed to get existing transcript IDs:', error);
    return 0;
  }

  if (!auth) {
    // Локальная синхронизация
    const entries = readLocalHistory();
    const entriesToDelete = entries.filter(
      (entry) => entry.transcriptionMode === 'offline' && !existingIds.includes(entry.id)
    );

    if (entriesToDelete.length === 0) {
      return 0;
    }

    const idsToDelete = new Set(entriesToDelete.map((e) => e.id));
    const filteredEntries = entries.filter((entry) => !idsToDelete.has(entry.id));

    writeLocalHistory(filteredEntries);

    if (entriesToDelete.length > 0) {
      console.log(`🗑️ Removed ${entriesToDelete.length} deleted transcripts from history`);
      emitHistoryUpdated();
    }

    return entriesToDelete.length;
  }

  // Для Supabase - получаем все записи и удаляем те, папок которых нет
  const { data: allEntries, error } = await auth.supabase
    .from('transcript_requests')
    .select('id, transcription_mode')
    .order('created_at', { ascending: false });

  if (error) {
    console.error('Failed to fetch entries for sync:', error);
    return 0;
  }

  const entriesToDelete = (allEntries ?? []).filter(
    (entry) => entry.transcription_mode === 'offline' && !existingIds.includes(entry.id)
  );

  if (entriesToDelete.length === 0) {
    return 0;
  }

  // Удаляем из Supabase
  const idsToDelete = entriesToDelete.map((e) => e.id);
  const { error: deleteError } = await auth.supabase
    .from('transcript_requests')
    .delete()
    .in('id', idsToDelete);

  if (deleteError) {
    console.error('Failed to delete orphaned entries:', deleteError);
    return 0;
  }

  console.log(`🗑️ Removed ${entriesToDelete.length} deleted transcripts from cloud`);
  emitHistoryUpdated();
  return entriesToDelete.length;
}
