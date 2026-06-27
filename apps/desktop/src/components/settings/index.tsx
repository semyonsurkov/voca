import { LanguageSection } from './sections/LanguageSection';
import { ThemeSection } from './sections/ThemeSection';
import { DictationSection } from './sections/DictationSection';
import { AppSection } from './sections/AppSection';
import { SoundSection } from './sections/SoundSection';
import { DictationModeSection } from './sections/DictationModeSection';
import styles from './styles.module.css';

export function Settings() {
  return (
    <div className={styles.container}>
      <LanguageSection />
      <ThemeSection />
      <DictationSection />
      <AppSection />
      <SoundSection />
      <DictationModeSection />
    </div>
  );
}
