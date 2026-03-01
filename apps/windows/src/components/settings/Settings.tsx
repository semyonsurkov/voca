import { useState, useMemo, useEffect } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { openUrl } from '@tauri-apps/plugin-opener';
import { Languages, Mic, Palette, Moon, Sun, TrendingUp, HardDrive, Download, Cloud, Volume2 } from 'lucide-react';
import { SiAnthropic, SiGooglegemini, SiOpenai } from 'react-icons/si';
import { useLanguage } from '../../contexts/LanguageContext';
import { useHotkey } from '../../contexts/HotkeyContext';
import { useAppPreferences } from '../../contexts/AppPreferencesContext';
import { useTheme, type Theme } from '../../contexts/ThemeContext';
import { Language } from '../../i18n/translations';
import {
  AI_PROVIDERS,
  type AIProviderId,
  type AIProviderDefinition,
  getCompatibleSpeechEndpoint,
  getCompatibleSpeechModel,
  getSpeechProfileOptions,
  getStoredProviderKeys,
  getStoredSpeechRateLimitSnapshot,
  getStoredSpeechProfile,
  setCompatibleSpeechEndpoint as persistCompatibleSpeechEndpoint,
  setCompatibleSpeechModel as persistCompatibleSpeechModel,
  setStoredProviderKey,
  setStoredSpeechProfile as persistStoredSpeechProfile,
  type SpeechRateLimitSnapshot,
  type SpeechProfileId,
} from '../../lib/aiProviders';
import {
  createRecordingHotkeyConfig,
  formatHotkeyDisplay,
  isModifierHotkeyKey,
  normalizeHotkeyKeys,
  normalizeKeyboardEventKey,
} from '../../constants/hotkeys';

interface ApiUsageEntry {
  providerLabel: string;
  model: string;
  totalRequests: number;
  totalMinutes: number;
  totalCost: number;
  lastUpdate?: string;
}

interface ApiUsageStats {
  totalRequests: number;
  totalMinutes: number;
  totalCost: number;
  lastUpdate?: string;
  breakdown: Record<string, ApiUsageEntry>;
}

// Helper functions to determine model characteristics
function getModelSpeed(modelId: string, language: Language): string {
  // Smaller models are faster
  const tinyModels = ['tiny', 'tiny-q5_0', 'tiny-q8_0'];
  const baseModels = ['base', 'base-q5_0', 'base-q8_0'];
  const smallModels = ['small', 'small-q5_0', 'small-q8_0'];
  const mediumModels = ['medium', 'medium-q5_0', 'medium-q8_0', 'large-v1', 'large-v2', 'large-v3'];
  const largeModels = ['large-v3-turbo', 'large-v3-turbo-q5_0', 'large-v3-turbo-q8_0'];

  if (tinyModels.some(m => modelId.includes(m))) return language === 'en' ? '⚡ Very fast model' : '⚡ Очень быстрая модель';
  if (baseModels.some(m => modelId.includes(m))) return language === 'en' ? '⚡ Fast model' : '⚡ Быстрая модель';
  if (smallModels.some(m => modelId.includes(m))) return language === 'en' ? 'Balanced model' : 'Сбалансированная модель';
  if (mediumModels.some(m => modelId.includes(m))) return language === 'en' ? 'Accurate model' : 'Точная модель';
  if (largeModels.some(m => modelId.includes(m))) return language === 'en' ? 'Maximum speed model' : 'Максимально быстрая модель';
  return language === 'en' ? 'Balanced model' : 'Сбалансированная модель';
}

function getModelAccuracy(modelId: string, language: Language): string {
  // Larger models are more accurate
  const tinyModels = ['tiny', 'tiny-q5_0', 'tiny-q8_0'];
  const baseModels = ['base', 'base-q5_0', 'base-q8_0'];
  const smallModels = ['small', 'small-q5_0', 'small-q8_0'];
  const mediumModels = ['medium', 'medium-q5_0', 'medium-q8_0'];
  const v1Models = ['large-v1'];
  const v2Models = ['large-v2'];
  const v3Models = ['large-v3', 'large-v3-turbo', 'large-v3-turbo-q5_0', 'large-v3-turbo-q8_0'];

  if (tinyModels.some(m => modelId.includes(m))) return language === 'en' ? 'Low accuracy' : 'Низкая точность';
  if (baseModels.some(m => modelId.includes(m))) return language === 'en' ? 'Basic accuracy' : 'Базовая точность';
  if (smallModels.some(m => modelId.includes(m))) return language === 'en' ? 'Good accuracy' : 'Хорошая точность';
  if (mediumModels.some(m => modelId.includes(m))) return language === 'en' ? 'High accuracy' : 'Высокая точность';
  if (v1Models.some(m => modelId.includes(m))) return language === 'en' ? 'High accuracy' : 'Высокая точность';
  if (v2Models.some(m => modelId.includes(m))) return language === 'en' ? 'Very high accuracy' : 'Очень высокая точность';
  if (v3Models.some(m => modelId.includes(m))) return language === 'en' ? 'Maximum accuracy' : 'Максимальная точность';
  return language === 'en' ? 'Good accuracy' : 'Хорошая точность';
}

function getModelSupport(modelId: string, language: Language): string {
  // English-only models end with .en (we filter them out, but just in case)
  if (modelId.includes('.en')) {
    return language === 'ru' ? 'Только английский' : 'English only';
  }
  return language === 'ru' ? 'Мультиязычный' : 'Multilingual';
}

