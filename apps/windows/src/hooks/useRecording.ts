import { useState, useRef, useCallback, useEffect } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { emit, emitTo } from '@tauri-apps/api/event';
import { useAppPreferences } from '../contexts/AppPreferencesContext';
import { getSelectedSpeechProfileConfig, setStoredSpeechRateLimitSnapshot } from '../lib/aiProviders';
import { saveTranscriptRequest } from '../lib/transcriptHistory';
import { getQueueManager } from '../lib/queueManager';

// ---------------------------------------------------------------------------
// WAV encoder — записываем PCM напрямую, без зависимости от MediaRecorder
// и его кодеков. WAV гарантированно принимается Whisper на всех платформах.
// ---------------------------------------------------------------------------

function writeString(view: DataView, offset: number, str: string) {
  for (let i = 0; i < str.length; i++) {
    view.setUint8(offset + i, str.charCodeAt(i));
  }
}

function encodeWAV(samples: Float32Array, sampleRate: number): ArrayBuffer {
  const dataLen = samples.length * 2; // 16-bit = 2 bytes per sample
  const buffer = new ArrayBuffer(44 + dataLen);
  const view = new DataView(buffer);

  writeString(view, 0, 'RIFF');
  view.setUint32(4, 36 + dataLen, true);
  writeString(view, 8, 'WAVE');
  writeString(view, 12, 'fmt ');
  view.setUint32(16, 16, true);         // PCM chunk size
  view.setUint16(20, 1, true);          // PCM format
  view.setUint16(22, 1, true);          // mono
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * 2, true); // byte rate
  view.setUint16(32, 2, true);          // block align
  view.setUint16(34, 16, true);         // bits per sample
  writeString(view, 36, 'data');
  view.setUint32(40, dataLen, true);

  let offset = 44;
  for (let i = 0; i < samples.length; i++, offset += 2) {
    const s = Math.max(-1, Math.min(1, samples[i]));
    view.setInt16(offset, s < 0 ? s * 0x8000 : s * 0x7fff, true);
  }

  return buffer;
}

function getUiLanguage(): 'ru' | 'en' {
  return localStorage.getItem('language') === 'en' ? 'en' : 'ru';
}

function getUiText() {
  return getUiLanguage() === 'en'
    ? {
        silence: 'Voca did not detect any spoken words, so this transcription is empty.',
        pasteError: 'Could not paste text into the active field',
        apiKeyMissing: 'The selected online provider key is not set. Add it in Settings or enable offline mode.',
        endpointMissing: 'A compatible provider URL is not set. Add it in Settings before using online mode.',
        genericError: 'Error: ',
        modelMissing: 'No model selected. Choose a model in Settings.',
        offlineError: 'Offline transcription error: ',
        micError: 'Could not access the microphone',
      }
    : {
        silence: 'Voca не обнаружил слов в диктовке, поэтому это распознавание пусто.',
        pasteError: 'Не удалось вставить текст в активное поле',
        apiKeyMissing: 'Ключ выбранного онлайн-провайдера не задан — добавьте его в Настройках или включите оффлайн-режим',
        endpointMissing: 'URL совместимого провайдера не задан — добавьте его в Настройках перед онлайн-режимом',
        genericError: 'Ошибка: ',
        modelMissing: 'Модель не выбрана — выберите модель в Настройках',
        offlineError: 'Ошибка оффлайн-распознавания: ',
        micError: 'Не удалось получить доступ к микрофону',
      };
}

const SILENCE_MESSAGE = getUiText().silence;
const SILENCE_RMS_THRESHOLD = 0.01;
const SILENCE_PEAK_THRESHOLD = 0.05;
const MIN_DURATION_SECONDS = 0.5;
const ANALYSIS_FRAME_MS = 20;
const NOISE_FLOOR_PERCENTILE = 0.2;
const NOISE_RMS_MULTIPLIER = 3;
const NOISE_PEAK_MULTIPLIER = 2.5;
const MIN_VOICED_RUN_FRAMES = 4;
const MIN_TOTAL_VOICED_FRAMES = 8;
const MIN_VOICED_RATIO = 0.08;
const TIMESTAMP_LINE_PATTERN = /\[\d{2}:\d{2}:\d{2}\.\d{3}\s*-->\s*\d{2}:\d{2}:\d{2}\.\d{3}\]\s*/g;

