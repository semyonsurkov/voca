/**
 * Transcription Queue Types
 *
 * Simple in-memory queue for audio recordings awaiting transcription.
 */

export type QueueItemStatus = 'queued' | 'transcribing' | 'completed' | 'failed';

export interface QueuedTranscription {
  id: string;
  audioData: Uint8Array;
  durationSeconds: number;
  createdAt: number;
  status: QueueItemStatus;
  errorMessage?: string;
  transcriptionMode: 'online' | 'offline';
  recognitionLanguage: string | null;
  targetApp: string | null;
  transcript?: string;
  resultId?: string;
}

export interface TranscriptionQueue {
  items: QueuedTranscription[];
  isProcessing: boolean;
}

export interface TranscriptionResult {
  text: string;
  id: string;
}
