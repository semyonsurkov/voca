import { useState } from 'react';
import { Languages } from 'lucide-react';
import { useLanguage } from '../../../../contexts/LanguageContext';
import { type Language } from '../../../../i18n/translations';
import styles from '../../styles.module.css';

export function LanguageSection() {
  const { t, language, setLanguage } = useLanguage();
  const [recognitionLanguage, setRecognitionLanguage] = useState(
    () => localStorage.getItem('recognition_language') ?? 'auto'
  );

  const russianLabel = language === 'ru' ? 'Русский' : 'Russian';

  const handleLanguageChange = (newLang: Language) => {
    setLanguage(newLang);
  };

  return (
    <div className={styles.section}>
      <div className={styles.section_header}>
        <Languages size={18} className={styles.section_icon} />
        <span className={styles.section_title}>{t.settings.language}</span>
      </div>
      <div className={styles.section_content}>
        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.interfaceLanguage}</div>
            <div className={styles.setting_desc}>{t.settings.interfaceLanguageDesc}</div>
          </div>
          <div className={styles.button_group}>
            <button
              className={`${styles.segment_button}${language === 'ru' ? ` ${styles.segment_button_active}` : ''}`}
              onClick={() => handleLanguageChange('ru')}
            >
              {russianLabel}
            </button>
            <button
              className={`${styles.segment_button}${language === 'en' ? ` ${styles.segment_button_active}` : ''}`}
              onClick={() => handleLanguageChange('en')}
            >
              English
            </button>
          </div>
        </div>

        <div className={styles.setting_row}>
          <div className={styles.setting_label}>
            <div className={styles.setting_name}>{t.settings.recognitionLanguage}</div>
            <div className={styles.setting_desc}>{t.settings.recognitionLanguageDesc}</div>
          </div>
          <select
            className={styles.select}
            value={recognitionLanguage}
            onChange={(e) => {
              const nextLang = e.target.value;
              setRecognitionLanguage(nextLang);
              localStorage.setItem('recognition_language', nextLang);
            }}
          >
            <option value="auto">{t.settings.autoDetect}</option>
            <option value="ru">{russianLabel}</option>
            <option value="en">English</option>
            <option value="de">Deutsch</option>
            <option value="fr">Français</option>
            <option value="es">Español</option>
          </select>
        </div>
      </div>
    </div>
  );
}