export function Settings() {
  const { t, language, setLanguage } = useLanguage();
  const { recordingHotkey, setRecordingHotkey, resetRecordingHotkey } = useHotkey();
  const {
    launchAtLogin,
    showFlowBarAlways,
    showAppInTaskbar,
    dictationSoundEffects,
    muteMusicWhileDictating,
    setLaunchAtLogin,
    setShowFlowBarAlways,
    setShowAppInTaskbar,
    setDictationSoundEffects,
    setMuteMusicWhileDictating,
  } = useAppPreferences();
  const { theme, setTheme } = useTheme();
  const [recognitionLanguage, setRecognitionLanguage] = useState(
    () => localStorage.getItem('recognition_language') ?? 'auto'
  );
  const [autoSend, setAutoSend] = useState(() => localStorage.getItem('auto_send') === 'true');
  const [providerKeys, setProviderKeys] = useState(() => getStoredProviderKeys());
  const [storedProviderKeysSnapshot, setStoredProviderKeysSnapshot] = useState(() => getStoredProviderKeys());
  const [savedProviderId, setSavedProviderId] = useState<AIProviderId | null>(null);
  const [selectedSpeechProfile, setSelectedSpeechProfile] = useState<SpeechProfileId>(() => getStoredSpeechProfile());
  const [speechRateLimitSnapshot, setSpeechRateLimitSnapshot] = useState<SpeechRateLimitSnapshot | null>(
    () => getStoredSpeechRateLimitSnapshot()
  );
  const [compatibleSpeechEndpoint, setCompatibleSpeechEndpoint] = useState(() => getCompatibleSpeechEndpoint());
  const [compatibleSpeechModel, setCompatibleSpeechModel] = useState(() => getCompatibleSpeechModel());
  const [statsUpdate, setStatsUpdate] = useState(0);
  const [isCapturingHotkey, setIsCapturingHotkey] = useState(false);
  const [hotkeyCapturePreview, setHotkeyCapturePreview] = useState('');

  // Оффлайн режим состояния
  const [offlineMode, setOfflineMode] = useState(() => localStorage.getItem('offline_mode') === 'true');
  const [fastMode, setFastMode] = useState(() => localStorage.getItem('whisper_fast_mode') === 'true');
  const [selectedModel, setSelectedModel] = useState<string | null>(
    () => localStorage.getItem('whisper_model') ?? null
  );
  const [downloadingModel, setDownloadingModel] = useState<string | null>(null);
  const [downloadProgress, setDownloadProgress] = useState(0);
  const [downloadedModels, setDownloadedModels] = useState<Set<string>>(
    () => new Set(JSON.parse(localStorage.getItem('downloaded_models') ?? '[]'))
  );

  // Динамический список моделей с HuggingFace
  const [availableModels, setAvailableModels] = useState<Array<{
    name: string;
    id: string;
    size_bytes: number;
    size_formatted: string;
    download_url: string;
  }>>([]);

  // Доступные репозитории моделей
  const [repositories, setRepositories] = useState<Array<{
    id: string;
    name: string;
    description: string;
  }>>([]);

  // Выбранный репозиторий
  const [selectedRepository, setSelectedRepository] = useState<string>(
    () => localStorage.getItem('selected_repository') ?? 'ggerganov/whisper.cpp'
  );

  // Загружаем список скачанных моделей из Rust при старте
  useEffect(() => {
    const loadDownloadedModels = async () => {
      try {
        const downloaded = await invoke<string[]>('get_downloaded_models');
        setDownloadedModels(new Set(downloaded));
        localStorage.setItem('downloaded_models', JSON.stringify(downloaded));
      } catch (error) {
        console.error('Failed to load downloaded models:', error);
        // Если Rust недоступен, используем localStorage
        const stored = JSON.parse(localStorage.getItem('downloaded_models') ?? '[]');
        setDownloadedModels(new Set(stored));
      }
    };

    // Загружаем список доступных репозиториев
    const loadRepositories = async () => {
      try {
        const repos = await invoke<Array<{
          id: string;
          name: string;
          description: string;
        }>>('get_available_repositories');
        setRepositories(repos);
      } catch (error) {
        console.error('Failed to load repositories:', error);
      }
    };

    // Загружаем список доступных моделей с HuggingFace
    const loadAvailableModels = async (repo: string) => {
      try {
        const models = await invoke<Array<{
          name: string;
          id: string;
          size_bytes: number;
          size_formatted: string;
          download_url: string;
        }>>('get_available_models', { repoId: repo });
        console.log('Available models:', models);
        setAvailableModels(models);
      } catch (error) {
        console.error('Failed to load available models:', error);
      }
    };

    loadDownloadedModels();
    loadRepositories().then(() => {
      // Загрузим модели после загрузки списка репозиториев
      loadAvailableModels(selectedRepository);
    });
  }, []); // Empty dependency array - only run on mount

  // Загружаем модели при смене репозитория
  useEffect(() => {
    const loadModelsForRepo = async () => {
      try {
        const models = await invoke<Array<{
          name: string;
          id: string;
          size_bytes: number;
          size_formatted: string;
          download_url: string;
        }>>('get_available_models', { repoId: selectedRepository });
        console.log(`Models for ${selectedRepository}:`, models);
        setAvailableModels(models);
      } catch (error) {
        console.error('Failed to load models for repo:', error);
      }
    };

    loadModelsForRepo();
  }, [selectedRepository]);

  // Слушаем события прогресса скачивания
  useEffect(() => {
    const unlisten = listen<number>('model-download-progress', (event) => {
      setDownloadProgress(Math.round(event.payload));
    });

    return () => {
      unlisten.then((fn) => fn());
    };
  }, []);

  // Загружаем статистику использования online API
  const apiUsageStats = useMemo(() => {
    try {
      const stats = JSON.parse(localStorage.getItem('whisper_stats') ?? '{}') as Partial<ApiUsageStats>;
      const breakdown =
        stats.breakdown && typeof stats.breakdown === 'object'
          ? Object.fromEntries(
              Object.entries(stats.breakdown).map(([key, value]) => {
                const entry = value as Partial<ApiUsageEntry>;
                return [
                  key,
                  {
                    providerLabel: entry.providerLabel ?? 'Unknown',
                    model: entry.model ?? 'unknown',
                    totalRequests: Number(entry.totalRequests ?? 0),
                    totalMinutes: Number(entry.totalMinutes ?? 0),
                    totalCost: Number(entry.totalCost ?? 0),
                    lastUpdate: entry.lastUpdate,
                  } satisfies ApiUsageEntry,
                ];
              })
            )
          : {};

      return {
        totalRequests: Number(stats.totalRequests ?? 0),
        totalMinutes: Number(stats.totalMinutes ?? 0),
        totalCost: Number(stats.totalCost ?? 0),
        lastUpdate: stats.lastUpdate,
        breakdown,
      } satisfies ApiUsageStats;
    } catch {
      return { totalRequests: 0, totalMinutes: 0, totalCost: 0, breakdown: {} } satisfies ApiUsageStats;
    }
  }, [savedProviderId, statsUpdate]); // Пересчитываем когда сохраняется ключ или обновляется статистика

  const apiUsageEntries = useMemo(
    () =>
      Object.values(apiUsageStats.breakdown).sort((a, b) => {
        if ((b.lastUpdate ?? '') !== (a.lastUpdate ?? '')) {
          return (b.lastUpdate ?? '').localeCompare(a.lastUpdate ?? '');
        }
        return b.totalRequests - a.totalRequests;
      }),
    [apiUsageStats]
  );

  // Функция для сброса статистики
  const resetStats = () => {
    localStorage.removeItem('whisper_stats');
    setStatsUpdate(prev => prev + 1);
  };

  const settingsText = language === 'ru'
    ? {
        download: 'Скачать',
        select: 'Выбрать',
        selected: 'Выбрана',
      }
    : {
        download: 'Download',
        select: 'Select',
        selected: 'Selected',
      };

  const uiText = language === 'ru'
    ? {
        russian: 'Русский',
        apiProviders: 'AI-провайдеры',
        apiProvidersDesc: 'Храните ключи разных AI-сервисов и выбирайте, через кого работает онлайн-режим',
        providerKey: 'API ключ',
        providerKeyDesc: 'Можно хранить сразу несколько ключей и переключаться без повторного ввода',
        speechProvider: 'Онлайн-модель',
        speechProviderDesc: 'Один список для выбора и сервиса, и конкретной нейронки. В списке остаются только варианты, для которых уже сохранён ключ. Groq whisper-large-v3-turbo — рекомендуемый вариант для быстрого онлайн-режима.',
        recommendedModels: 'Рекомендуемые',
        allModels: 'Все остальные',
        rateLimitTitle: 'Rate-limit заголовки API',
        rateLimitRemaining: 'x-ratelimit-remaining-requests',
        rateLimitMax: 'x-ratelimit-limit-requests',
        rateLimitReset: 'x-ratelimit-reset-requests',
        rateLimitTokens: 'x-ratelimit-remaining-tokens',
        rateLimitUpdated: 'Обновлено',
        rateLimitUnavailable: 'Провайдер не прислал rate-limit заголовки в последнем успешном ответе.',
        compatibleEndpoint: 'Совместимый endpoint',
        compatibleEndpointDesc: 'Нужен для OpenRouter и любого OpenAI-совместимого gateway',
        compatibleModel: 'Модель совместимого провайдера',
        compatibleModelDesc: 'Если провайдер ждёт другое имя модели — задайте его здесь',
        save: 'Сохранить',
        saved: '✓ Сохранено',
        noChanges: 'Без изменений',
        providerDashboard: 'Открыть кабинет',
        usageStats: 'Статистика использования API',
        usageBreakdown: 'Разбивка по провайдерам и моделям',
        requests: 'запросов',
        minutes: 'минут',
        spent: 'потрачено',
        pricingNote: 'Считаем все online-запросы и минуты по всем API. Стоимость отображается только там, где для провайдера известен тариф.',
        resetStats: 'Сбросить статистику',
        online: 'Онлайн',
        modelRepository: 'Репозиторий моделей',
        modelRepositoryDesc: 'Источник для скачивания моделей',
        loadingModels: 'Загрузка моделей...',
        downloadError: 'Ошибка скачивания',
      }
    : {
        russian: 'Russian',
        apiProviders: 'AI providers',
        apiProvidersDesc: 'Keep multiple AI keys in one place and choose which provider powers online mode',
        providerKey: 'API key',
        providerKeyDesc: 'Store multiple keys at once and switch providers without re-entering them',
        speechProvider: 'Online model',
        speechProviderDesc: 'A single list for both the service and the exact model. The list automatically narrows down to providers with saved keys. Groq whisper-large-v3-turbo is the recommended fast online option.',
        recommendedModels: 'Recommended',
        allModels: 'All other models',
        rateLimitTitle: 'API rate-limit headers',
        rateLimitRemaining: 'x-ratelimit-remaining-requests',
        rateLimitMax: 'x-ratelimit-limit-requests',
        rateLimitReset: 'x-ratelimit-reset-requests',
        rateLimitTokens: 'x-ratelimit-remaining-tokens',
        rateLimitUpdated: 'Updated',
        rateLimitUnavailable: 'The provider did not return rate-limit headers in the last successful response.',
        compatibleEndpoint: 'Compatible endpoint',
        compatibleEndpointDesc: 'Required for OpenRouter and any OpenAI-compatible gateway',
        compatibleModel: 'Compatible provider model',
        compatibleModelDesc: 'Use this when the gateway expects a custom model name',
        save: 'Save',
        saved: '✓ Saved',
        noChanges: 'No changes',
        providerDashboard: 'Open dashboard',
        usageStats: 'API usage statistics',
        usageBreakdown: 'Provider and model breakdown',
        requests: 'requests',
        minutes: 'minutes',
        spent: 'spent',
        pricingNote: 'All online API requests and minutes are counted. Cost is shown only for providers with a known price.',
        resetStats: 'Reset statistics',
        online: 'Online',
        modelRepository: 'Model repository',
        modelRepositoryDesc: 'Source used to download models',
        loadingModels: 'Loading models...',
        downloadError: 'Download error',
      };

  const getRepositoryDisplayName = (repoId: string, fallbackName: string) => {
    const labels: Record<string, { ru: string; en: string }> = {
      'ggerganov/whisper.cpp': {
        ru: 'whisper.cpp (официальный)',
        en: 'whisper.cpp (official)',
      },
      'Mykovchenkov/Whisper-For-Everyone': {
        ru: 'Whisper For Everyone',
        en: 'Whisper For Everyone',
      },
    };

    return labels[repoId]?.[language] ?? fallbackName;
  };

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

  // Обработчики оффлайн режима
  const handleOfflineModeChange = async (value: boolean) => {
    if (value) {
      // Проверяем наличие whisper.exe перед включением оффлайн-режима
      try {
        const hasWhisper = await invoke<boolean>('check_whisper');
        if (!hasWhisper) {
          console.log('📦 whisper.exe not found, downloading automatically...');
          const result = await invoke<string>('download_whisper');
          console.log('✅', result);
        }
      } catch (error) {
        console.error('❌ Failed to setup whisper.exe:', error);
      }
    }

    setOfflineMode(value);
    localStorage.setItem('offline_mode', value.toString());

    if (value && !selectedModel && downloadedModels.size > 0) {
      // Автовыбираем первую доступную модель
      const firstModel = [...downloadedModels][0];
      setSelectedModel(firstModel);
      localStorage.setItem('whisper_model', firstModel);
    }
  };

  const handleDownloadModel = async (modelKey: string) => {
    // Сначала ищем в динамическом списке моделей с HuggingFace
    const availableModel = availableModels.find(m => m.id === modelKey);

    let downloadUrl: string;
    if (availableModel) {
      downloadUrl = availableModel.download_url;
    } else {
      // Формируем URL на основе выбранного репозитория
      downloadUrl = `https://huggingface.co/${selectedRepository}/resolve/main/ggml-${modelKey}.bin`;
    }

    if (!downloadUrl) {
      console.error('Model not found:', modelKey);
      return;
    }

    setDownloadingModel(modelKey);
    setDownloadProgress(0);

    try {
      // Вызываем Rust команду для скачивания
      await invoke('download_model', {
        modelName: modelKey,
        url: downloadUrl,
        expectedSize: availableModel?.size_bytes ?? null,
      });

      setDownloadProgress(100);

      // Обновляем список скачанных моделей через Rust
      const downloaded = await invoke<string[]>('get_downloaded_models');

      setDownloadedModels(new Set(downloaded));
      localStorage.setItem('downloaded_models', JSON.stringify(downloaded));

      setSelectedModel(modelKey);
      localStorage.setItem('whisper_model', modelKey);
    } catch (error) {
      console.error('Failed to download model:', error);
      alert(`${uiText.downloadError}: ${error instanceof Error ? error.message : String(error)}`);
    } finally {
      setDownloadingModel(null);
      setDownloadProgress(0);
    }
  };

  const handleDeleteModel = async (modelKey: string) => {
    try {
      // Вызываем Rust команду для удаления
      await invoke('delete_model', { modelName: modelKey });

      // Обновляем список скачанных моделей
      const downloaded = await invoke<string[]>('get_downloaded_models');

      setDownloadedModels(new Set(downloaded));
      localStorage.setItem('downloaded_models', JSON.stringify(downloaded));

      if (selectedModel === modelKey) {
        setSelectedModel(null);
        localStorage.removeItem('whisper_model');
      }
    } catch (error) {
      console.error('Failed to delete model:', error);
    }
  };

  const handleProviderKeyChange = (providerId: AIProviderId, value: string) => {
    setProviderKeys((current) => ({
      ...current,
      [providerId]: value,
    }));
  };

  const handleSaveProviderKey = (providerId: AIProviderId) => {
    const normalizedValue = (providerKeys[providerId] ?? '').trim();
    if (normalizedValue === storedProviderKeysSnapshot[providerId]) {
      return;
    }
    setStoredProviderKey(providerId, normalizedValue);
    setStoredProviderKeysSnapshot((current) => ({
      ...current,
      [providerId]: normalizedValue,
    }));
    setProviderKeys((current) => ({
      ...current,
      [providerId]: normalizedValue,
    }));
    setSavedProviderId(providerId);
    setTimeout(() => setSavedProviderId((current) => (current === providerId ? null : current)), 2000);
  };

  const handleSpeechProfileChange = (profileId: SpeechProfileId) => {
    setSelectedSpeechProfile(profileId);
    persistStoredSpeechProfile(profileId);
  };

  const handleCompatibleEndpointChange = (value: string) => {
    setCompatibleSpeechEndpoint(value);
    persistCompatibleSpeechEndpoint(value);
  };

  const handleCompatibleModelChange = (value: string) => {
    setCompatibleSpeechModel(value);
    persistCompatibleSpeechModel(value);
  };

  const speechProfileOptions = useMemo(
    () => getSpeechProfileOptions(providerKeys),
    [providerKeys]
  );
  const recommendedSpeechProfiles = useMemo(
    () => speechProfileOptions.filter((option) => option.id === 'groq:whisper-large-v3-turbo'),
    [speechProfileOptions]
  );
  const otherSpeechProfiles = useMemo(
    () => speechProfileOptions.filter((option) => option.id !== 'groq:whisper-large-v3-turbo'),
    [speechProfileOptions]
  );
  const currentSpeechProfile = useMemo(
    () => speechProfileOptions.find((option) => option.id === selectedSpeechProfile) ?? null,
    [selectedSpeechProfile, speechProfileOptions]
  );
  const visibleRateLimitSnapshot = useMemo(() => {
    if (!speechRateLimitSnapshot || !currentSpeechProfile) {
      return null;
    }

    return speechRateLimitSnapshot.profileId === currentSpeechProfile.id ? speechRateLimitSnapshot : null;
  }, [speechRateLimitSnapshot, currentSpeechProfile]);

  useEffect(() => {
    if (speechProfileOptions.some((option) => option.id === selectedSpeechProfile)) {
      return;
    }

    const fallback = speechProfileOptions[0];
    if (!fallback) {
      return;
    }

    setSelectedSpeechProfile(fallback.id);
    persistStoredSpeechProfile(fallback.id);
  }, [selectedSpeechProfile, speechProfileOptions]);

  useEffect(() => {
    const refreshSnapshot = () => {
      setSpeechRateLimitSnapshot(getStoredSpeechRateLimitSnapshot());
    };

    window.addEventListener('speech-rate-limit-updated', refreshSnapshot);
    return () => window.removeEventListener('speech-rate-limit-updated', refreshSnapshot);
  }, []);

  useEffect(() => {
    const refreshUsageStats = () => {
      setStatsUpdate((prev) => prev + 1);
    };

    window.addEventListener('api-usage-stats-updated', refreshUsageStats);
    return () => window.removeEventListener('api-usage-stats-updated', refreshUsageStats);
  }, []);

  const handleOpenProviderDashboard = async (url?: string) => {
    if (!url) {
      return;
    }

    try {
      if (typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window) {
        await openUrl(url);
        return;
      }

      window.open(url, '_blank', 'noopener,noreferrer');
    } catch (error) {
      console.error('Failed to open provider dashboard:', error);
    }
  };

  const renderProviderIcon = (provider: AIProviderDefinition) => {
    const iconProps = { size: 16 };

    if (provider.id === 'openai') {
      return <SiOpenai {...iconProps} />;
    }

    if (provider.id === 'anthropic') {
      return <SiAnthropic {...iconProps} />;
    }

    if (provider.id === 'gemini') {
      return <SiGooglegemini {...iconProps} />;
    }

    if (provider.id === 'groq') {
      return <span style={apiStyles.providerBadgeText}>GQ</span>;
    }

    if (provider.id === 'openrouter') {
      return <span style={apiStyles.providerBadgeText}>OR</span>;
    }

    if (provider.id === 'mistral') {
      return <span style={apiStyles.providerBadgeText}>MI</span>;
    }

    if (provider.id === 'together') {
      return <span style={apiStyles.providerBadgeText}>TG</span>;
    }

    if (provider.id === 'deepinfra') {
      return <span style={apiStyles.providerBadgeText}>DI</span>;
    }

    if (provider.id === 'fireworks') {
      return <span style={apiStyles.providerBadgeText}>FW</span>;
    }

    return <Cloud size={16} />;
  };

  const handleAutoSendChange = (value: boolean) => {
    setAutoSend(value);
    localStorage.setItem('auto_send', value.toString());
  };

  const handleLanguageChange = (newLang: Language) => {
    setLanguage(newLang);
  };

  const handleThemeChange = (newTheme: Theme) => {
    setTheme(newTheme);
  };

  const isRecommendedOfflineModel = (modelId: string) =>
    ['tiny', 'base', 'base-q8_0', 'small'].includes(modelId);

  const sortedOfflineModels = useMemo(
    () => [...availableModels].sort((a, b) => a.size_bytes - b.size_bytes),
    [availableModels]
  );
  const recommendedOfflineModels = useMemo(
    () => sortedOfflineModels.filter((model) => isRecommendedOfflineModel(model.id)),
    [sortedOfflineModels]
  );
  const otherOfflineModels = useMemo(
    () => sortedOfflineModels.filter((model) => !isRecommendedOfflineModel(model.id)),
    [sortedOfflineModels]
  );

  const renderOfflineModelCard = (model: (typeof availableModels)[number]) => {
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
        style={{
          ...offlineStyles.modelCard,
          ...(isSelected && offlineStyles.modelCardSelected),
        }}
      >
        <HardDrive size={18} style={offlineStyles.modelIcon} />
        <div style={offlineStyles.modelInfo}>
          <div style={offlineStyles.modelNameRow}>
            <div style={offlineStyles.modelName}>{displayName}</div>
            {isSelected && <span style={offlineStyles.activeBadge}>{settingsText.selected}</span>}
          </div>
          <div style={offlineStyles.modelMeta}>{desc}</div>
          <div style={offlineStyles.modelSpecs}>
            <span style={offlineStyles.modelChip}>{model.size_formatted}</span>
            <span style={offlineStyles.modelChip}>{supportLabel}</span>
            <span style={offlineStyles.modelChip}>{speedLabel}</span>
            <span style={offlineStyles.modelChip}>{accuracyLabel}</span>
          </div>
        </div>
        <div style={offlineStyles.modelActions}>
          {isDownloading ? (
            <span style={offlineStyles.downloadPercent}>{downloadProgress}%</span>
          ) : isDownloaded ? (
            <>
              {!isSelected && (
                <button
                  style={offlineStyles.selectBtn}
                  onClick={() => {
                    setSelectedModel(modelId);
                    localStorage.setItem('whisper_model', modelId);
                  }}
                >
                  {settingsText.select}
                </button>
              )}
              <button
                style={offlineStyles.iconBtn}
                onClick={() => handleDeleteModel(modelId)}
                title={t.history.delete}
              >
                ✕
              </button>
            </>
          ) : (
            <button
              style={offlineStyles.downloadBtn}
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

  const renderOnlineModeSettings = () => (
    <>
      <div style={styles.settingRow}>
        <div style={styles.settingLabel}>
          <div style={styles.settingName}>{uiText.speechProvider}</div>
          <div style={styles.settingDesc}>{uiText.speechProviderDesc}</div>
        </div>
      </div>
      <select
        style={styles.select}
        value={selectedSpeechProfile}
        onChange={(e) => handleSpeechProfileChange(e.target.value as SpeechProfileId)}
      >
        {recommendedSpeechProfiles.length > 0 && (
          <optgroup label={uiText.recommendedModels}>
            {recommendedSpeechProfiles.map((option) => (
              <option key={option.id} value={option.id}>
                {option.label}
              </option>
            ))}
          </optgroup>
        )}
        {recommendedSpeechProfiles.length > 0
          ? otherSpeechProfiles.length > 0 && (
              <optgroup label={uiText.allModels}>
                {otherSpeechProfiles.map((option) => (
                  <option key={option.id} value={option.id}>
                    {option.label}
                  </option>
                ))}
              </optgroup>
            )
          : otherSpeechProfiles.map((option) => (
              <option key={option.id} value={option.id}>
                {option.label}
              </option>
            ))}
      </select>

      <div style={apiStyles.rateLimitCard}>
        <div style={apiStyles.rateLimitHeader}>
          <TrendingUp size={14} style={apiStyles.statsIcon} />
          <span style={apiStyles.statsTitle}>{uiText.rateLimitTitle}</span>
        </div>
        {visibleRateLimitSnapshot ? (
          <>
            <div style={apiStyles.rateLimitGrid}>
              <div style={apiStyles.rateLimitItem}>
                <div style={apiStyles.rateLimitValue}>
                  {visibleRateLimitSnapshot.remainingRequests ?? '—'}
                </div>
                <div style={apiStyles.rateLimitLabel}>{uiText.rateLimitRemaining}</div>
              </div>
              <div style={apiStyles.rateLimitItem}>
                <div style={apiStyles.rateLimitValue}>
                  {visibleRateLimitSnapshot.limitRequests ?? '—'}
                </div>
                <div style={apiStyles.rateLimitLabel}>{uiText.rateLimitMax}</div>
              </div>
              <div style={apiStyles.rateLimitItem}>
                <div style={apiStyles.rateLimitValue}>
                  {visibleRateLimitSnapshot.resetRequests ?? '—'}
                </div>
                <div style={apiStyles.rateLimitLabel}>{uiText.rateLimitReset}</div>
              </div>
              <div style={apiStyles.rateLimitItem}>
                <div style={apiStyles.rateLimitValue}>
                  {visibleRateLimitSnapshot.remainingTokens ?? '—'}
                </div>
                <div style={apiStyles.rateLimitLabel}>{uiText.rateLimitTokens}</div>
              </div>
            </div>
            <div style={apiStyles.rateLimitMeta}>
              {uiText.rateLimitUpdated}:{' '}
              {new Date(visibleRateLimitSnapshot.updatedAt).toLocaleString(
                language === 'ru' ? 'ru-RU' : 'en-US'
              )}
            </div>
          </>
        ) : (
          <div style={apiStyles.rateLimitMeta}>{uiText.rateLimitUnavailable}</div>
        )}
      </div>

      {selectedSpeechProfile === 'openrouter:custom' && (
        <div style={apiStyles.compatiblePanel}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{uiText.compatibleEndpoint}</div>
              <div style={styles.settingDesc}>{uiText.compatibleEndpointDesc}</div>
            </div>
          </div>
          <input
            type="text"
            placeholder="https://your-gateway.example.com/v1/audio/transcriptions"
            value={compatibleSpeechEndpoint}
            onChange={(e) => handleCompatibleEndpointChange(e.target.value)}
            style={apiStyles.input}
          />
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{uiText.compatibleModel}</div>
              <div style={styles.settingDesc}>{uiText.compatibleModelDesc}</div>
            </div>
          </div>
          <input
            type="text"
            placeholder="whisper-1"
            value={compatibleSpeechModel}
            onChange={(e) => handleCompatibleModelChange(e.target.value)}
            style={apiStyles.input}
          />
        </div>
      )}

      <div style={apiStyles.providersHint}>{uiText.apiProvidersDesc}</div>
      <div style={apiStyles.providerGrid}>
        {AI_PROVIDERS.map((provider) => (
          <div key={provider.id} style={apiStyles.providerCard}>
            <div style={apiStyles.providerCardHeader}>
              <div style={apiStyles.providerTitleGroup}>
                <div style={apiStyles.providerIconWrap}>{renderProviderIcon(provider)}</div>
                <div style={apiStyles.providerMeta}>
                  <div style={apiStyles.providerName}>{provider.name}</div>
                  <div style={apiStyles.providerSubtitle}>
                    {provider.supportsSpeech ? uiText.speechProvider : uiText.providerKeyDesc}
                  </div>
                </div>
              </div>
              {provider.dashboardUrl && (
                <button
                  type="button"
                  style={apiStyles.providerLinkButton}
                  onClick={() => void handleOpenProviderDashboard(provider.dashboardUrl)}
                  onMouseEnter={(e) => {
                    e.currentTarget.style.background = 'var(--surface2)';
                    e.currentTarget.style.borderColor = 'var(--accent)';
                    e.currentTarget.style.color = 'var(--text)';
                  }}
                  onMouseLeave={(e) => {
                    e.currentTarget.style.background = 'transparent';
                    e.currentTarget.style.borderColor = 'var(--border2)';
                    e.currentTarget.style.color = 'var(--muted)';
                  }}
                >
                  {uiText.providerDashboard}
                </button>
              )}
            </div>

            <div style={apiStyles.inputRow}>
              <input
                type="password"
                placeholder={provider.keyPlaceholder}
                value={providerKeys[provider.id]}
                onChange={(e) => handleProviderKeyChange(provider.id, e.target.value)}
                style={apiStyles.input}
                onKeyDown={(e) => e.key === 'Enter' && handleSaveProviderKey(provider.id)}
              />
              <button
                type="button"
                style={{
                  ...apiStyles.saveBtn,
                  ...(
                    (providerKeys[provider.id] ?? '').trim() === storedProviderKeysSnapshot[provider.id]
                      ? apiStyles.saveBtnDisabled
                      : {}
                  ),
                  ...(savedProviderId === provider.id ? apiStyles.saveBtnSaved : {}),
                }}
                disabled={(providerKeys[provider.id] ?? '').trim() === storedProviderKeysSnapshot[provider.id]}
                onClick={() => handleSaveProviderKey(provider.id)}
              >
                {savedProviderId === provider.id
                  ? uiText.saved
                  : (providerKeys[provider.id] ?? '').trim() === storedProviderKeysSnapshot[provider.id]
                    ? uiText.noChanges
                    : uiText.save}
              </button>
            </div>
          </div>
        ))}
      </div>

      {apiUsageStats.totalRequests > 0 && (
        <div style={apiStyles.statsContainer}>
          <div style={apiStyles.statsHeader}>
            <TrendingUp size={14} style={apiStyles.statsIcon} />
            <span style={apiStyles.statsTitle}>{uiText.usageStats}</span>
          </div>
          <div style={apiStyles.statsGrid}>
            <div style={apiStyles.statItem}>
              <div style={apiStyles.statValue}>{apiUsageStats.totalRequests}</div>
              <div style={apiStyles.statLabel}>{uiText.requests}</div>
            </div>
            <div style={apiStyles.statItem}>
              <div style={apiStyles.statValue}>{apiUsageStats.totalMinutes.toFixed(1)}</div>
              <div style={apiStyles.statLabel}>{uiText.minutes}</div>
            </div>
            <div style={apiStyles.statItem}>
              <div style={apiStyles.statValue}>${apiUsageStats.totalCost.toFixed(4)}</div>
              <div style={apiStyles.statLabel}>{uiText.spent}</div>
            </div>
          </div>
          <div style={apiStyles.statsNote}>
            {uiText.pricingNote}
          </div>
          {apiUsageEntries.length > 0 && (
            <div style={apiStyles.usageBreakdown}>
              <div style={apiStyles.usageBreakdownTitle}>{uiText.usageBreakdown}</div>
              <div style={apiStyles.usageBreakdownList}>
                {apiUsageEntries.map((entry) => (
                  <div key={`${entry.providerLabel}:${entry.model}`} style={apiStyles.usageBreakdownItem}>
                    <div style={apiStyles.usageBreakdownRow}>
                      <span style={apiStyles.usageBreakdownProvider}>{entry.providerLabel}</span>
                      <span style={apiStyles.usageBreakdownModel}>{entry.model}</span>
                    </div>
                    <div style={apiStyles.usageBreakdownMeta}>
                      {entry.totalRequests} {uiText.requests} • {entry.totalMinutes.toFixed(1)} {uiText.minutes} • $
                      {entry.totalCost.toFixed(4)}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}
          <button
            style={apiStyles.resetBtn}
            onClick={resetStats}
          >
            {uiText.resetStats}
          </button>
        </div>
      )}
    </>
  );

  const renderOfflineModeSettings = () => (
    <>
      <div style={styles.settingRow}>
        <div style={styles.settingLabel}>
          <div style={styles.settingName}>{t.settings.fastMode}</div>
          <div style={styles.settingDesc}>
            {fastMode
              ? t.settings.fastModeFastDesc
              : t.settings.fastModeAccurateDesc}
          </div>
        </div>
        <div style={styles.buttonGroup}>
          <button
            style={{
              ...styles.segmentButton,
              ...(fastMode && styles.segmentButtonActive),
            }}
            onClick={() => {
              setFastMode(true);
              localStorage.setItem('whisper_fast_mode', 'true');
            }}
          >
            <span style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
              <TrendingUp size={14} />
              {t.settings.fastModeFast}
            </span>
          </button>
          <button
            style={{
              ...styles.segmentButton,
              ...(!fastMode && styles.segmentButtonActive),
            }}
            onClick={() => {
              setFastMode(false);
              localStorage.setItem('whisper_fast_mode', 'false');
            }}
          >
            <span style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
              <Mic size={14} />
              {t.settings.fastModeAccurate}
            </span>
          </button>
        </div>
      </div>

      {repositories.length > 1 && (
        <div style={styles.settingRow}>
          <div style={styles.settingLabel}>
            <div style={styles.settingName}>{uiText.modelRepository}</div>
            <div style={styles.settingDesc}>{uiText.modelRepositoryDesc}</div>
          </div>
          <select
            style={styles.select}
            value={selectedRepository}
            onChange={(e) => {
              const repo = e.target.value;
              setSelectedRepository(repo);
              localStorage.setItem('selected_repository', repo);
              invoke<Array<{
                name: string;
                id: string;
                size_bytes: number;
                size_formatted: string;
                download_url: string;
              }>>('get_available_models', { repoId: repo }).then(setAvailableModels);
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

      <div style={styles.settingRow}>
        <div style={styles.settingLabel}>
          <div style={styles.settingName}>{t.settings.model}</div>
          <div style={styles.settingDesc}>{t.settings.modelDesc}</div>
        </div>
      </div>

      <div>
        {availableModels.length > 0 ? (
          <>
            {recommendedOfflineModels.length > 0 && (
              <div style={offlineStyles.modelGroup}>
                <div style={offlineStyles.groupName}>{uiText.recommendedModels}</div>
                <div style={offlineStyles.modelGrid}>
                  {recommendedOfflineModels.map((model) => renderOfflineModelCard(model))}
                </div>
              </div>
            )}
            {otherOfflineModels.length > 0 && (
              <div style={offlineStyles.modelGroup}>
                {recommendedOfflineModels.length > 0 && (
                  <div style={offlineStyles.groupName}>{uiText.allModels}</div>
                )}
                <div style={offlineStyles.modelGrid}>
                  {otherOfflineModels.map((model) => renderOfflineModelCard(model))}
                </div>
              </div>
            )}
          </>
        ) : (
          <div style={offlineStyles.loadingText}>
            {uiText.loadingModels}
          </div>
        )}
      </div>
    </>
  );

  useEffect(() => {
    if (!isCapturingHotkey) {
      setHotkeyCapturePreview('');
    }
  }, [isCapturingHotkey, recordingHotkey.display]);

  useEffect(() => {
    void invoke('set_hotkey_capture_state', { enabled: isCapturingHotkey }).catch((error) => {
      console.error('Failed to toggle native hotkey capture state:', error);
    });

    return () => {
      if (!isCapturingHotkey) {
        return;
      }

      void invoke('set_hotkey_capture_state', { enabled: false }).catch((error) => {
        console.error('Failed to restore native hotkey capture state:', error);
      });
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
      if (finished) {
        return;
      }

      finished = true;
      const nextHotkey = createRecordingHotkeyConfig(capturedKeys);
      setRecordingHotkey(nextHotkey);
      setHotkeyCapturePreview(nextHotkey.display);
      setIsCapturingHotkey(false);
    };

    const cancelCapture = () => {
      if (finished) {
        return;
      }

      finished = true;
      setHotkeyCapturePreview('');
      setIsCapturingHotkey(false);
    };

    const handleKeyDown = (event: KeyboardEvent) => {
      const key = normalizeKeyboardEventKey(event.key);
      if (!key) {
        return;
      }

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
      if (!key) {
        return;
      }

      event.preventDefault();
      event.stopPropagation();
      activeKeys.delete(key);

      if (
        activeKeys.size === 0
        && capturedKeys.size > 0
        && [...capturedKeys].every((capturedKey) => isModifierHotkeyKey(capturedKey))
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

  const toggleHotkeyCapture = () => {
    if (isCapturingHotkey) {
      setHotkeyCapturePreview('');
      setIsCapturingHotkey(false);
      return;
    }

    setHotkeyCapturePreview('');
    setIsCapturingHotkey(true);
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
                {uiText.russian}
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
              onChange={(e) => {
                const nextLanguage = e.target.value;
                setRecognitionLanguage(nextLanguage);
                localStorage.setItem('recognition_language', nextLanguage);
              }}
            >
              <option value="auto">{t.settings.autoDetect}</option>
              <option value="ru">{uiText.russian}</option>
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
              <div style={styles.settingDesc}>{t.settings.themeSystem}</div>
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
              <div style={styles.settingName}>{t.dictation.autoSend}</div>
              <div style={styles.settingDesc}>{t.dictation.autoSendDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(autoSend && styles.toggleActive),
              }}
              onClick={() => handleAutoSendChange(!autoSend)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(autoSend && styles.toggleKnobActive),
              }} />
            </button>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.globalHotkey}</div>
              <div style={styles.settingDesc}>
                {isCapturingHotkey ? t.settings.globalHotkeyCaptureHint : t.settings.globalHotkeyDesc}
              </div>
            </div>
            <div style={styles.hotkeyControlGroup}>
              <button
                type="button"
                style={{
                  ...styles.hotkeyCaptureButton,
                  ...(isCapturingHotkey && styles.hotkeyCaptureButtonActive),
                }}
                onClick={toggleHotkeyCapture}
              >
                {isCapturingHotkey
                  ? hotkeyCapturePreview || t.settings.pressNewHotkey
                  : recordingHotkey.display}
              </button>
              <button
                type="button"
                style={styles.hotkeyResetButton}
                onClick={resetRecordingHotkey}
                disabled={isCapturingHotkey}
              >
                {t.settings.resetHotkey}
              </button>
            </div>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Cloud size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.appSettings}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.launchAtLogin}</div>
              <div style={styles.settingDesc}>{t.settings.launchAtLoginDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(launchAtLogin && styles.toggleActive),
              }}
              onClick={() => void setLaunchAtLogin(!launchAtLogin)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(launchAtLogin && styles.toggleKnobActive),
              }} />
            </button>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.showFlowBarAlways}</div>
              <div style={styles.settingDesc}>{t.settings.showFlowBarAlwaysDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(showFlowBarAlways && styles.toggleActive),
              }}
              onClick={() => setShowFlowBarAlways(!showFlowBarAlways)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(showFlowBarAlways && styles.toggleKnobActive),
              }} />
            </button>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.showAppInTaskbar}</div>
              <div style={styles.settingDesc}>{t.settings.showAppInTaskbarDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(showAppInTaskbar && styles.toggleActive),
              }}
              onClick={() => setShowAppInTaskbar(!showAppInTaskbar)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(showAppInTaskbar && styles.toggleKnobActive),
              }} />
            </button>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <Volume2 size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.sound}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.dictationSoundEffects}</div>
              <div style={styles.settingDesc}>{t.settings.dictationSoundEffectsDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(dictationSoundEffects && styles.toggleActive),
              }}
              onClick={() => setDictationSoundEffects(!dictationSoundEffects)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(dictationSoundEffects && styles.toggleKnobActive),
              }} />
            </button>
          </div>

          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.muteMusicWhileDictating}</div>
              <div style={styles.settingDesc}>{t.settings.muteMusicWhileDictatingDesc}</div>
            </div>
            <button
              style={{
                ...styles.toggle,
                ...(muteMusicWhileDictating && styles.toggleActive),
              }}
              onClick={() => setMuteMusicWhileDictating(!muteMusicWhileDictating)}
            >
              <div style={{
                ...styles.toggleKnob,
                ...(muteMusicWhileDictating && styles.toggleKnobActive),
              }} />
            </button>
          </div>
        </div>
      </div>

      <div style={styles.section}>
        <div style={styles.sectionHeader}>
          <HardDrive size={18} style={styles.sectionIcon} />
          <span style={styles.sectionTitle}>{t.settings.dictationMode}</span>
        </div>
        <div style={styles.sectionContent}>
          <div style={styles.settingRow}>
            <div style={styles.settingLabel}>
              <div style={styles.settingName}>{t.settings.dictationMode}</div>
              <div style={styles.settingDesc}>{t.settings.dictationModeDesc}</div>
            </div>
            <div style={styles.buttonGroup}>
              <button
                style={{
                  ...styles.segmentButton,
                  ...(!offlineMode && styles.segmentButtonActive),
                }}
                onClick={() => handleOfflineModeChange(false)}
              >
                <span style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                  <Cloud size={14} />
                  {uiText.online}
                </span>
              </button>
              <button
                style={{
                  ...styles.segmentButton,
                  ...(offlineMode && styles.segmentButtonActive),
                }}
                onClick={() => handleOfflineModeChange(true)}
              >
                <span style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                  <HardDrive size={14} />
                  {t.settings.offlineMode}
                </span>
              </button>
            </div>
          </div>
          {!offlineMode ? renderOnlineModeSettings() : renderOfflineModeSettings()}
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
    backgroundColor: 'var(--surface)',
    backgroundImage: `url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='12' viewBox='0 0 12 12' fill='none'%3E%3Cpath d='M3 4.5L6 7.5L9 4.5' stroke='%238b90a0' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E")`,
    backgroundRepeat: 'no-repeat',
    backgroundPosition: 'right 12px center',
    backgroundSize: '12px 12px',
    border: '1px solid var(--border2)',
    borderRadius: '7px',
    padding: '8px 36px 8px 12px',
    fontSize: '13px',
    color: 'var(--text)',
    fontFamily: 'inherit',
    cursor: 'pointer',
    minWidth: '180px',
    appearance: 'none' as const,
    WebkitAppearance: 'none' as const,
    MozAppearance: 'none' as const,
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

  hotkeyControlGroup: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
  } as const,

  hotkeyCaptureButton: {
    minWidth: '186px',
    padding: '8px 12px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'var(--surface)',
    color: 'var(--text)',
    fontSize: '12px',
    fontWeight: 600,
    fontFamily: 'inherit',
    cursor: 'pointer',
    transition: 'all 0.15s ease',
    textAlign: 'center' as const,
    whiteSpace: 'nowrap' as const,
  } as const,

  hotkeyCaptureButtonActive: {
    borderColor: 'var(--accent)',
    background: 'var(--surface2)',
    color: 'var(--text)',
  } as const,

  hotkeyResetButton: {
    padding: '8px 12px',
    borderRadius: '8px',
    border: '1px solid var(--border2)',
    background: 'transparent',
    color: 'var(--muted)',
    fontSize: '12px',
    fontWeight: 600,
    fontFamily: 'inherit',
    cursor: 'pointer',
    transition: 'all 0.15s ease',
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
  compatiblePanel: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '10px',
    padding: '12px',
    borderRadius: '10px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
  } as const,

  rateLimitCard: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '10px',
    padding: '12px',
    borderRadius: '10px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
  } as const,

  rateLimitHeader: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
  } as const,

  rateLimitGrid: {
    display: 'grid',
    gridTemplateColumns: 'repeat(2, minmax(0, 1fr))',
    gap: '8px',
  } as const,

  rateLimitItem: {
    padding: '10px',
    borderRadius: '8px',
    background: 'var(--surface2)',
    border: '1px solid var(--border)',
  } as const,

  rateLimitValue: {
    fontSize: '15px',
    fontWeight: 700,
    color: 'var(--text)',
    marginBottom: '4px',
    lineHeight: 1.2,
  } as const,

  rateLimitLabel: {
    fontSize: '10px',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.05em',
    color: 'var(--muted)',
    lineHeight: 1.4,
  } as const,

  rateLimitMeta: {
    fontSize: '11px',
    lineHeight: 1.5,
    color: 'var(--muted)',
  } as const,

  providersHint: {
    fontSize: '12px',
    lineHeight: 1.6,
    color: 'var(--muted)',
  } as const,

  providerGrid: {
    display: 'grid',
    gridTemplateColumns: 'repeat(auto-fit, minmax(260px, 1fr))',
    gap: '12px',
  } as const,

  providerCard: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '12px',
    padding: '14px',
    borderRadius: '10px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
  } as const,

  providerCardHeader: {
    display: 'flex',
    alignItems: 'flex-start' as const,
    justifyContent: 'space-between' as const,
    gap: '12px',
  } as const,

  providerTitleGroup: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    minWidth: 0,
  } as const,

  providerIconWrap: {
    width: '34px',
    height: '34px',
    borderRadius: '10px',
    border: '1px solid var(--border2)',
    background: 'linear-gradient(135deg, var(--accent-muted), var(--accent-warm-muted))',
    color: 'var(--accent)',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center' as const,
    flexShrink: 0,
  } as const,

  providerBadgeText: {
    fontSize: '11px',
    fontWeight: 700,
    letterSpacing: '0.04em',
  } as const,

  providerMeta: {
    minWidth: 0,
  } as const,

  providerName: {
    fontSize: '13px',
    fontWeight: 600,
    color: 'var(--text)',
  } as const,

  providerSubtitle: {
    marginTop: '3px',
    fontSize: '11px',
    lineHeight: 1.5,
    color: 'var(--muted)',
  } as const,

  providerLinkButton: {
    border: '1px solid var(--border2)',
    background: 'transparent',
    color: 'var(--muted)',
    borderRadius: '8px',
    padding: '6px 8px',
    fontSize: '11px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    flexShrink: 0,
    transition: 'all 0.15s',
  } as const,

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

  saveBtnDisabled: {
    opacity: 0.5,
    cursor: 'not-allowed',
  } as const,

  saveBtnSaved: {
    background: '#22c55e',
  } as const,

  statsContainer: {
    marginTop: '16px',
    padding: '12px',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
    borderRadius: '8px',
  } as const,

  statsHeader: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    marginBottom: '12px',
    fontSize: '12px',
    fontWeight: 500,
    color: 'var(--text)',
  } as const,

  statsIcon: {
    color: 'var(--accent)',
    flexShrink: 0,
  } as const,

  statsTitle: {
    fontSize: '12px',
  } as const,

  statsGrid: {
    display: 'grid',
    gridTemplateColumns: 'repeat(3, 1fr)',
    gap: '12px',
    marginBottom: '10px',
  } as const,

  statItem: {
    textAlign: 'center' as const,
    padding: '8px',
    background: 'var(--surface2)',
    borderRadius: '6px',
  } as const,

  statValue: {
    fontSize: '16px',
    fontWeight: 600,
    color: 'var(--text)',
    marginBottom: '2px',
  } as const,

  statLabel: {
    fontSize: '10px',
    color: 'var(--muted)',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.05em',
  } as const,

  statsNote: {
    fontSize: '10px',
    color: 'var(--muted)',
    textAlign: 'center' as const,
    lineHeight: 1.4,
  } as const,

  usageBreakdown: {
    marginTop: '12px',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '8px',
  } as const,

  usageBreakdownTitle: {
    fontSize: '10px',
    fontWeight: 700,
    color: 'var(--muted)',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.05em',
  } as const,

  usageBreakdownList: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '8px',
  } as const,

  usageBreakdownItem: {
    padding: '9px 10px',
    background: 'var(--surface2)',
    borderRadius: '6px',
    border: '1px solid var(--border)',
  } as const,

  usageBreakdownRow: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    gap: '8px',
  } as const,

  usageBreakdownProvider: {
    fontSize: '12px',
    fontWeight: 600,
    color: 'var(--text)',
    minWidth: 0,
  } as const,

  usageBreakdownModel: {
    fontSize: '10px',
    color: 'var(--accent)',
    whiteSpace: 'nowrap' as const,
    marginLeft: '8px',
  } as const,

  usageBreakdownMeta: {
    marginTop: '4px',
    fontSize: '10px',
    lineHeight: 1.5,
    color: 'var(--muted)',
  } as const,

  resetBtn: {
    width: '100%',
    padding: '6px 12px',
    marginTop: '8px',
    fontSize: '11px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px dashed var(--border2)',
    borderRadius: '6px',
    transition: 'all 0.15s',
  } as const,
};

