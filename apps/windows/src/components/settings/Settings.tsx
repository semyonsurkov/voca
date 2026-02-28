import { useState } from 'react';
import { Languages, Mic, Keyboard, Palette, Moon, Sun, Key } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';
import { useTheme, type Theme } from '../../contexts/ThemeContext';
import { Language } from '../../i18n/translations';

export function Settings() {
  const { t, language, setLanguage } = useLanguage();
  const { theme, setTheme } = useTheme();
  const [recognitionLanguage, setRecognitionLanguage] = useState('ru');
  const [aiEnabled, setAiEnabled] = useState(true);
  const [apiKey, setApiKey] = useState(() => localStorage.getItem('openai_api_key') ?? '');
  const [apiKeySaved, setApiKeySaved] = useState(false);

  const handleSaveApiKey = () => {
    localStorage.setItem('openai_api_key', apiKey.trim());
    setApiKeySaved(true);
    setTimeout(() => setApiKeySaved(false), 2000);
  };

  const handleLanguageChange = (newLang: Language) => {
    setLanguage(newLang);
  };

  const handleThemeChange = (newTheme: Theme) => {
    setTheme(newTheme);
  };

  return (
    <div style={styles.container}>
      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Languages size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.language}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.interfaceLanguage}</div>
              <div style={styles.settingDesc}>{t.settings.interfaceLanguageDesc}</div>
            </div>
            <div style={styles.buttonGroup}>
              <button
                style={{
                  ...styles.segmentButton,
                  ...(language === 'ru' && styles.segmentButtonActive),
                }}
                onClick={() => handleLanguageChange('ru')}
              >
                Русский
              </button>
              <button
                style={{
                  ...styles.segmentButton,
                  ...(language === 'en' && styles.segmentButtonActive),
                }}
                onClick={() => handleLanguageChange('en')}
              >
                English
              </button>
            </div>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.recognitionLanguage}</div>
              <div style={styles.settingDesc}>{t.settings.recognitionLanguageDesc}</div>
            </div>
            <select
              style={styles.select}
              value={recognitionLanguage}
              onChange={(e) => setRecognitionLanguage(e.target.value)}
            >
              <option value="auto">{t.settings.autoDetect}</option>
              <option value="ru">Русский</option>
              <option value="en">English</option>
              <option value="de">Deutsch</option>
              <option value="fr">Français</option>
              <option value="es">Español</option>
            </select>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Palette size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.theme}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.theme}</div>
              <div style={styles.settingDesc}>Выберите тему оформления</div>
            </div>
            <div style={styles.themeButtonGroup}>
              <button
                style={{
                  ...styles.themeButton,
                  ...(theme === 'dark' && styles.themeButtonActive),
                }}
                onClick={() => handleThemeChange('dark')}
                title={t.settings.themeDark}
              >
                <Moon size={16} />
              </button>
              <button
                style={{
                  ...styles.themeButton,
                  ...(theme === 'light' && styles.themeButtonActive),
                }}
                onClick={() => handleThemeChange('light')}
                title={t.settings.themeLight}
              >
                <Sun size={16} />
              </button>
            </div>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Mic size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.dictation}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.aiCorrection}</div>
              <div style={styles.settingDesc}>{t.settings.aiCorrectionDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(aiEnabled && styles.toggleActive),
              }}
              onClick={() => setAiEnabled(!aiEnabled)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(aiEnabled && styles.toggleKnobActive),
              }} />
            </button>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.globalHotkey}</div>
              <div style={styles.settingDesc}>{t.settings.globalHotkeyDesc}</div>
            </div>
            <kbd style={styles.kbd}>Alt + Space</kbd>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Keyboard size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.hotkeys}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.hotkeyList}>
            <div style={styles.hotkeyItem}>
              <span style={styles.hotkeyAction}>{t.settings.startStopRecording}</span>
              <kbd style={styles.kbd}>Alt + Space</kbd>
            </div>
            <div style={styles.hotkeyItem}>
              <span style={styles.hotkeyAction}>{t.settings.undoLast}</span>
              <kbd style={styles.kbd}>Ctrl + Z</kbd>
            </div>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Key size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>OpenAI API</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>API ключ</div>
              <div style={styles.settingDesc}>Используется для транскрибации через Whisper</div>
            </div>
          </div>
          <div style={apiStyles.inputRow}>
            <input
              type="password"
              placeholder="sk-..."
              value={apiKey}
              onChange={(e) => setApiKey(e.target.value)}
              style={apiStyles.input}
              onKeyDown={(e) => e.key === 'Enter' && handleSaveApiKey()}
            />
            <button
              style={{
                ...apiStyles.saveBtn,
                ...(apiKeySaved && apiStyles.saveBtnSaved),
              }}
              onClick={handleSaveApiKey}
            >
              {apiKeySaved ? '✓ Сохранено' : 'Сохранить'}
            </button>
          </div>
          <div style={apiStyles.hint}>
            Получить ключ можно на{' '}
            <span style={apiStyles.link}>platform.openai.com/api-keys</span>
          </div>
        </div>
      </div>
    </div>
  );
}

