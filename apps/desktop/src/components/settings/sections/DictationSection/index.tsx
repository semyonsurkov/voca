import { useState, useEffect } from 'react';
import { Mic } from 'lucide-react';
import { invoke } from '@tauri-apps/api/core';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { useHotkey } from '../../../../contexts/HotkeyContext';
import {
  createRecordingHotkeyConfig,
  formatHotkeyDisplay,
  isModifierHotkeyKey,
  normalizeHotkeyKeys,
  normalizeKeyboardEventKey,
} from '../../../../constants/hotkeys';
import styles from '../../styles.module.css';

export function DictationSection() {
  const { t } = useLanguage();
  const { recordingHotkey, setRecordingHotkey, resetRecordingHotkey } = useHotkey();
  const [autoSend, setAutoSend] = useState(() => localStorage.getItem('auto_send') === 'true');
  const [isCapturingHotkey, setIsCapturingHotkey] = useState(false);
  const [hotkeyCapturePreview, setHotkeyCapturePreview] = useState('');

  const handleAutoSendChange = (value: boolean) => {
    setAutoSend(value);
    localStorage.setItem('auto_send', value.toString());
  };

  const toggleHotkeyCapture = () => {
    if (isCapturingHotkey) {
      setHotkeyCapturePreview('');
      setIsCapturingHotkey(false);
      return;
    }
    setHotkeyCapturePreview('');
    setIsCapturingHotkey(true);
  };

  useEffect(() => {
    if (!isCapturingHotkey) {
      setHotkeyCapturePreview('');
    }
  }, [isCapturingHotkey, recordingHotkey.display]);

  useEffect(() => {
    void invoke('set_hotkey_capture_state', { enabled: isCapturingHotkey }).catch(() => {});

    return () => {
      if (!isCapturingHotkey) {
        return;
      }
      void invoke('set_hotkey_capture_state', { enabled: false }).catch(() => {});
    };
  }, [isCapturingHotkey]);

  useEffect(() => {
    if (!isCapturingHotkey) {
      return;
    }

    const activeKeys = new Set<string>();
    const capturedKeys = new Set<string>();
    let finished = false;

    const finishCapture = () => {
      if (finished) return;
      finished = true;
      const nextHotkey = createRecordingHotkeyConfig(capturedKeys);
      setRecordingHotkey(nextHotkey);
      setHotkeyCapturePreview(nextHotkey.display);
      setIsCapturingHotkey(false);
    };

    const cancelCapture = () => {
      if (finished) return;
      finished = true;
      setHotkeyCapturePreview('');
      setIsCapturingHotkey(false);
    };

    const handleKeyDown = (event: KeyboardEvent) => {
      const key = normalizeKeyboardEventKey(event.key);
      if (!key) return;

      event.preventDefault();
      event.stopPropagation();

      activeKeys.add(key);
      capturedKeys.add(key);

      const previewKeys = normalizeHotkeyKeys(capturedKeys);
      if (previewKeys.length > 0) {
        setHotkeyCapturePreview(formatHotkeyDisplay(previewKeys));
      }

      if (!isModifierHotkeyKey(key)) {
        finishCapture();
      }
    };

    const handleKeyUp = (event: KeyboardEvent) => {
      const key = normalizeKeyboardEventKey(event.key);
      if (!key) return;

      event.preventDefault();
      event.stopPropagation();
      activeKeys.delete(key);

      if (
        activeKeys.size === 0
        && capturedKeys.size > 0
        && [...capturedKeys].every((k) => isModifierHotkeyKey(k))
      ) {
        finishCapture();
      }
    };

    window.addEventListener('keydown', handleKeyDown, true);
    window.addEventListener('keyup', handleKeyUp, true);
    window.addEventListener('blur', cancelCapture);

    return () => {
      window.removeEventListener('keydown', handleKeyDown, true);
      window.removeEventListener('keyup', handleKeyUp, true);
      window.removeEventListener('blur', cancelCapture);
    };
  }, [isCapturingHotkey, setRecordingHotkey]);

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <Mic size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.dictation}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.dictation.autoSend}</div>
            <div className={styles.setting_desc}>{t.dictation.autoSendDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${autoSend ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => handleAutoSendChange(!autoSend)}
          >
            <div className={`${styles.toggle_knob}${autoSend ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>

        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.globalHotkey}</div>
            <div className={styles.setting_desc}>
              {isCapturingHotkey ? t.settings.globalHotkeyCaptureHint : t.settings.globalHotkeyDesc}
            </div>
          </div>
          <div className={styles.hotkey_control_group}>
            <button
              type="button"
              className={`${styles.hotkey_capture_button}${isCapturingHotkey ? ` ${styles.hotkey_capture_button_active}` : ''}`}
              onClick={toggleHotkeyCapture}
            >
              {isCapturingHotkey
                ? hotkeyCapturePreview || t.settings.pressNewHotkey
                : recordingHotkey.display}
            </button>
            <button
              type="button"
              className={styles.hotkey_reset_button}
              onClick={resetRecordingHotkey}
              disabled={isCapturingHotkey}
            >
              {t.settings.resetHotkey}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
