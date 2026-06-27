import { useState, useMemo, useEffect } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { HardDrive, Download, TrendingUp, Mic } from 'lucide-react';
import { useLanguage } from '../../../../../contexts/LanguageContext';
import { type Language } from '../../../../../i18n/translations';
import sharedStyles from '../../../styles.module.css';
import styles from './styles.module.css';

interface AvailableModel {
  name: string;
  id: string;
  size_bytes: number;
  size_formatted: string;
  download_url: string;
}

interface Repository {
  id: string;
  name: string;
  description: string;
}

interface OfflineSettingsProps {
  offlineMode: boolean;
}

function getModelSpeed(modelId: string, language: Language): string {
  const tinyModels = ['tiny', 'tiny-q5_0', 'tiny-q8_0'];
  const baseModels = ['base', 'base-q5_0', 'base-q8_0'];
  const smallModels = ['small', 'small-q5_0', 'small-q8_0'];
  const mediumModels = ['medium', 'medium-q5_0', 'medium-q8_0', 'large-v1', 'large-v2', 'large-v3'];
  const largeModels = ['large-v3-turbo', 'large-v3-turbo-q5_0', 'large-v3-turbo-q8_0'];

  if (tinyModels.some((m) => modelId.includes(m))) return language === 'en' ? '⚡ Very fast model' : '⚡ Очень быстрая модель';
  if (baseModels.some((m) => modelId.includes(m))) return language === 'en' ? '⚡ Fast model' : '⚡ Быстрая модель';
  if (smallModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Balanced model' : 'Сбалансированная модель';
  if (mediumModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Accurate model' : 'Точная модель';
  if (largeModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Maximum speed model' : 'Максимально быстрая модель';
  return language === 'en' ? 'Balanced model' : 'Сбалансированная модель';
}

function getModelAccuracy(modelId: string, language: Language): string {
  const tinyModels = ['tiny', 'tiny-q5_0', 'tiny-q8_0'];
  const baseModels = ['base', 'base-q5_0', 'base-q8_0'];
  const smallModels = ['small', 'small-q5_0', 'small-q8_0'];
  const mediumModels = ['medium', 'medium-q5_0', 'medium-q8_0'];
  const v1Models = ['large-v1'];
  const v2Models = ['large-v2'];
  const v3Models = ['large-v3', 'large-v3-turbo', 'large-v3-turbo-q5_0', 'large-v3-turbo-q8_0'];

  if (tinyModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Low accuracy' : 'Низкая точность';
  if (baseModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Basic accuracy' : 'Базовая точность';
  if (smallModels.some((m) => modelId.includes(m))) return language === 'en' ? 'Good accuracy' : 'Хорошая точность';
  if (mediumModels.some((m) => modelId.includes(m))) return language === 'en' ? 'High accuracy' : 'Высокая точность';
  if (v1Models.some((m) => modelId.includes(m))) return language === 'en' ? 'High accuracy' : 'Высокая точность';
  if (v2Models.some((m) => modelId.includes(m))) return language === 'en' ? 'Very high accuracy' : 'Очень высокая точность';
  if (v3Models.some((m) => modelId.includes(m))) return language === 'en' ? 'Maximum accuracy' : 'Максимальная точность';
  return language === 'en' ? 'Good accuracy' : 'Хорошая точность';
}

function getModelSupport(modelId: string, language: Language): string {
  if (modelId.includes('.en')) {
    return language === 'ru' ? 'Только английский' : 'English only';
  }
  return language === 'ru' ? 'Мультиязычный' : 'Multilingual';
}

const modelDescriptions: Record<string, { ru: string; en: string }> = {
  tiny: {
    ru: 'Для коротких команд и моментального отклика. Лучше всего, когда важнее скорость, чем идеальная пунктуация.',
    en: 'Best for short commands and instant feedback. Use it when speed matters more than perfect punctuation.',
  },
  base: {
    ru: 'Универсальный стартовый вариант: заметно точнее Tiny, но всё ещё быстрый на обычном ноутбуке.',
    en: 'A practical default: clearly more accurate than Tiny while staying fast on a typical laptop.',
  },
  'base-q8_0': {
    ru: 'Рекомендуемый компромисс: база с более плотной квантовкой, обычно даёт хорошую точность без тяжёлого размера.',
    en: 'A recommended compromise: base with denser quantization that usually keeps good accuracy without a heavy model size.',
  },
  small: {
    ru: 'Хороший баланс для обычной диктовки. Лучше распознаёт длинные фразы и реже крошит текст.',
    en: 'A strong balance for regular dictation. Handles longer phrases better and breaks the text less often.',
  },
  medium: {
    ru: 'Для длинных заметок и сложной речи. Медленнее, но заметно стабильнее по качеству.',
    en: 'Better for long notes and more complex speech. Slower, but noticeably more stable in quality.',
  },
  'large-v3-turbo': {
    ru: 'Почти максимум качества без полного large-v3. Подходит, если готовы ждать ради лучшего результата.',
    en: 'Near-top quality without the full large-v3 cost. Use it when you can trade speed for better results.',
  },
};

const modelNames: Record<string, { ru: string; en: string }> = {
  tiny: { ru: 'Tiny', en: 'Tiny' },
  base: { ru: 'Base', en: 'Base' },
  'base-q8_0': { ru: 'Base Q8', en: 'Base Q8' },
  small: { ru: 'Small', en: 'Small' },
  medium: { ru: 'Medium', en: 'Medium' },
  'large-v3-turbo': { ru: 'Large V3 Turbo', en: 'Large V3 Turbo' },
};

const RECOMMENDED_MODEL_IDS = ['tiny', 'base', 'base-q8_0', 'small'] as const;

function isRecommendedModel(modelId: string): boolean {
  return (RECOMMENDED_MODEL_IDS as readonly string[]).includes(modelId);
}

export function OfflineSettings({ offlineMode }: OfflineSettingsProps) {
  const { t, language } = useLanguage();
  const [fastMode, setFastMode] = useState(() => localStorage.getItem('whisper_fast_mode') === 'true');
  const [selectedModel, setSelectedModel] = useState<string | null>(
    () => localStorage.getItem('whisper_model') ?? null
  );
  const [downloadingModel, setDownloadingModel] = useState<string | null>(null);
  const [downloadProgress, setDownloadProgress] = useState(0);
  const [downloadedModels, setDownloadedModels] = useState<Set<string>>(
    () => new Set(JSON.parse(localStorage.getItem('downloaded_models') ?? '[]') as string[])
  );
  const [availableModels, setAvailableModels] = useState<AvailableModel[]>([]);
  const [repositories, setRepositories] = useState<Repository[]>([]);
  const [selectedRepository, setSelectedRepository] = useState<string>(
    () => localStorage.getItem('selected_repository') ?? 'ggerganov/whisper.cpp'
  );

  const uiText = language === 'ru'
    ? {
        modelRepository: 'Репозиторий моделей',
        modelRepositoryDesc: 'Источник для скачивания моделей',
        recommendedModels: 'Рекомендуемые',
        allModels: 'Все остальные',
        loadingModels: 'Загрузка моделей...',
        downloadError: 'Ошибка скачивания',
      }
    : {
        modelRepository: 'Model repository',
        modelRepositoryDesc: 'Source used to download models',
        recommendedModels: 'Recommended',
        allModels: 'All other models',
        loadingModels: 'Loading models...',
        downloadError: 'Download error',
      };

  const settingsText = language === 'ru'
    ? { download: 'Скачать', select: 'Выбрать', selected: 'Выбрана' }
    : { download: 'Download', select: 'Select', selected: 'Selected' };

  const getRepositoryDisplayName = (repoId: string, fallbackName: string) => {
    const labels: Record<string, { ru: string; en: string }> = {
      'ggerganov/whisper.cpp': { ru: 'whisper.cpp (официальный)', en: 'whisper.cpp (official)' },
      'Mykovchenkov/Whisper-For-Everyone': { ru: 'Whisper For Everyone', en: 'Whisper For Everyone' },
    };
    return labels[repoId]?.[language] ?? fallbackName;
  };

  // Auto-select first model when offline mode is enabled and no model is selected
  useEffect(() => {
    if (!offlineMode || selectedModel || downloadedModels.size === 0) return;
    const firstModel = [...downloadedModels][0];
    setSelectedModel(firstModel);
    localStorage.setItem('whisper_model', firstModel);
  }, [offlineMode, selectedModel, downloadedModels]);

  // Load downloaded models and repositories on mount
  useEffect(() => {
    const loadDownloadedModels = async () => {
      try {
        const downloaded = await invoke<string[]>('get_downloaded_models');
        setDownloadedModels(new Set(downloaded));
        localStorage.setItem('downloaded_models', JSON.stringify(downloaded));
      } catch {
        const stored = JSON.parse(localStorage.getItem('downloaded_models') ?? '[]') as string[];
        setDownloadedModels(new Set(stored));
      }
    };

    const loadRepositories = async () => {
      try {
        const repos = await invoke<Repository[]>('get_available_repositories');
        setRepositories(repos);
      } catch {
        /* silent */
      }
    };

    const loadAvailableModels = async (repo: string) => {
      try {
        const models = await invoke<AvailableModel[]>('get_available_models', { repoId: repo });
        setAvailableModels(models);
      } catch {
        /* silent */
      }
    };

    loadDownloadedModels();
    loadRepositories().then(() => loadAvailableModels(selectedRepository));
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Reload models when repository changes
  useEffect(() => {
    const loadModelsForRepo = async () => {
      try {
        const models = await invoke<AvailableModel[]>('get_available_models', { repoId: selectedRepository });
        setAvailableModels(models);
      } catch {
        /* silent */
      }
    };
    loadModelsForRepo();
  }, [selectedRepository]);

  // Listen to download progress events
  useEffect(() => {
    const unlisten = listen<number>('model-download-progress', (event) => {
      setDownloadProgress(Math.round(event.payload));
    });
    return () => {
      unlisten.then((fn) => fn());
    };
  }, []);

  const handleDownloadModel = async (modelKey: string) => {
    const availableModel = availableModels.find((m) => m.id === modelKey);
    const downloadUrl = availableModel?.download_url
      ?? `https://huggingface.co/${selectedRepository}/resolve/main/ggml-${modelKey}.bin`;

    setDownloadingModel(modelKey);
    setDownloadProgress(0);

    try {
      await invoke('download_model', {
        modelName: modelKey,
        url: downloadUrl,
        expectedSize: availableModel?.size_bytes ?? null,
      });

      setDownloadProgress(100);

      const downloaded = await invoke<string[]>('get_downloaded_models');
      setDownloadedModels(new Set(downloaded));
      localStorage.setItem('downloaded_models', JSON.stringify(downloaded));

      setSelectedModel(modelKey);
      localStorage.setItem('whisper_model', modelKey);
    } catch (error) {
      alert(`${uiText.downloadError}: ${error instanceof Error ? error.message : String(error)}`);
    } finally {
      setDownloadingModel(null);
      setDownloadProgress(0);
    }
  };

  const handleDeleteModel = async (modelKey: string) => {
    try {
      await invoke('delete_model', { modelName: modelKey });

      const downloaded = await invoke<string[]>('get_downloaded_models');
      setDownloadedModels(new Set(downloaded));
      localStorage.setItem('downloaded_models', JSON.stringify(downloaded));

      if (selectedModel === modelKey) {
        setSelectedModel(null);
        localStorage.removeItem('whisper_model');
      }
    } catch {
      /* silent */
    }
  };

  const sortedModels = useMemo(
    () => [...availableModels].sort((a, b) => a.size_bytes - b.size_bytes),
    [availableModels]
  );

  const recommendedModels = useMemo(
    () => sortedModels.filter((model) => isRecommendedModel(model.id)),
    [sortedModels]
  );

  const otherModels = useMemo(
    () => sortedModels.filter((model) => !isRecommendedModel(model.id)),
    [sortedModels]
  );

  const renderModelCard = (model: AvailableModel) => {
    const modelId = model.id;
    const isDownloaded = downloadedModels.has(modelId);
    const isSelected = selectedModel === modelId;
    const isDownloading = downloadingModel === modelId;

    const speedLabel = getModelSpeed(modelId, language);
    const accuracyLabel = getModelAccuracy(modelId, language);
    const supportLabel = getModelSupport(modelId, language);
    const desc =
      modelDescriptions[modelId]?.[language] || `${supportLabel} • ${speedLabel} • ${accuracyLabel}`;
    const displayName = modelNames[modelId]?.[language] || model.name;

    return (
      <div
        key={modelId}
        className={`${styles.model_card}${isSelected ? ` ${styles.model_card_selected}` : ''}`}
      >
        <HardDrive size={18} className={styles.model_icon} />
        <div className={styles.model_info}>
          <div className={styles.model_name_row}>
            <div className={styles.model_name}>{displayName}</div>
            {isSelected && <span className={styles.active_badge}>{settingsText.selected}</span>}
          </div>
          <div className={styles.model_meta}>{desc}</div>
          <div className={styles.model_specs}>
            <span className={styles.model_chip}>{model.size_formatted}</span>
            <span className={styles.model_chip}>{supportLabel}</span>
            <span className={styles.model_chip}>{speedLabel}</span>
            <span className={styles.model_chip}>{accuracyLabel}</span>
          </div>
        </div>
        <div className={styles.model_actions}>
          {isDownloading ? (
            <span className={styles.download_percent}>{downloadProgress}%</span>
          ) : isDownloaded ? (
            <>
              {!isSelected && (
                <button
                  className={styles.select_btn}
                  onClick={() => {
                    setSelectedModel(modelId);
                    localStorage.setItem('whisper_model', modelId);
                  }}
                >
                  {settingsText.select}
                </button>
              )}
              <button
                className={styles.icon_btn}
                onClick={() => handleDeleteModel(modelId)}
                title={t.history.delete}
              >
                ✕
              </button>
            </>
          ) : (
            <button
              className={styles.download_btn}
              onClick={() => handleDownloadModel(modelId)}
              disabled={!!downloadingModel}
            >
              <Download size={14} />
              {settingsText.download}
            </button>
          )}
        </div>
      </div>
    );
  };

  return (
    <>
      <div className={sharedStyles.setting_row}>
        <div className={sharedStyles.setting_label}>
          <div className={sharedStyles.setting_name}>{t.settings.fastMode}</div>
          <div className={sharedStyles.setting_desc}>
            {fastMode ? t.settings.fastModeFastDesc : t.settings.fastModeAccurateDesc}
          </div>
        </div>
        <div className={sharedStyles.button_group}>
          <button
            className={`${sharedStyles.segment_button}${fastMode ? ` ${sharedStyles.segment_button_active}` : ''}`}
            onClick={() => {
              setFastMode(true);
              localStorage.setItem('whisper_fast_mode', 'true');
            }}
          >
            <span className={sharedStyles.segment_button_inner}>
              <TrendingUp size={14} />
              {t.settings.fastModeFast}
            </span>
          </button>
          <button
            className={`${sharedStyles.segment_button}${!fastMode ? ` ${sharedStyles.segment_button_active}` : ''}`}
            onClick={() => {
              setFastMode(false);
              localStorage.setItem('whisper_fast_mode', 'false');
            }}
          >
            <span className={sharedStyles.segment_button_inner}>
              <Mic size={14} />
              {t.settings.fastModeAccurate}
            </span>
          </button>
        </div>
      </div>

      {repositories.length > 1 && (
        <div className={sharedStyles.setting_row}>
          <div className={sharedStyles.setting_label}>
            <div className={sharedStyles.setting_name}>{uiText.modelRepository}</div>
            <div className={sharedStyles.setting_desc}>{uiText.modelRepositoryDesc}</div>
          </div>
          <select
            className={sharedStyles.select}
            value={selectedRepository}
            onChange={(e) => {
              const repo = e.target.value;
              setSelectedRepository(repo);
              localStorage.setItem('selected_repository', repo);
              invoke<AvailableModel[]>('get_available_models', { repoId: repo })
                .then(setAvailableModels)
                .catch(() => {});
            }}
          >
            {repositories.map((repo) => (
              <option key={repo.id} value={repo.id}>
                {getRepositoryDisplayName(repo.id, repo.name)}
              </option>
            ))}
          </select>
        </div>
      )}

      <div className={sharedStyles.setting_row}>
        <div className={sharedStyles.setting_label}>
          <div className={sharedStyles.setting_name}>{t.settings.model}</div>
          <div className={sharedStyles.setting_desc}>{t.settings.modelDesc}</div>
        </div>
      </div>

      <div>
        {availableModels.length > 0 ? (
          <>
            {recommendedModels.length > 0 && (
              <div className={styles.model_group}>
                <div className={styles.group_name}>{uiText.recommendedModels}</div>
                <div className={styles.model_grid}>
                  {recommendedModels.map((model) => renderModelCard(model))}
                </div>
              </div>
            )}
            {otherModels.length > 0 && (
              <div className={styles.model_group}>
                {recommendedModels.length > 0 && (
                  <div className={styles.group_name}>{uiText.allModels}</div>
                )}
                <div className={styles.model_grid}>
                  {otherModels.map((model) => renderModelCard(model))}
                </div>
              </div>
            )}
          </>
        ) : (
          <div className={styles.loading_text}>{uiText.loadingModels}</div>
        )}
      </div>
    </>
  );
}