const styles = {
  container: {
    padding: '24px',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '24px',
  } as const,

  section: {
    background: 'var(--surface2)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    overflow: 'hidden',
  } as const,

  sectionHeader: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    padding: '16px 18px',
    borderBottom: '1px solid var(--border)',
    fontSize: '14px',
    fontWeight: 500,
  } as const,

  sectionIcon: {
    color: 'var(--accent)',
  } as const,

  sectionTitle: {
    fontSize: '14px',
    fontWeight: 500,
  } as const,

  sectionContent: {
    padding: '16px 18px',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '16px',
  } as const,

  settingRow: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
  } as const,

  settingLabel: {
    flex: 1,
  } as const,

  settingName: {
    fontSize: '13px',
    fontWeight: 500,
    marginBottom: '4px',
  } as const,

  settingDesc: {
    fontSize: '12px',
    color: 'var(--muted)',
  } as const,

  buttonGroup: {
    display: 'flex',
    gap: '4px',
    background: 'var(--surface)',
    padding: '4px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
  } as const,

  segmentButton: {
    padding: '8px 14px',
    background: 'transparent',
    border: 'none',
    borderRadius: '6px',
    fontSize: '13px',
    color: 'var(--muted)',
    cursor: 'pointer',
    transition: 'all 0.15s',
    fontFamily: 'inherit',
  } as const,

  segmentButtonActive: {
    background: 'var(--accent)',
    color: 'white',
  } as const,

  themeButtonGroup: {
    display: 'flex',
    gap: '4px',
    background: 'var(--surface)',
    padding: '4px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
  } as const,

  themeButton: {
    width: '40px',
    height: '36px',
    background: 'transparent',
    border: 'none',
    borderRadius: '6px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    color: 'var(--muted)',
    cursor: 'pointer',
    transition: 'all 0.15s',
  } as const,

  themeButtonActive: {
    background: 'var(--accent)',
    color: 'white',
  } as const,

  select: {
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
    borderRadius: '7px',
    padding: '8px 12px',
    fontSize: '13px',
    color: 'var(--text)',
    fontFamily: 'inherit',
    cursor: 'pointer',
    minWidth: '180px',
  } as const,

  toggle: {
    width: '44px',
    height: '24px',
    background: 'var(--surface)',
    border: '2px solid var(--border2)',
    borderRadius: '12px',
    position: 'relative' as const,
    cursor: 'pointer',
    transition: 'all 0.2s ease',
    flexShrink: 0,
  } as const,

  toggleActive: {
    background: 'var(--accent)',
    borderColor: 'var(--accent)',
  } as const,

  toggleKnob: {
    width: '18px',
    height: '18px',
    background: 'var(--muted)',
    borderRadius: '50%',
    position: 'absolute' as const,
    top: '1px',
    left: '1px',
    transition: 'all 0.2s ease',
  } as const,

  toggleKnobActive: {
    left: '23px',
    background: 'white',
  } as const,

  kbd: {
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
    borderRadius: '6px',
    padding: '6px 12px',
    fontSize: '12px',
    color: 'var(--muted)',
    fontFamily: 'inherit',
    whiteSpace: 'nowrap' as const,
  } as const,

  hotkeyList: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '12px',
  } as const,

  hotkeyItem: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    fontSize: '13px',
  } as const,

  hotkeyAction: {
    color: 'var(--text)',
  } as const,
};

const apiStyles = {
  inputRow: {
    display: 'flex',
    gap: '8px',
  } as const,

  input: {
    flex: 1,
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
    borderRadius: '7px',
    padding: '8px 12px',
    fontSize: '13px',
    color: 'var(--text)',
    fontFamily: 'inherit',
    outline: 'none',
  } as const,

  saveBtn: {
    padding: '8px 16px',
    borderRadius: '7px',
    fontSize: '13px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    border: 'none',
    background: 'var(--accent)',
    color: 'white',
    transition: 'all 0.15s',
    flexShrink: 0,
  } as const,

  saveBtnSaved: {
    background: '#22c55e',
  } as const,

  hint: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  link: {
    color: 'var(--accent)',
  } as const,
};
