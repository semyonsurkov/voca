import { useState } from 'react';
import { Languages, Mic, Keyboard, Bell, Palette } from 'lucide-react';

export function Settings() {
  const [language, setLanguage] = useState('ru');
  const [aiEnabled, setAiEnabled] = useState(true);

  return (
    <div style={styles.container}>
      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Languages size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>Язык</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>Язык распознавания</div>
              <div style={styles.settingDesc}>Выберите язык для транскрипции</div>
            </div>
            <select
              style={styles.select}
              value={language}
              onChange={(e) => setLanguage(e.target.value)}
            >
              <option value="auto">Автоопределение</option>
              <option value="ru">🇷🇺 Русский</option>
              <option value="en">🇬🇧 English</option>
              <option value="de">🇩🇪 Deutsch</option>
              <option value="fr">🇫🇷 Français</option>
              <option value="es">🇪🇸 Español</option>
            </select>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Mic size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>Диктовка</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>AI-коррекция</div>
              <div style={styles.settingDesc}>Удалять слова-паразиты и улучшать текст</div>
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
              <div style={styles.settingName}>Глобальная горячая клавиша</div>
              <div style={styles.settingDesc}>Для записи в любом приложении</div>
            </div>
            <kbd style={styles.kbd}>Alt + Space</kbd>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Keyboard size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>Горячие клавиши</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.hotkeyList}>
            <div style={styles.hotkeyItem}>
              <span style={styles.hotkeyAction}>Начать/остановить запись</span>
              <kbd style={styles.kbd}>Alt + Space</kbd>
            </div>
            <div style={styles.hotkeyItem}>
              <span style={styles.hotkeyAction}>Отменить последнюю транскрипцию</span>
              <kbd style={styles.kbd}>Ctrl + Z</kbd>
            </div>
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
