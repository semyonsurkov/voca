import { useState } from "react";
import { DEFAULT_SETTINGS, type RecordingState } from "@voca/shared";
import "./App.css";

function App() {
  const [recording, setRecording] = useState<RecordingState>({
    isRecording: false,
    duration: 0
  });

  return (
    <div className="app">
      <button
        className="center-button"
        onClick={() => setRecording(prev => ({
          ...prev,
          isRecording: !prev.isRecording
        }))}
      >
        {recording.isRecording ? "Stop Recording" : "Start Recording"}
      </button>
      <p style={{ color: '#888', marginTop: '20px' }}>
        Hotkey: {DEFAULT_SETTINGS.globalHotkey}
      </p>
    </div>
  );
}

export default App;
