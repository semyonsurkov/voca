import { createContext, useContext, useCallback, useEffect, useState, type ReactNode } from 'react';
import { getQueueManager } from '../lib/queueManager';
import type { QueuedTranscription, TranscriptionQueue } from '../lib/transcriptionQueue';

type QueueContextType = {
  queue: TranscriptionQueue;
  queueLength: number;
  addToQueue: (item: Omit<QueuedTranscription, 'id' | 'createdAt' | 'status'>) => string;
  clearCompleted: () => void;
  clearAll: () => void;
};

const QueueContext = createContext<QueueContextType | null>(null);

export function QueueProvider({ children }: { children: ReactNode }) {
  const queueManager = getQueueManager();
  const [queue, setQueue] = useState<TranscriptionQueue>(queueManager.getQueue());

  useEffect(() => {
    const unsubscribe = queueManager.onChange((newQueue) => {
      setQueue(newQueue);
    });

    return unsubscribe;
  }, [queueManager]);

  const addToQueue = useCallback((item: Omit<QueuedTranscription, 'id' | 'createdAt' | 'status'>) => {
    return queueManager.add(item);
  }, [queueManager]);

  const clearCompleted = useCallback(() => {
    queueManager.clearCompleted();
  }, [queueManager]);

  const clearAll = useCallback(() => {
    queueManager.clearAll();
  }, [queueManager]);

  const queueLength = queue.items.filter((i) => i.status !== 'completed').length;

  return (
    <QueueContext.Provider
      value={{ queue, queueLength, addToQueue, clearCompleted, clearAll }}
    >
      {children}
    </QueueContext.Provider>
  );
}

export function useQueue() {
  const ctx = useContext(QueueContext);
  if (!ctx) throw new Error('useQueue must be used within QueueProvider');
  return ctx;
}