function getCompressedAudioMimeType(): string | null {
  if (typeof MediaRecorder === 'undefined') {
    return null;
  }

  const candidates = [
    'audio/webm;codecs=opus',
    'audio/ogg;codecs=opus',
    'audio/webm',
  ];

  for (const mimeType of candidates) {
    if (MediaRecorder.isTypeSupported(mimeType)) {
      return mimeType;
    }
  }

  return null;
}

interface SpeechAnalysis {
  hasSpeechLikeActivity: boolean;
  voicedFrames: number;
  totalFrames: number;
  voicedRatio: number;
  longestVoicedRun: number;
  rmsThreshold: number;
  peakThreshold: number;
}

function getPercentile(values: number[], percentile: number): number {
  if (values.length === 0) {
    return 0;
  }

  const sorted = [...values].sort((a, b) => a - b);
  const index = Math.min(
    sorted.length - 1,
    Math.max(0, Math.floor((sorted.length - 1) * percentile))
  );

  return sorted[index];
}

function analyzeSpeechSignal(samples: Float32Array, sampleRate: number): SpeechAnalysis {
  if (samples.length === 0) {
    return {
      hasSpeechLikeActivity: false,
      voicedFrames: 0,
      totalFrames: 0,
      voicedRatio: 0,
      longestVoicedRun: 0,
      rmsThreshold: SILENCE_RMS_THRESHOLD,
      peakThreshold: SILENCE_PEAK_THRESHOLD,
    };
  }

  const frameSize = Math.max(128, Math.floor(sampleRate * (ANALYSIS_FRAME_MS / 1000)));
  const rmsValues: number[] = [];
  const peakValues: number[] = [];

  for (let start = 0; start < samples.length; start += frameSize) {
    const end = Math.min(start + frameSize, samples.length);
    const frameLength = end - start;
    if (frameLength <= 0) {
      continue;
    }

    let sumSquares = 0;
    let peak = 0;

    for (let i = start; i < end; i++) {
      const abs = Math.abs(samples[i]);
      sumSquares += abs * abs;
      if (abs > peak) {
        peak = abs;
      }
    }

    rmsValues.push(Math.sqrt(sumSquares / frameLength));
    peakValues.push(peak);
  }

  if (rmsValues.length === 0) {
    return {
      hasSpeechLikeActivity: false,
      voicedFrames: 0,
      totalFrames: 0,
      voicedRatio: 0,
      longestVoicedRun: 0,
      rmsThreshold: SILENCE_RMS_THRESHOLD,
      peakThreshold: SILENCE_PEAK_THRESHOLD,
    };
  }

  const rmsNoiseFloor = getPercentile(rmsValues, NOISE_FLOOR_PERCENTILE);
  const peakNoiseFloor = getPercentile(peakValues, NOISE_FLOOR_PERCENTILE);
  const rmsThreshold = Math.max(SILENCE_RMS_THRESHOLD * 1.8, rmsNoiseFloor * NOISE_RMS_MULTIPLIER);
  const peakThreshold = Math.max(SILENCE_PEAK_THRESHOLD * 1.2, peakNoiseFloor * NOISE_PEAK_MULTIPLIER);

  let voicedFrames = 0;
  let currentVoicedRun = 0;
  let longestVoicedRun = 0;

  for (let i = 0; i < rmsValues.length; i++) {
    const isVoicedFrame = rmsValues[i] >= rmsThreshold && peakValues[i] >= peakThreshold;

    if (isVoicedFrame) {
      voicedFrames += 1;
      currentVoicedRun += 1;
      longestVoicedRun = Math.max(longestVoicedRun, currentVoicedRun);
    } else {
      currentVoicedRun = 0;
    }
  }

  const totalFrames = rmsValues.length;
  const voicedRatio = voicedFrames / totalFrames;
  const hasSpeechLikeActivity =
    longestVoicedRun >= MIN_VOICED_RUN_FRAMES &&
    (voicedFrames >= MIN_TOTAL_VOICED_FRAMES || voicedRatio >= MIN_VOICED_RATIO);

  return {
    hasSpeechLikeActivity,
    voicedFrames,
    totalFrames,
    voicedRatio,
    longestVoicedRun,
    rmsThreshold,
    peakThreshold,
  };
}

function markRecordingAsSilent(setTranscript: (value: string) => void, setError: (value: string | null) => void) {
  setTranscript(getUiText().silence);
  setError(null);
}

