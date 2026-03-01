/**
 * Transcription Queue Manager
 *
 * Simple in-memory queue manager for transcriptions.
 * Audio is kept in memory (not persisted) - queue is lost on app close.
 */

import {
  QueuedTranscription,
  TranscriptionQueue,
  QueueItemStatus,
  TranscriptionResult,
} from './transcriptionQueue';

type ChangeCallback = (queue: TranscriptionQueue) => void;

class TranscriptionQueueManager {
  private queue: QueuedTranscription[] = [];
  private isProcessing = false;
  private changeCallbacks: Set<ChangeCallback> = new Set();

  private static instance: TranscriptionQueueManager | null = null;

  private constructor() {
    // No persistence - in-memory only
  }

  static getInstance(): TranscriptionQueueManager {
    if (!TranscriptionQueueManager.instance) {
      TranscriptionQueueManager.instance = new TranscriptionQueueManager();
    }
    return TranscriptionQueueManager.instance;
  }

  /**
   * Add a new item to the queue
   */
  add(item: Omit<QueuedTranscription, 'id' | 'createdAt' | 'status'>): string {
    const id = crypto.randomUUID();
    const createdAt = Date.now();

    const newItem: QueuedTranscription = {
      ...item,
      id,
      createdAt,
      status: 'queued',
    };

    this.queue.push(newItem);
    this.notifyChange();

    // Auto-start processing if not already running
    if (!this.isProcessing) {
      this.processNext().catch((err) => {
        console.error('Queue processing error:', err);
      });
    }

    return id;
  }

  /**
   * Get current queue state
   */
  getQueue(): TranscriptionQueue {
    return {
      items: [...this.queue],
      isProcessing: this.isProcessing,
    };
  }

  /**
   * Get number of pending items (excluding completed)
   */
  getQueueLength(): number {
    return this.queue.filter((item) => item.status !== 'completed').length;
  }

  /**
   * Get all items
   */
  getAllItems(): QueuedTranscription[] {
    return [...this.queue];
  }

  /**
   * Check if currently processing an item
   */
  isCurrentlyProcessing(): boolean {
    return this.isProcessing;
  }

  /**
   * Get currently processing item
   */
  getCurrentItem(): QueuedTranscription | null {
    return this.queue.find((item) => item.status === 'transcribing') || null;
  }

  /**
   * Update item status
   */
  updateItemStatus(
    id: string,
    status: QueueItemStatus,
    result?: TranscriptionResult,
    errorMessage?: string
  ): void {
    const item = this.queue.find((i) => i.id === id);
    if (!item) return;

    item.status = status;

    if (result) {
      item.transcript = result.text;
      item.resultId = result.id;
    }

    if (errorMessage) {
      item.errorMessage = errorMessage;
    }

    this.notifyChange();
  }

  /**
   * Process next queued item
   */
  async processNext(): Promise<void> {
    // Already processing
    if (this.isProcessing) {
      return;
    }

    // Find next queued item
    const nextItem = this.queue.find((item) => item.status === 'queued');
    if (!nextItem) {
      // Nothing to process
      return;
    }

    this.isProcessing = true;
    nextItem.status = 'transcribing';
    this.notifyChange();

    try {
      // Import invoke dynamically
      const { invoke } = await import('@tauri-apps/api/core');

      const audioDataArray = Array.from(nextItem.audioData);

      // Call transcription
      const result = await invoke<{ text: string; id: string }>('transcribe_offline', {
        audioData: audioDataArray,
        modelName: localStorage.getItem('whisper_model') || 'tiny',
        fastMode: localStorage.getItem('whisper_fast_mode') !== 'false',
        recognitionLanguage: nextItem.recognitionLanguage || undefined,
      });

      // Update item status BEFORE emitting event
      nextItem.status = 'completed';
      nextItem.transcript = result.text;
      nextItem.resultId = result.id;

      // Notify subscribers of status change
      this.notifyChange();

      // Emit completion event AFTER status is updated
      window.dispatchEvent(new CustomEvent('queue-item-completed', {
        detail: {
          id: nextItem.id,
          transcript: result.text,
          resultId: result.id,
          durationSeconds: nextItem.durationSeconds,
          transcriptionMode: nextItem.transcriptionMode,
          recognitionLanguage: nextItem.recognitionLanguage,
          targetApp: nextItem.targetApp,
        },
      }));

    } catch (error) {
      console.error('Transcription failed:', error);
      nextItem.status = 'failed';
      nextItem.errorMessage = error instanceof Error ? error.message : String(error);

      // Notify subscribers of status change
      this.notifyChange();

      window.dispatchEvent(new CustomEvent('queue-item-failed', {
        detail: { id: nextItem.id, error: nextItem.errorMessage },
      }));
    } finally {
      this.isProcessing = false;

      // Process next item
      this.processNext().catch(console.error);
    }
  }

  /**
   * Clear completed items from queue
   */
  clearCompleted(): void {
    this.queue = this.queue.filter((item) => item.status !== 'completed');
    this.notifyChange();
  }

  /**
   * Clear all items from queue
   */
  clearAll(): void {
    // Can't clear while processing
    if (this.isProcessing) {
      return;
    }
    this.queue = [];
    this.notifyChange();
  }

  /**
   * Subscribe to queue changes
   */
  onChange(callback: ChangeCallback): () => void {
    this.changeCallbacks.add(callback);

    // Immediately call with current state
    callback(this.getQueue());

    return () => {
      this.changeCallbacks.delete(callback);
    };
  }

  /**
   * Notify all subscribers of change
   */
  private notifyChange(): void {
    const state = this.getQueue();
    this.changeCallbacks.forEach((callback) => {
      try {
        callback(state);
      } catch (err) {
        console.error('Queue change callback error:', err);
      }
    });
  }
}

// Export singleton getter
export function getQueueManager(): TranscriptionQueueManager {
  return TranscriptionQueueManager.getInstance();
}

// Export class for testing
export { TranscriptionQueueManager };
