import { useState, useMemo, useEffect } from 'react';
import { TrendingUp, Cloud } from 'lucide-react';
import { openUrl } from '@tauri-apps/plugin-opener';
import { SiAnthropic, SiGooglegemini, SiOpenai } from 'react-icons/si';
import { useLanguage } from '../../../../../contexts/LanguageContext';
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
} from '../../../../../lib/aiProviders';
import sharedStyles from '../../../styles.module.css';
import styles from './styles.module.css';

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

function renderProviderIcon(provider: AIProviderDefinition) {
  const iconProps = { size: 16 };

  if (provider.id === 'openai') return <SiOpenai {...iconProps} />;
  if (provider.id === 'anthropic') return <SiAnthropic {...iconProps} />;
  if (provider.id === 'gemini') return <SiGooglegemini {...iconProps} />;
  if (provider.id === 'groq') return <span className={styles.provider_badge_text}>GQ</span>;
  if (provider.id === 'openrouter') return <span className={styles.provider_badge_text}>OR</span>;
  if (provider.id === 'mistral') return <span className={styles.provider_badge_text}>MI</span>;
  if (provider.id === 'together') return <span className={styles.provider_badge_text}>TG</span>;
  if (provider.id === 'deepinfra') return <span className={styles.provider_badge_text}>DI</span>;
  if (provider.id === 'fireworks') return <span className={styles.provider_badge_text}>FW</span>;

  return <Cloud size={16} />;
}

