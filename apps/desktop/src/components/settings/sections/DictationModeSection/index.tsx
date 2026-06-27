import { useState } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { HardDrive, Cloud } from 'lucide-react';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { OnlineSettings } from './OnlineSettings';
import { OfflineSettings } from './OfflineSettings';
import styles from '../../styles.module.css';

export function DictationModeSection() {
  const { t, language } = useLanguage();
  const [offlineMode, setOfflineMode] = useState(() => localStorage.getItem('offline_mode') === 'true');

  const onlineLabel = language === 'ru' ? 'Онлайн' : 'Online';

  const handleOfflineModeChange = async (value: boolean) => {
    if (value) {
      try {
        const hasWhisper = await invoke<boolean>('check_whisper');
        if (!hasWhisper) {
          await invoke<string>('download_whisper');
        }
      } catch {
        // silent — whisper setup errors are non-blocking
      }
    }
    setOfflineMode(value);
    localStorage.setItem('offline_mode', value.toString());
  };

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <HardDrive size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.dictationMode}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.dictationMode}</div>
            <div className={styles.setting_desc}>{t.settings.dictationModeDesc}</div>
          </div>
          <div className={styles.button_group}>
            <button
              className={`${styles.segment_button}${!offlineMode ? ` ${styles.segment_button_active}` : ''}`}
              onClick={() => void handleOfflineModeChange(false)}
            >
              <span className={styles.segment_button_inner}>
                <Cloud size={14} />
                {onlineLabel}
              </span>
            </button>
            <button
              className={`${styles.segment_button}${offlineMode ? ` ${styles.segment_button_active}` : ''}`}
              onClick={() => void handleOfflineModeChange(true)}
            >
              <span className={styles.segment_button_inner}>
                <HardDrive size={14} />
                {t.settings.offlineMode}
              </span>
            </button>
          </div>
        </div>
        {!offlineMode ? <OnlineSettings /> : <OfflineSettings offlineMode={offlineMode} />}
      </div>
    </div>
  );
}
