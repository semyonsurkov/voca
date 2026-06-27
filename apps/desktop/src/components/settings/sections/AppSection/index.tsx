import { Cloud } from 'lucide-react';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { useAppPreferences } from '../../../../contexts/AppPreferencesContext';
import styles from '../../styles.module.css';

export function AppSection() {
  const { t } = useLanguage();
  const {
    launchAtLogin,
    showFlowBarAlways,
    showAppInTaskbar,
    setLaunchAtLogin,
    setShowFlowBarAlways,
    setShowAppInTaskbar,
  } = useAppPreferences();

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <Cloud size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.appSettings}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.launchAtLogin}</div>
            <div className={styles.setting_desc}>{t.settings.launchAtLoginDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${launchAtLogin ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => void setLaunchAtLogin(!launchAtLogin)}
          >
            <div className={`${styles.toggle_knob}${launchAtLogin ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>

        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.showFlowBarAlways}</div>
            <div className={styles.setting_desc}>{t.settings.showFlowBarAlwaysDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${showFlowBarAlways ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => setShowFlowBarAlways(!showFlowBarAlways)}
          >
            <div className={`${styles.toggle_knob}${showFlowBarAlways ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>

        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.showAppInTaskbar}</div>
            <div className={styles.setting_desc}>{t.settings.showAppInTaskbarDesc}</div>
          </div>
          <button
            className={`${styles.toggle}${showAppInTaskbar ? ` ${styles.toggle_active}` : ''}`}
            onClick={() => setShowAppInTaskbar(!showAppInTaskbar)}
          >
            <div className={`${styles.toggle_knob}${showAppInTaskbar ? ` ${styles.toggle_knob_active}` : ''}`} />
          </button>
        </div>
      </div>
    </div>
  );
}