function normalizeTranscriptText(text: string): string {
  return text
    .replace(/\r\n/g, '\n')
    .replace(TIMESTAMP_LINE_PATTERN, '')
    .split('\n')
    .map((line) => line.trim())
    .filter(Boolean)
    .join(' ')
    .replace(/\s+/g, ' ')
    .replace(/\s+([,.;:!?])/g, '$1')
    .replace(/([,.;:!?])(?=\S)/g, '$1 ')
    .trim();
}

function getRecognitionLanguage(): string | null {
  const stored = localStorage.getItem('recognition_language');
  if (!stored || stored === 'auto') {
    return null;
  }

  return stored;
}

async function syncTranscriptRequest(
  transcript: string,
  durationSeconds: number,
  transcriptionMode: 'online' | 'offline',
  recognitionLanguage: string | null,
  transcriptId: string | null = null
) {
  const storedTranscript = transcript === getUiText().silence ? '' : transcript.trim();

  // Получаем информацию об активном окне
  let targetApp: string | null = null;
  try {
    targetApp = await invoke('get_active_window_info');
  } catch (error) {
    console.error('Failed to get active window info:', error);
  }

  // Используем переданный ID или генерируем новый
  const id = transcriptId || crypto.randomUUID();

  try {
    await saveTranscriptRequest({
      transcript: storedTranscript,
      durationSeconds,
      transcriptionMode,
      recognitionLanguage,
      targetApp,
      id, // Передаем ID
    });
  } catch (error) {
    console.error('Failed to sync transcript request:', error);
  }
}

// ---------------------------------------------------------------------------

// Whisper API pricing (as of 2025)
// $0.006 per minute of audio
const WHISPER_PRICE_PER_MINUTE = 0.006;

interface StoredApiUsageEntry {
  providerLabel: string;
  model: string;
  totalRequests: number;
  totalMinutes: number;
  totalCost: number;
  lastUpdate?: string;
}

interface StoredApiUsageStats {
  totalRequests: number;
  totalMinutes: number;
  totalCost: number;
  lastUpdate?: string;
  breakdown: Record<string, StoredApiUsageEntry>;
}

// Логирование использования API
function logApiUsage(
  fileSize: number,
  audioDurationSeconds: number,
  providerLabel: string,
  model: string,
  estimatedPricePerMinute: number | null = WHISPER_PRICE_PER_MINUTE,
  requestLatencySeconds?: number
) {
  const durationMinutes = audioDurationSeconds / 60;
  const estimatedCost = estimatedPricePerMinute ? durationMinutes * estimatedPricePerMinute : 0;

  console.group('🎤 Whisper API Request');
  console.log('Provider:', providerLabel);
  console.log('Model:', model);
  console.log('File size:', (fileSize / 1024).toFixed(2), 'KB');
  console.log('Audio duration:', audioDurationSeconds.toFixed(2), 'seconds (' + durationMinutes.toFixed(3) + ' minutes)');
  if (typeof requestLatencySeconds === 'number') {
    console.log('API latency:', requestLatencySeconds.toFixed(2), 'seconds');
  }
  console.log(
    'Estimated cost:',
    estimatedPricePerMinute ? '$' + estimatedCost.toFixed(6) : 'Not tracked for this provider'
  );
  console.log('Timestamp:', new Date().toISOString());
  console.groupEnd();

  // Сохраняем статистику в localStorage
  try {
    const parsed = JSON.parse(localStorage.getItem('whisper_stats') ?? '{}') as Partial<StoredApiUsageStats>;
    const entryKey = `${providerLabel}::${model}`;
    const breakdown =
      parsed.breakdown && typeof parsed.breakdown === 'object'
        ? { ...parsed.breakdown }
        : {};
    const currentEntry = breakdown[entryKey] ?? {
      providerLabel,
      model,
      totalRequests: 0,
      totalMinutes: 0,
      totalCost: 0,
    };
    const now = new Date().toISOString();

    const nextStats: StoredApiUsageStats = {
      totalRequests: Number(parsed.totalRequests ?? 0) + 1,
      totalMinutes: Number(parsed.totalMinutes ?? 0) + durationMinutes,
      totalCost: Number(parsed.totalCost ?? 0) + estimatedCost,
      lastUpdate: now,
      breakdown: {
        ...breakdown,
        [entryKey]: {
          providerLabel,
          model,
          totalRequests: Number(currentEntry.totalRequests ?? 0) + 1,
          totalMinutes: Number(currentEntry.totalMinutes ?? 0) + durationMinutes,
          totalCost: Number(currentEntry.totalCost ?? 0) + estimatedCost,
          lastUpdate: now,
        },
      },
    };

    localStorage.setItem('whisper_stats', JSON.stringify(nextStats));
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('api-usage-stats-updated'));
    }
    console.log(
      '📊 Total stats:',
      nextStats.totalRequests + ' requests, ' + nextStats.totalMinutes.toFixed(2) + ' min, $' + nextStats.totalCost.toFixed(4)
    );
  } catch (e) {
    // ignore
  }
}

