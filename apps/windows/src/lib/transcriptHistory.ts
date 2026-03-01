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

export interface LocalHistoryImportSnapshot {
  count: number;
  signature: string | null;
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

export function getLocalHistoryImportSnapshot(): LocalHistoryImportSnapshot {
  const entries = readLocalHistory();

  if (entries.length === 0) {
    return {
      count: 0,
      signature: null,
    };
  }

  const signature = entries
    .map((entry) => entry.id)
    .sort()
    .join('|');

  return {
    count: entries.length,
    signature: `${entries.length}:${signature}`,
  };
}

function isUuid(value: string) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
    value,
  );
}

function toHex(value: number) {
  return value.toString(16).padStart(8, '0');
}

function createStableCloudId(sourceId: string) {
  if (isUuid(sourceId)) {
    return sourceId;
  }

  let hashA = 0x811c9dc5;
  let hashB = 0x01000193;
  let hashC = 0x9e3779b9;
  let hashD = 0x85ebca6b;

  for (let index = 0; index < sourceId.length; index += 1) {
    const code = sourceId.charCodeAt(index);
    hashA = Math.imul(hashA ^ code, 0x01000193) >>> 0;
    hashB = Math.imul(hashB ^ (code + index), 0x27d4eb2d) >>> 0;
    hashC = Math.imul(hashC ^ (code * 17 + index), 0x165667b1) >>> 0;
    hashD = Math.imul(hashD ^ (code * 31 + index), 0x85ebca77) >>> 0;
  }

  const hex = `${toHex(hashA)}${toHex(hashB)}${toHex(hashC)}${toHex(hashD)}`;
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

async function fetchExistingCloudIds(normalizedIds: string[]): Promise<Set<string>> {
  const auth = await getAuthenticatedClient();
  if (!auth || normalizedIds.length === 0) {
    return new Set();
  }

  const { data, error } = await auth.supabase
    .from('transcript_requests')
    .select('id')
    .in('id', normalizedIds);

  if (error) {
    throw new Error(error.message);
  }

  return new Set((data ?? []).map((entry) => entry.id));
}

export async function getPendingLocalHistoryImportCount(): Promise<number> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    return 0;
  }

  const localEntries = readLocalHistory();
  if (localEntries.length === 0) {
    return 0;
  }

  const normalizedIds = Array.from(
    new Set(localEntries.map((entry) => createStableCloudId(entry.id))),
  );

  try {
    const existingIds = await fetchExistingCloudIds(normalizedIds);
    return localEntries.filter((entry) => !existingIds.has(createStableCloudId(entry.id))).length;
  } catch (error) {
    console.error('Failed to check pending local history import:', error);
    return localEntries.length;
  }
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
  const audioFilePath =
    input.transcriptionMode === 'offline' ? input.transcriptTimestampId ?? id : null;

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

  const cloudId = isUuid(id) ? id : createStableCloudId(id);
  const { error } = await auth.supabase.from('transcript_requests').insert({
    id: cloudId,
    user_id: auth.user.id,
    transcript,
    word_count: metrics.wordCount,
    character_count: metrics.characterCount,
    duration_seconds: Math.max(0, Math.round(input.durationSeconds)),
    transcription_mode: input.transcriptionMode,
    recognition_language: input.recognitionLanguage,
    target_app: input.targetApp ?? null,
    audio_file_path: audioFilePath,
    has_audio_file: Boolean(audioFilePath),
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

  const cloudEntries = (data ?? []).map((entry) => ({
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

  const cloudIds = new Set(cloudEntries.map((entry) => entry.id));
  const localEntries = readLocalHistory().filter(
    (entry) => !cloudIds.has(createStableCloudId(entry.id))
  );

  return [...cloudEntries, ...localEntries].sort(
    (left, right) => new Date(right.createdAt).getTime() - new Date(left.createdAt).getTime()
  );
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

  const cloudEntries = (data ?? []).map((entry) => ({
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

  const normalizedQuery = query.trim().toLowerCase();
  const cloudIds = new Set(cloudEntries.map((entry) => entry.id));
  const localEntries = readLocalHistory()
    .filter((entry) => !cloudIds.has(createStableCloudId(entry.id)))
    .filter((entry) =>
      normalizedQuery ? entry.transcript.toLowerCase().includes(normalizedQuery) : true
    );

  return [...cloudEntries, ...localEntries].sort(
    (left, right) => new Date(right.createdAt).getTime() - new Date(left.createdAt).getTime()
  );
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
export async function syncLocalHistoryToCloud(): Promise<{ syncedCount: number; failedCount: number }> {
  const auth = await getAuthenticatedClient();
  if (!auth) {
    return { syncedCount: 0, failedCount: 0 };
  }

  const localEntries = readLocalHistory();
  if (localEntries.length === 0) {
    return { syncedCount: 0, failedCount: 0 };
  }

  let syncedCount = 0;
  let failedCount = 0;
  const normalizedIds = Array.from(
    new Set(localEntries.map((entry) => createStableCloudId(entry.id))),
  );
  const existingIds = await fetchExistingCloudIds(normalizedIds);

  for (const entry of localEntries) {
    const cloudId = createStableCloudId(entry.id);

    if (existingIds.has(cloudId)) {
      continue;
    }

    const { error } = await auth.supabase.from('transcript_requests').insert({
      id: cloudId,
      user_id: auth.user.id,
      transcript: entry.transcript,
      word_count: entry.wordCount,
      character_count: entry.characterCount,
      duration_seconds: entry.durationSeconds,
      transcription_mode: entry.transcriptionMode,
      recognition_language: entry.recognitionLanguage,
      target_app: entry.targetApp,
      created_at: entry.createdAt,
      audio_file_path: entry.transcriptionMode === 'offline' ? entry.id : null,
      has_audio_file: entry.transcriptionMode === 'offline',
    });

    if (!error) {
      syncedCount++;
      existingIds.add(cloudId);
    } else {
      failedCount++;
      console.error(`Failed to sync local entry ${entry.id} -> ${cloudId}:`, error.message);
    }
  }

  if (syncedCount > 0) {
    emitHistoryUpdated();
  }

  return { syncedCount, failedCount };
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
  const localEntries = readLocalHistory();
  const cloudId = isUuid(id) ? id : createStableCloudId(id);
  const relatedLocalIds = Array.from(
    new Set(
      localEntries
        .filter((entry) => entry.id === id || createStableCloudId(entry.id) === cloudId)
        .map((entry) => entry.id)
    )
  );

  // Сначала удаляем файлы из файловой системы
  if (relatedLocalIds.length > 0 || !isUuid(id)) {
    try {
      const { invoke } = await import('@tauri-apps/api/core');
      const fileIds = relatedLocalIds.length > 0 ? relatedLocalIds : [id];

      for (const fileId of fileIds) {
        await invoke('delete_transcript', { id: fileId });
      }
      console.log('✅ Deleted transcript files from file system');
    } catch (error) {
      console.error('Failed to delete transcript files:', error);
      // Продолжаем удаление даже если файлы не удалились
    }
  }

  const filteredEntries = localEntries.filter(
    (entry) => entry.id !== id && createStableCloudId(entry.id) !== cloudId
  );
  const removedLocalEntries = filteredEntries.length !== localEntries.length;

  if (!auth) {
    // Локальное удаление из localStorage
    if (!removedLocalEntries) {
      return false; // Запись не найдена
    }

    writeLocalHistory(filteredEntries);
    emitHistoryUpdated();
    return true;
  }

  if (removedLocalEntries) {
    writeLocalHistory(filteredEntries);
  }

  // Удаление из Supabase
  const { error } = await auth.supabase
    .from('transcript_requests')
    .delete()
    .eq('id', cloudId);

  if (error) {
    throw new Error(error.message);
  }

  emitHistoryUpdated();
  return true;
}

// Синхронизировать историю с файловой системой - удалить записи, папки которых не существуют
export async function syncHistoryWithFileSystem(): Promise<number> {
  const auth = await getAuthenticatedClient();

  if (auth) {
    return 0;
  }

  // Получаем список реально существующих папок
  let existingIds: string[] = [];
  try {
    const { invoke } = await import('@tauri-apps/api/core');
    existingIds = await invoke<string[]>('get_existing_transcript_ids');
  } catch (error) {
    console.error('Failed to get existing transcript IDs:', error);
    return 0;
  }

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

  console.log(`🗑️ Removed ${entriesToDelete.length} deleted transcripts from history`);
  emitHistoryUpdated();
  return entriesToDelete.length;
}
