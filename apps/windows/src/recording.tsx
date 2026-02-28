import React, { useEffect, useState } from 'react';
import ReactDOM from 'react-dom/client';
import { RecordingOverlay } from './components/recording/RecordingOverlay';
import { listen } from '@tauri-apps/api/event';
import './styles/global.css';

function App() {
  const [transcript, setTranscript] = useState('');
  const [isRecording, setIsRecording] = useState(true);

  useEffect(() => {
    // Слушаем события транскрипции из главного окна
    const unlisten = listen<string>('transcript-update', (event) => {
      setTranscript(event.payload);
    });

    // Слушаем события старта/стопа записи
    const unlistenRecording = listen<boolean>('recording-state-changed', (event) => {
      setIsRecording(event.payload);
    });

    return () => {
      unlisten.then((fn) => fn());
      unlistenRecording.then((fn) => fn());
    };
  }, []);

  return (
    <RecordingOverlay
      isRecording={isRecording}
      transcript={transcript}
    />
  );
}

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
