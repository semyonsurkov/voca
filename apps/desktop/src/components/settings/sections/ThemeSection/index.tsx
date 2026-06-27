import { Moon, Sun, Palette } from 'lucide-react';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { useTheme, type Theme } from '../../../../contexts/ThemeContext';
import styles from '../../styles.module.css';

export function ThemeSection() {
  const { t } = useLanguage();
  const { theme, setTheme } = useTheme();

  const handleThemeChange = (newTheme: Theme) => {
    setTheme(newTheme);
  };

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <Palette size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.theme}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.theme}</div>
            <div className={styles.setting_desc}>{t.settings.themeSystem}</div>
          </div>
          <div className={styles.theme_button_group}>
            <button
              className={`${styles.theme_button}${theme === 'dark' ? ` ${styles.theme_button_active}` : ''}`}
              onClick={() => handleThemeChange('dark')}
              title={t.settings.themeDark}
            >
              <Moon size={16} />
            </button>
            <button
              className={`${styles.theme_button}${theme === 'light' ? ` ${styles.theme_button_active}` : ''}`}
              onClick={() => handleThemeChange('light')}
              title={t.settings.themeLight}
            >
              <Sun size={16} />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
