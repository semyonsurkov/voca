import { useState, useRef, useCallback } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { emit } from '@tauri-apps/api/event';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { playStartSound, playStopSound } from '../utils/soundEffects';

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

const SILENCE_MESSAGE = "Voca не обнаружил слов в диктовке, поэтому это распознавание пусто.";
const SILENCE_RMS_THRESHOLD = 0.01;
const SILENCE_PEAK_THRESHOLD = 0.05;
const MIN_DURATION_SECONDS = 0.5;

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

function isSilentRecording(samples: Float32Array): boolean {
  if (samples.length === 0) {
    return true;
  }

  let sumSquares = 0;
  let peak = 0;

  for (let i = 0; i < samples.length; i++) {
    const abs = Math.abs(samples[i]);
    sumSquares += abs * abs;
    if (abs > peak) {
      peak = abs;
    }
  }

  const rms = Math.sqrt(sumSquares / samples.length);
  return rms < SILENCE_RMS_THRESHOLD && peak < SILENCE_PEAK_THRESHOLD;
}

// ---------------------------------------------------------------------------

export function useRecording() {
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
  const samplesRef = useRef<Float32Array[]>([]);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const isStartingRef = useRef(false);
  const isStoppingRef = useRef(false);
  const lifecycleTokenRef = useRef(0);

  const pasteIntoActiveInput = useCallback(async (text: string) => {
    if (!text.trim() || text === SILENCE_MESSAGE) {
      return;
    }

    try {
      await invoke('paste_text_to_active_window', { text });
    } catch (err) {
      setError('Не удалось вставить текст в активное поле');
    }
  }, []);

  const transcribeAudio = async (file: Blob, fileName: string) => {
    const apiKey = localStorage.getItem('openai_api_key');
    if (!apiKey) {
      setError('OpenAI API ключ не задан — добавьте в Настройках');
      return;
    }

    setIsLoading(true);
    setError(null);

    try {
      const formData = new FormData();
      formData.append('file', file, fileName);
      formData.append('model', 'whisper-1');

      const response = await fetch('https://api.openai.com/v1/audio/transcriptions', {
        method: 'POST',
        headers: { Authorization: `Bearer ${apiKey}` },
        body: formData,
      });

      if (!response.ok) {
        const err = await response.json().catch(() => ({}));
        throw new Error(err?.error?.message ?? `HTTP ${response.status}`);
      }

      const data = await response.json();
      let text = data.text ?? '';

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
        text = SILENCE_MESSAGE;
      }

      setTranscript(text);
      await pasteIntoActiveInput(text);

      // Отправляем в окно записи, если есть валидный текст
      if (text) {
        emit('transcript-update', text).catch(() => {});
      }
    } catch (err) {
      setError('Ошибка: ' + (err instanceof Error ? err.message : String(err)));
    } finally {
      setIsLoading(false);
    }
  };

  const startRecording = useCallback(async () => {
    // Guard: не запускаем повторно если уже идёт запись
    // (OS auto-repeat шлёт много Pressed событий пока клавиша зажата)
    if (audioCtxRef.current || isStartingRef.current || isStoppingRef.current) return;

    isStartingRef.current = true;
    const startToken = ++lifecycleTokenRef.current;
    setError(null);

    // Мгновенный отклик - звук и UI обновляем сразу
    playStartSound();
    setIsRecording(true);
    setDuration(0);

    // Уведомляем окно записи о старте сразу
    emit('recording-state-changed', true).catch(() => {});
    emit('transcript-update', '0:00').catch(() => {});

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });

      // Если за время ожидания старт был отменён, сразу освобождаем микрофон.
      if (startToken !== lifecycleTokenRef.current) {
        stream.getTracks().forEach((track) => track.stop());
        return;
      }

      streamRef.current = stream;
      recordedChunksRef.current = [];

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
          return newDuration;
        });
      }, 1000);

    } catch (err) {
      setError('Не удалось получить доступ к микрофону');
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
      emit('recording-state-changed', false).catch(() => {});
      emit('transcript-update', '').catch(() => {});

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

      // Играем приятный звук окончания
      playStopSound();

      // 4. Кодируем WAV и отправляем
      if (isSilentRecording(merged)) {
        setTranscript(SILENCE_MESSAGE);
        setError(null);
        recordedChunksRef.current = [];
        recordedMimeTypeRef.current = null;
        return;
      }

      if (merged.length > 0) {
        const compressedMimeType = recordedMimeTypeRef.current;
        const compressedChunks = recordedChunksRef.current;
        recordedChunksRef.current = [];
        recordedMimeTypeRef.current = null;

        if (compressedMimeType && compressedChunks.length > 0) {
          const extension = compressedMimeType.includes('ogg') ? 'ogg' : 'webm';
          const compressedAudio = new Blob(compressedChunks, { type: compressedMimeType });
          await transcribeAudio(compressedAudio, `audio.${extension}`);
          return;
        }

        const wav = encodeWAV(merged, sampleRate);
        await transcribeAudio(new Blob([wav], { type: 'audio/wav' }), 'audio.wav');
      }
    } finally {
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
  };
}
