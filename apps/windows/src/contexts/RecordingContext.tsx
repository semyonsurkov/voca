import { createContext, useContext, type ReactNode } from 'react';
import { useRecording } from '../hooks/useRecording';

type RecordingContextType = ReturnType<typeof useRecording>;

const RecordingContext = createContext<RecordingContextType | null>(null);

export function RecordingProvider({ children }: { children: ReactNode }) {
  const recording = useRecording();
  return <RecordingContext.Provider value={recording}>{children}</RecordingContext.Provider>;
}

export function useRecordingContext() {
  const ctx = useContext(RecordingContext);
  if (!ctx) throw new Error('useRecordingContext must be used within RecordingProvider');
  return ctx;
}