export function useRecording() {
  const { dictationSoundEffects, muteMusicWhileDictating } = useAppPreferences();
  const [isRecording, setIsRecording] = useState(false);
  const [transcript, setTranscript] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [duration, setDuration] = useState(0);

  const audioCtxRef = useRef<AudioContext | null>(null);
  const processorRef = useRef<ScriptProcessorNode | null>(null);
  const sourceRef = useRef<MediaStreamAudioSourceNode | null>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const mediaRecorderRef = useRef<MediaRecorder | null>(null);
  const recordedChunksRef = useRef<BlobPart[]>([]);
  const recordedMimeTypeRef = useRef<string | null>(null);
  const duckingTimerRef = useRef<number | null>(null);
  const samplesRef = useRef<Float32Array[]>([]);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const isStartingRef = useRef(false);
  const isStoppingRef = useRef(false);
  const isRecordingRef = useRef(isRecording);
  const isLoadingRef = useRef(false);
  const lifecycleTokenRef = useRef(0);
  const dictationSoundEffectsRef = useRef(dictationSoundEffects);
  const muteMusicWhileDictatingRef = useRef(muteMusicWhileDictating);
  const pendingCompletedTranscriptRef = useRef<string | null>(null);

  const queueManager = getQueueManager();
  const [queueLength, setQueueLength] = useState(0);

  const clearPendingDuckingTimer = () => {
    if (duckingTimerRef.current !== null) {
      window.clearTimeout(duckingTimerRef.current);
      duckingTimerRef.current = null;
    }
  };

  isLoadingRef.current = isLoading;

  useEffect(() => {
    isRecordingRef.current = isRecording;
  }, [isRecording]);

  useEffect(() => {
    dictationSoundEffectsRef.current = dictationSoundEffects;
  }, [dictationSoundEffects]);

  useEffect(() => {
    muteMusicWhileDictatingRef.current = muteMusicWhileDictating;
  }, [muteMusicWhileDictating]);

  useEffect(() => {
    if (isRecording || isLoading) {
      return;
    }

    if (!pendingCompletedTranscriptRef.current) {
      return;
    }

    setTranscript(pendingCompletedTranscriptRef.current);
    pendingCompletedTranscriptRef.current = null;
  }, [isLoading, isRecording]);

  useEffect(() => () => {
    clearPendingDuckingTimer();
  }, []);

  // Подписываемся на изменения очереди
  useEffect(() => {
    const unsubscribe = queueManager.onChange((queue) => {
      setQueueLength(queue.items.filter((i) => i.status !== 'completed').length);
    });
    return unsubscribe;
  }, [queueManager]);

  // Обработка событий очереди
  useEffect(() => {
    const handleQueueItemCompleted = (e: Event) => {
      const event = e as CustomEvent<{
        id: string;
        transcript: string;
        resultId: string;
        durationSeconds: number;
        transcriptionMode: string;
        recognitionLanguage: string | null;
        targetApp: string | null;
      }>;

      const { transcript, resultId, durationSeconds, transcriptionMode, recognitionLanguage, targetApp } = event.detail;

      // Сохраняем в историю
      saveTranscriptRequest({
        transcript,
        durationSeconds,
        transcriptionMode: transcriptionMode as 'online' | 'offline',
        recognitionLanguage,
        targetApp,
        id: resultId,
      });

      // Вставляем каждый завершённый элемент в активное поле
      pasteIntoActiveInput(transcript).catch(console.error);

      pendingCompletedTranscriptRef.current = transcript;

      if (!isRecordingRef.current && !isLoadingRef.current) {
        setTranscript(transcript);
        pendingCompletedTranscriptRef.current = null;
      }
    };

    const handleQueueItemFailed = (e: Event) => {
      const event = e as CustomEvent<{ id: string; error: string }>;
      console.error('Queue item failed:', event.detail);
    };

    window.addEventListener('queue-item-completed', handleQueueItemCompleted as EventListener);
    window.addEventListener('queue-item-failed', handleQueueItemFailed as EventListener);

    return () => {
      window.removeEventListener('queue-item-completed', handleQueueItemCompleted as EventListener);
      window.removeEventListener('queue-item-failed', handleQueueItemFailed as EventListener);
    };
  }, [queueManager]);

  const pasteIntoActiveInput = useCallback(async (text: string) => {
    if (!text.trim() || text === SILENCE_MESSAGE) {
      return;
    }

    try {
      const autoSend = localStorage.getItem('auto_send') === 'true';
      await invoke('paste_text_to_active_window', { text, autoSend });
    } catch (err) {
      setError(getUiText().pasteError);
    }
  }, []);

  const transcribeAudio = async (file: Blob, fileName: string, recordingDurationSeconds: number) => {
    const offlineMode = localStorage.getItem('offline_mode') === 'true';

    // Если оффлайн-режим - используем локальную модель
    if (offlineMode) {
      await transcribeAudioOffline(file, recordingDurationSeconds);
      return;
    }

    const providerConfig = getSelectedSpeechProfileConfig();
    if (!providerConfig.apiKey) {
      setError(getUiText().apiKeyMissing);
      return;
    }

    if (providerConfig.id === 'openrouter' && !providerConfig.endpoint) {
      setError(getUiText().endpointMissing);
      return;
    }

    setIsLoading(true);
    setError(null);

    const startTime = Date.now();
    const fileSize = file.size;

    try {
      const recognitionLanguage = getRecognitionLanguage();
      const fileBuffer = await file.arrayBuffer();
      const data = await invoke<{
        text?: string;
        remainingRequests?: string | null;
        limitRequests?: string | null;
        resetRequests?: string | null;
        remainingTokens?: string | null;
      }>('transcribe_online_audio', {
        request: {
          endpoint: providerConfig.endpoint,
          apiKey: providerConfig.apiKey,
          model: providerConfig.model,
          fileName: fileName,
          language: recognitionLanguage,
          audioBytes: Array.from(new Uint8Array(fileBuffer)),
        },
      });

      if (
        data.remainingRequests !== undefined ||
        data.limitRequests !== undefined ||
        data.resetRequests ||
        data.remainingTokens !== undefined
      ) {
        setStoredSpeechRateLimitSnapshot({
          providerId: providerConfig.id,
          profileId: providerConfig.profileId,
          remainingRequests: data.remainingRequests ?? null,
          limitRequests: data.limitRequests ?? null,
          resetRequests: data.resetRequests ?? null,
          remainingTokens: data.remainingTokens ?? null,
          updatedAt: new Date().toISOString(),
        });
        window.dispatchEvent(new Event('speech-rate-limit-updated'));
      }

      let text = normalizeTranscriptText(data.text ?? '');

      // Логируем использование API
      const requestDuration = (Date.now() - startTime) / 1000;
      logApiUsage(
        fileSize,
        recordingDurationSeconds,
        providerConfig.label,
        providerConfig.model,
        providerConfig.estimatedPricePerMinute,
        requestDuration
      );

      // Валидация: убираем мусор и короткие бесполезные фразы
      const cleanedText = text.trim().toLowerCase();
      const uselessPhrases = [
        'thank you',
        'thanks',
        'thank you.',
        'thanks.',
        'thank',
        'ok',
        'okay',
        'yes',
        'no',
        'hello',
        'hi',
        'hey',
        'bye',
        'goodbye',
      ];

      const isEmpty = !cleanedText ||
                     cleanedText === '.' ||
                     cleanedText.match(/^[\s.]+$/) ||
                     cleanedText.length < 5 ||
                     uselessPhrases.includes(cleanedText);

      if (isEmpty) {
        text = getUiText().silence;
      }

      const finalText = isEmpty ? getUiText().silence : text;

      setTranscript(finalText);
      await syncTranscriptRequest(finalText, recordingDurationSeconds, 'online', recognitionLanguage, null);
      await pasteIntoActiveInput(finalText);

      // Отправляем в окно записи, если есть валидный текст
      if (finalText && finalText !== getUiText().silence) {
        emit('transcript-update', finalText).catch(() => {});
        emitTo('recording', 'transcript-update', finalText).catch(() => {});
      }
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);

      if (
        providerConfig.id === 'groq' &&
        message.includes('HTTP 403') &&
        message.toLowerCase().includes('access denied')
      ) {
        setError(
          getUiLanguage() === 'en'
            ? 'Groq blocked this request from your current network or IP. Disable VPN/proxy, try a different network, or switch to OpenAI / OpenRouter.'
            : 'Groq заблокировал этот запрос с вашей текущей сети или IP. Отключите VPN/прокси, попробуйте другую сеть или переключитесь на OpenAI / OpenRouter.'
        );
      } else {
        setError(getUiText().genericError + message);
      }
    } finally {
      setIsLoading(false);
    }
  };

  // Оффлайн транскрибация через локальную модель
  const transcribeAudioOfflineBytes = async (audioData: Uint8Array, recordingDurationSeconds: number) => {
    const selectedModel = localStorage.getItem('whisper_model');

    if (!selectedModel) {
      setError(getUiText().modelMissing);
      return;
    }

    setIsLoading(true);
    setError(null);

    try {
      console.log('🎤 Using offline model:', selectedModel);
      console.log('📁 Audio file size:', (audioData.byteLength / 1024).toFixed(2), 'KB');
      console.log('📁 Audio byte length:', audioData.byteLength);

      // Читаем настройку быстрого режима
      const fastMode = localStorage.getItem('whisper_fast_mode') === 'true';
      const recognitionLanguage = getRecognitionLanguage();

      // Вызываем Rust команду для транскрибации - теперь возвращает {text, id}
      const result = await invoke<{text: string, id: string}>('transcribe_offline', {
        audioData: Array.from(audioData),
        modelName: selectedModel,
        fastMode,
        recognitionLanguage,
      });

      const normalizedText = normalizeTranscriptText(result.text);

      // Валидация: убираем мусор и короткие бесполезные фразы
      const cleanedText = normalizedText.toLowerCase();
      const uselessPhrases = [
        'thank you',
        'thanks',
        'thank you.',
        'thanks.',
        'thank',
        'ok',
        'okay',
        'yes',
        'no',
        'hello',
        'hi',
        'hey',
        'bye',
        'goodbye',
      ];

      const isEmpty = !cleanedText ||
                     cleanedText === '.' ||
                     cleanedText.match(/^[\s.]+$/) ||
                     cleanedText.length < 5 ||
                     uselessPhrases.includes(cleanedText);

      const finalText = isEmpty ? getUiText().silence : normalizedText;

      setTranscript(finalText);
      await syncTranscriptRequest(finalText, recordingDurationSeconds, 'offline', recognitionLanguage, result.id);
      await pasteIntoActiveInput(finalText);

      // Отправляем в окно записи, если есть валидный текст
      if (finalText && finalText !== getUiText().silence) {
        emit('transcript-update', finalText).catch(() => {});
        emitTo('recording', 'transcript-update', finalText).catch(() => {});
      }
    } catch (err) {
      setError(getUiText().offlineError + (err instanceof Error ? err.message : String(err)));
    } finally {
      setIsLoading(false);
    }
  };

  const transcribeAudioOffline = async (file: Blob, recordingDurationSeconds: number) => {
    const arrayBuffer = await file.arrayBuffer();
    await transcribeAudioOfflineBytes(new Uint8Array(arrayBuffer), recordingDurationSeconds);
  };

  const startRecording = useCallback(async () => {
    // Guard: не запускаем повторно если уже идёт запись
    // (OS auto-repeat шлёт много Pressed событий пока клавиша зажата)
    // УБРАЛИ isLoadingRef.current - теперь можно начинать новую запись сразу после остановки
    if (audioCtxRef.current || isStartingRef.current || isStoppingRef.current) return;

    isStartingRef.current = true;
    const startToken = ++lifecycleTokenRef.current;
    setError(null);
    setTranscript(''); // Очищаем предыдущий результат

    // UI обновляем сразу для отклика
    setIsRecording(true);
    setDuration(0);

    console.log('🎤 useRecording: starting recording, emitting events');

    // Уведомляем все окна о старте записи
    emit('recording-state-changed', true).catch((e) => console.error('emit error:', e));
    emitTo('recording', 'recording-state-changed', true).catch((e) => console.error('emitTo recording error:', e));
    emit('transcript-update', '0:00').catch(() => {});
    emitTo('recording', 'transcript-update', '0:00').catch(() => {});

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });

      // Если за время ожидания старт был отменён, сразу освобождаем микрофон.
      if (startToken !== lifecycleTokenRef.current) {
        stream.getTracks().forEach((track) => track.stop());
        return;
      }

      if (dictationSoundEffectsRef.current) {
        void invoke('play_recording_feedback', { sound: 'start' }).catch(() => {});
      }

        streamRef.current = stream;
        recordedChunksRef.current = [];

        if (muteMusicWhileDictatingRef.current) {
          clearPendingDuckingTimer();
          duckingTimerRef.current = window.setTimeout(() => {
            duckingTimerRef.current = null;

            if (startToken !== lifecycleTokenRef.current || !streamRef.current || isStoppingRef.current) {
              return;
            }

            void invoke('begin_audio_ducking').catch((duckingError) => {
              console.error('Failed to lower system volume:', duckingError);
            });
          }, 140);
        }

      const compressedMimeType = getCompressedAudioMimeType();
      recordedMimeTypeRef.current = compressedMimeType;
      if (compressedMimeType) {
        const mediaRecorder = new MediaRecorder(stream, { mimeType: compressedMimeType });
        mediaRecorderRef.current = mediaRecorder;
        mediaRecorder.ondataavailable = (event) => {
          if (event.data.size > 0) {
            recordedChunksRef.current.push(event.data);
          }
        };
        mediaRecorder.start(250);
      } else {
        mediaRecorderRef.current = null;
      }

      const audioCtx = new AudioContext();
      audioCtxRef.current = audioCtx;

      const source = audioCtx.createMediaStreamSource(stream);
      sourceRef.current = source;

      // ScriptProcessorNode собирает сырые PCM-сэмплы
      // eslint-disable-next-line @typescript-eslint/no-deprecated
      const processor = audioCtx.createScriptProcessor(4096, 1, 1);
      processorRef.current = processor;
      samplesRef.current = [];

      processor.onaudioprocess = (e) => {
        const data = e.inputBuffer.getChannelData(0);
        samplesRef.current.push(new Float32Array(data));
      };

      source.connect(processor);
      processor.connect(audioCtx.destination);

      if (timerRef.current) {
        clearInterval(timerRef.current);
      }

      timerRef.current = setInterval(() => {
        setDuration((d) => {
          const newDuration = d + 1;
          // Отправляем время в окно записи в формате "0:05", "1:23"
          const minutes = Math.floor(newDuration / 60);
          const seconds = newDuration % 60;
          const timeStr = `${minutes}:${seconds.toString().padStart(2, '0')}`;
          emit('transcript-update', timeStr).catch(() => {});
          emitTo('recording', 'transcript-update', timeStr).catch(() => {});
          return newDuration;
        });
      }, 1000);

    } catch (err) {
      clearPendingDuckingTimer();
      setError(getUiText().micError);
      setIsRecording(false);
    } finally {
      isStartingRef.current = false;
    }
  }, []);

  const stopRecording = useCallback(async () => {
    if (isStoppingRef.current) {
      return;
    }
    if (!audioCtxRef.current && !streamRef.current && !mediaRecorderRef.current) {
      return;
    }

      isStoppingRef.current = true;
      clearPendingDuckingTimer();
    try {
      // Инвалидируем любой незавершённый старт, чтобы его async-хвост не создал новый таймер.
      lifecycleTokenRef.current += 1;
      isStartingRef.current = false;

      // 1. Собираем все PCM-чанки
      const chunks = samplesRef.current;
      const totalLen = chunks.reduce((acc, c) => acc + c.length, 0);
      const merged = new Float32Array(totalLen);
      let off = 0;
      for (const chunk of chunks) {
        merged.set(chunk, off);
        off += chunk.length;
      }

      const sampleRate = audioCtxRef.current?.sampleRate ?? 44100;
      const durationInSeconds = merged.length / sampleRate;
      const mediaRecorder = mediaRecorderRef.current;
      mediaRecorderRef.current = null;

      // Сразу останавливаем UI, чтобы кнопка отпускалась без лага даже если flush аудио займёт время.
      setIsRecording(false);
      if (timerRef.current) {
        clearInterval(timerRef.current);
        timerRef.current = null;
      }
      setDuration(0);
      console.log('🎤 useRecording: stopping recording, emitting events');
      // Уведомляем все окна об остановке записи
      emit('recording-state-changed', false).catch((e) => console.error('emit error:', e));
      emitTo('recording', 'recording-state-changed', false).catch((e) => console.error('emitTo recording error:', e));
      emit('transcript-update', '').catch(() => {});
      emitTo('recording', 'transcript-update', '').catch(() => {});

      if (dictationSoundEffectsRef.current) {
        void invoke('play_recording_feedback', { sound: 'stop' }).catch(() => {});
      }

      if (mediaRecorder && mediaRecorder.state !== 'inactive') {
        await new Promise<void>((resolve) => {
          mediaRecorder.onstop = () => resolve();
          mediaRecorder.stop();
        });
      }

      if (durationInSeconds < MIN_DURATION_SECONDS) {
        // Слишком короткая запись - просто очищаем и выходим
        processorRef.current?.disconnect();
        sourceRef.current?.disconnect();
        processorRef.current = null;
        sourceRef.current = null;

        await audioCtxRef.current?.close();
        audioCtxRef.current = null;

        streamRef.current?.getTracks().forEach((t) => t.stop());
        streamRef.current = null;
        recordedChunksRef.current = [];
        recordedMimeTypeRef.current = null;
        return;
      }

      // 2. Отключаем граф
      processorRef.current?.disconnect();
      sourceRef.current?.disconnect();
      processorRef.current = null;
      sourceRef.current = null;

      await audioCtxRef.current?.close();
      audioCtxRef.current = null;

      streamRef.current?.getTracks().forEach((t) => t.stop());
      streamRef.current = null;

      // Локально отсекаем тишину и короткий шум, чтобы не жечь платный Whisper.
      const signalAnalysis = analyzeSpeechSignal(merged, sampleRate);
      if (!signalAnalysis.hasSpeechLikeActivity) {
        console.info('🎤 Skipping Whisper request: no speech-like audio detected locally', signalAnalysis);
        markRecordingAsSilent(setTranscript, setError);
        await syncTranscriptRequest(
          getUiText().silence,
          durationInSeconds,
          localStorage.getItem('offline_mode') === 'true' ? 'offline' : 'online',
          getRecognitionLanguage(),
          null
        );
        recordedChunksRef.current = [];
        recordedMimeTypeRef.current = null;
        return;
      }

      if (merged.length > 0) {
        const offlineMode = localStorage.getItem('offline_mode') === 'true';
        const compressedMimeType = recordedMimeTypeRef.current;
        const compressedChunks = recordedChunksRef.current;
        recordedChunksRef.current = [];
        recordedMimeTypeRef.current = null;

        if (!offlineMode && compressedMimeType && compressedChunks.length > 0) {
          const extension = compressedMimeType.includes('ogg') ? 'ogg' : 'webm';
          const compressedAudio = new Blob(compressedChunks, { type: compressedMimeType });
          await transcribeAudio(compressedAudio, `audio.${extension}`, durationInSeconds);
          return;
        }

        const wav = encodeWAV(merged, sampleRate);
        if (offlineMode) {
          // Добавляем в очередь вместо прямого вызова транскрипции
          const audioData = new Uint8Array(wav);
          const recognitionLanguage = getRecognitionLanguage();

          getQueueManager().add({
            audioData,
            durationSeconds: Math.round(durationInSeconds),
            transcriptionMode: 'offline',
            recognitionLanguage,
            targetApp: await invoke<string | null>('get_active_window_info').catch(() => null),
          });
          return;
        }

        await transcribeAudio(new Blob([wav], { type: 'audio/wav' }), 'audio.wav', durationInSeconds);
      }
    } finally {
      void invoke('end_audio_ducking').catch((duckingError) => {
        console.error('Failed to restore system volume:', duckingError);
      });
      isStoppingRef.current = false;
    }
  }, []);

  const toggle = useCallback(() => {
    if (isRecording) {
      stopRecording();
    } else {
      startRecording();
    }
  }, [isRecording, startRecording, stopRecording]);

  return {
    isRecording,
    transcript,
    setTranscript,
    isLoading,
    error,
    duration,
    toggle,
    startRecording,
    stopRecording,
    queueLength,
  };
}