export function OnlineSettings() {
  const { language } = useLanguage();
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

  const uiText = language === 'ru'
    ? {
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
      }
    : {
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
      };

  const speechProfileOptions = useMemo(() => getSpeechProfileOptions(providerKeys), [providerKeys]);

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
    if (!speechRateLimitSnapshot || !currentSpeechProfile) return null;
    return speechRateLimitSnapshot.profileId === currentSpeechProfile.id ? speechRateLimitSnapshot : null;
  }, [speechRateLimitSnapshot, currentSpeechProfile]);

  const apiUsageStats = useMemo<ApiUsageStats>(() => {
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
  }, [savedProviderId, statsUpdate]);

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

  useEffect(() => {
    if (speechProfileOptions.some((option) => option.id === selectedSpeechProfile)) return;
    const fallback = speechProfileOptions[0];
    if (!fallback) return;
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

  const handleProviderKeyChange = (providerId: AIProviderId, value: string) => {
    setProviderKeys((current) => ({ ...current, [providerId]: value }));
  };

  const handleSaveProviderKey = (providerId: AIProviderId) => {
    const normalizedValue = (providerKeys[providerId] ?? '').trim();
    if (normalizedValue === storedProviderKeysSnapshot[providerId]) return;
    setStoredProviderKey(providerId, normalizedValue);
    setStoredProviderKeysSnapshot((current) => ({ ...current, [providerId]: normalizedValue }));
    setProviderKeys((current) => ({ ...current, [providerId]: normalizedValue }));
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

  const handleOpenProviderDashboard = async (url?: string) => {
    if (!url) return;
    try {
      if (typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window) {
        await openUrl(url);
        return;
      }
      window.open(url, '_blank', 'noopener,noreferrer');
    } catch {
      /* silent */
    }
  };

  const resetStats = () => {
    localStorage.removeItem('whisper_stats');
    setStatsUpdate((prev) => prev + 1);
  };

  return (
    <>
      <div className={sharedStyles.setting_row}>
        <div className={sharedStyles.setting_label}>
          <div className={sharedStyles.setting_name}>{uiText.speechProvider}</div>
          <div className={sharedStyles.setting_desc}>{uiText.speechProviderDesc}</div>
        </div>
      </div>

      <select
        className={sharedStyles.select}
        value={selectedSpeechProfile}
        onChange={(e) => handleSpeechProfileChange(e.target.value as SpeechProfileId)}
      >
        {recommendedSpeechProfiles.length > 0 && (
          <optgroup label={uiText.recommendedModels}>
            {recommendedSpeechProfiles.map((option) => (
              <option key={option.id} value={option.id}>{option.label}</option>
            ))}
          </optgroup>
        )}
        {recommendedSpeechProfiles.length > 0
          ? otherSpeechProfiles.length > 0 && (
              <optgroup label={uiText.allModels}>
                {otherSpeechProfiles.map((option) => (
                  <option key={option.id} value={option.id}>{option.label}</option>
                ))}
              </optgroup>
            )
          : otherSpeechProfiles.map((option) => (
              <option key={option.id} value={option.id}>{option.label}</option>
            ))}
      </select>

      <div className={styles.rate_limit_card}>
        <div className={styles.rate_limit_header}>
          <TrendingUp size={14} className={styles.stats_icon} />
          <span className={styles.stats_title}>{uiText.rateLimitTitle}</span>
        </div>
        {visibleRateLimitSnapshot ? (
          <>
            <div className={styles.rate_limit_grid}>
              <div className={styles.rate_limit_item}>
                <div className={styles.rate_limit_value}>{visibleRateLimitSnapshot.remainingRequests ?? '—'}</div>
                <div className={styles.rate_limit_label}>{uiText.rateLimitRemaining}</div>
              </div>
              <div className={styles.rate_limit_item}>
                <div className={styles.rate_limit_value}>{visibleRateLimitSnapshot.limitRequests ?? '—'}</div>
                <div className={styles.rate_limit_label}>{uiText.rateLimitMax}</div>
              </div>
              <div className={styles.rate_limit_item}>
                <div className={styles.rate_limit_value}>{visibleRateLimitSnapshot.resetRequests ?? '—'}</div>
                <div className={styles.rate_limit_label}>{uiText.rateLimitReset}</div>
              </div>
              <div className={styles.rate_limit_item}>
                <div className={styles.rate_limit_value}>{visibleRateLimitSnapshot.remainingTokens ?? '—'}</div>
                <div className={styles.rate_limit_label}>{uiText.rateLimitTokens}</div>
              </div>
            </div>
            <div className={styles.rate_limit_meta}>
              {uiText.rateLimitUpdated}:{' '}
              {new Date(visibleRateLimitSnapshot.updatedAt).toLocaleString(
                language === 'ru' ? 'ru-RU' : 'en-US'
              )}
            </div>
          </>
        ) : (
          <div className={styles.rate_limit_meta}>{uiText.rateLimitUnavailable}</div>
        )}
      </div>

      {selectedSpeechProfile === 'openrouter:custom' && (
        <div className={styles.compatible_panel}>
          <div className={sharedStyles.setting_row}>
            <div className={sharedStyles.setting_label}>
              <div className={sharedStyles.setting_name}>{uiText.compatibleEndpoint}</div>
              <div className={sharedStyles.setting_desc}>{uiText.compatibleEndpointDesc}</div>
            </div>
          </div>
          <input
            type="text"
            placeholder="https://your-gateway.example.com/v1/audio/transcriptions"
            value={compatibleSpeechEndpoint}
            onChange={(e) => handleCompatibleEndpointChange(e.target.value)}
            className={styles.input}
          />
          <div className={sharedStyles.setting_row}>
            <div className={sharedStyles.setting_label}>
              <div className={sharedStyles.setting_name}>{uiText.compatibleModel}</div>
              <div className={sharedStyles.setting_desc}>{uiText.compatibleModelDesc}</div>
            </div>
          </div>
          <input
            type="text"
            placeholder="whisper-1"
            value={compatibleSpeechModel}
            onChange={(e) => handleCompatibleModelChange(e.target.value)}
            className={styles.input}
          />
        </div>
      )}

      <div className={styles.providers_hint}>{uiText.apiProvidersDesc}</div>

      <div className={styles.provider_grid}>
        {AI_PROVIDERS.map((provider) => {
          const isSaved = savedProviderId === provider.id;
          const isUnchanged = (providerKeys[provider.id] ?? '').trim() === storedProviderKeysSnapshot[provider.id];

          return (
            <div key={provider.id} className={styles.provider_card}>
              <div className={styles.provider_card_header}>
                <div className={styles.provider_title_group}>
                  <div className={styles.provider_icon_wrap}>{renderProviderIcon(provider)}</div>
                  <div className={styles.provider_meta}>
                    <div className={styles.provider_name}>{provider.name}</div>
                    <div className={styles.provider_subtitle}>
                      {provider.supportsSpeech ? uiText.speechProvider : uiText.providerKeyDesc}
                    </div>
                  </div>
                </div>
                {provider.dashboardUrl && (
                  <button
                    type="button"
                    className={styles.provider_link_button}
                    onClick={() => void handleOpenProviderDashboard(provider.dashboardUrl)}
                  >
                    {uiText.providerDashboard}
                  </button>
                )}
              </div>

              <div className={styles.input_row}>
                <input
                  type="password"
                  placeholder={provider.keyPlaceholder}
                  value={providerKeys[provider.id]}
                  onChange={(e) => handleProviderKeyChange(provider.id, e.target.value)}
                  className={styles.input}
                  onKeyDown={(e) => e.key === 'Enter' && handleSaveProviderKey(provider.id)}
                />
                <button
                  type="button"
                  className={[
                    styles.save_btn,
                    isUnchanged ? styles.save_btn_disabled : '',
                    isSaved ? styles.save_btn_saved : '',
                  ].filter(Boolean).join(' ')}
                  disabled={isUnchanged}
                  onClick={() => handleSaveProviderKey(provider.id)}
                >
                  {isSaved ? uiText.saved : isUnchanged ? uiText.noChanges : uiText.save}
                </button>
              </div>
            </div>
          );
        })}
      </div>

      {apiUsageStats.totalRequests > 0 && (
        <div className={styles.stats_container}>
          <div className={styles.stats_header}>
            <TrendingUp size={14} className={styles.stats_icon} />
            <span className={styles.stats_title}>{uiText.usageStats}</span>
          </div>
          <div className={styles.stats_grid}>
            <div className={styles.stat_item}>
              <div className={styles.stat_value}>{apiUsageStats.totalRequests}</div>
              <div className={styles.stat_label}>{uiText.requests}</div>
            </div>
            <div className={styles.stat_item}>
              <div className={styles.stat_value}>{apiUsageStats.totalMinutes.toFixed(1)}</div>
              <div className={styles.stat_label}>{uiText.minutes}</div>
            </div>
            <div className={styles.stat_item}>
              <div className={styles.stat_value}>${apiUsageStats.totalCost.toFixed(4)}</div>
              <div className={styles.stat_label}>{uiText.spent}</div>
            </div>
          </div>
          <div className={styles.stats_note}>{uiText.pricingNote}</div>
          {apiUsageEntries.length > 0 && (
            <div className={styles.usage_breakdown}>
              <div className={styles.usage_breakdown_title}>{uiText.usageBreakdown}</div>
              <div className={styles.usage_breakdown_list}>
                {apiUsageEntries.map((entry) => (
                  <div key={`${entry.providerLabel}:${entry.model}`} className={styles.usage_breakdown_item}>
                    <div className={styles.usage_breakdown_row}>
                      <span className={styles.usage_breakdown_provider}>{entry.providerLabel}</span>
                      <span className={styles.usage_breakdown_model}>{entry.model}</span>
                    </div>
                    <div className={styles.usage_breakdown_meta}>
                      {entry.totalRequests} {uiText.requests} • {entry.totalMinutes.toFixed(1)} {uiText.minutes} • ${entry.totalCost.toFixed(4)}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}
          <button className={styles.reset_btn} onClick={resetStats}>
            {uiText.resetStats}
          </button>
        </div>
      )}
    </>
  );
}