const offlineStyles = {
  modelGroup: {
    marginTop: '16px',
  } as const,

  groupName: {
    fontSize: '12px',
    fontWeight: 500,
    color: 'var(--muted)',
    marginBottom: '10px',
    textTransform: 'uppercase' as const,
    letterSpacing: '0.05em',
  } as const,

  modelGrid: {
    display: 'grid',
    gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))',
    gap: '10px',
  } as const,

  catalogNote: {
    marginTop: '-4px',
    padding: '12px 14px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
  } as const,

  catalogTitle: {
    fontSize: '12px',
    fontWeight: 600,
    color: 'var(--text)',
    marginBottom: '4px',
  } as const,

  catalogDesc: {
    fontSize: '12px',
    color: 'var(--muted)',
    lineHeight: 1.5,
  } as const,

  modelCard: {
    display: 'flex',
    alignItems: 'flex-start',
    gap: '12px',
    padding: '14px',
    background: 'var(--surface)',
    border: '1px solid var(--border2)',
    borderRadius: '10px',
    cursor: 'pointer',
    transition: 'all 0.2s',
    fontFamily: 'inherit',
    width: '100%',
    textAlign: 'left' as const,
  } as const,

  modelCardDownloading: {
    opacity: 0.7,
    cursor: 'wait',
  } as const,

  modelIcon: {
    color: 'var(--accent)',
    flexShrink: 0,
  } as const,

  modelInfo: {
    flex: 1,
    minWidth: 0,
  } as const,

  modelName: {
    fontSize: '14px',
    fontWeight: 500,
    color: 'var(--text)',
  } as const,

  modelNameRow: {
    display: 'flex',
    alignItems: 'center',
    gap: '8px',
    flexWrap: 'wrap' as const,
    marginBottom: '4px',
  } as const,

  modelMeta: {
    fontSize: '12px',
    color: 'var(--muted)',
    lineHeight: 1.5,
    marginBottom: '8px',
  } as const,

  modelSpecs: {
    display: 'flex',
    gap: '6px',
    flexWrap: 'wrap' as const,
  } as const,

  modelChip: {
    fontSize: '10px',
    padding: '4px 6px',
    borderRadius: '999px',
    border: '1px solid var(--border2)',
    color: 'var(--muted)',
    background: 'var(--surface2)',
  } as const,

  loadingText: {
    gridColumn: '1 / -1',
    textAlign: 'center' as const,
    padding: '20px',
    color: 'var(--muted)',
    fontSize: '13px',
  } as const,

  downloadProgress: {
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    minWidth: '40px',
  } as const,

  downloadPercent: {
    fontSize: '12px',
    fontWeight: 500,
    color: 'var(--accent)',
  } as const,

  checkIcon: {
    color: '#22c55e',
    flexShrink: 0,
  } as const,

  downloadIcon: {
    color: 'var(--muted)',
    flexShrink: 0,
  } as const,

  selectedModel: {
    marginTop: '12px',
  } as const,

  deleteHint: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  modelCardSelected: {
    borderColor: 'var(--accent)',
    background: 'var(--surface2)',
  } as const,

  activeBadge: {
    fontSize: '10px',
    padding: '2px 6px',
    borderRadius: '4px',
    background: 'var(--accent)',
    color: 'white',
    marginLeft: '6px',
  } as const,

  modelActions: {
    display: 'flex',
    alignItems: 'center',
    gap: '8px',
    flexShrink: 0,
  } as const,

  downloadBtn: {
    display: 'flex',
    alignItems: 'center',
    gap: '4px',
    padding: '6px 10px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'var(--surface2)',
    color: 'var(--text)',
    border: '1px solid var(--border2)',
    borderRadius: '6px',
    transition: 'all 0.15s',
  } as const,

  selectBtn: {
    padding: '6px 12px',
    fontSize: '12px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'var(--accent)',
    color: 'white',
    border: 'none',
    borderRadius: '6px',
    transition: 'all 0.15s',
  } as const,

  iconBtn: {
    width: '28px',
    height: '28px',
    fontSize: '14px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border2)',
    borderRadius: '6px',
    transition: 'all 0.15s',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
  } as const,
};
