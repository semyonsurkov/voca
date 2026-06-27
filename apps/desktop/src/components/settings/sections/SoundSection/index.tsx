import { Volume2 } from 'lucide-react';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { useAppPreferences } from '../../../../contexts/AppPreferencesContext';
import styles from '../../styles.module.css';

export function SoundSection() {
  const { t } = useLanguage();
  const {
    dictationSoundEffects,
    muteMusicWhileDictating,
    setDictationSoundEffects,
    setMuteMusicWhileDictating,
  } = useAppPreferences();

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <Volume2 size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.sound}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.dictationSoundEffects}</div>
            <div className={styles.setting_desc}>{t.settings.dictationSoundEffectsDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${dictationSoundEffects ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => setDictationSoundEffects(!dictationSoundEffects)}
          >
            <div className={`${styles.toggle_knob}${dictationSoundEffects ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>

        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.muteMusicWhileDictating}</div>
            <div className={styles.setting_desc}>{t.settings.muteMusicWhileDictatingDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${muteMusicWhileDictating ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => setMuteMusicWhileDictating(!muteMusicWhileDictating)}
          >
            <div className={`${styles.toggle_knob}${muteMusicWhileDictating ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>
      </div>
    </div>
  );
}
