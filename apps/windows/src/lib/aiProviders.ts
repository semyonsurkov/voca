export type AIProviderId =
  | 'openai'
  | 'groq'
  | 'openrouter'
  | 'anthropic'
  | 'gemini'
  | 'mistral'
  | 'together'
  | 'deepinfra'
  | 'fireworks';

export type SpeechProviderId = 'openai' | 'groq' | 'openrouter';
export type BuiltInSpeechProviderId = Exclude<SpeechProviderId, 'openrouter'>;
export type SpeechProfileId =
  | 'groq:whisper-large-v3-turbo'
  | 'groq:whisper-large-v3'
  | 'openai:whisper-1'
  | 'openrouter:custom';

export interface AIProviderDefinition {
  id: AIProviderId;
  name: string;
  keyPlaceholder: string;
  dashboardUrl?: string;
  supportsSpeech: boolean;
}

export interface SpeechProviderDefinition {
  id: SpeechProviderId;
  name: string;
  description: string;
}

export interface SpeechModelOption {
  value: string;
  label: string;
  description?: string;
}

export interface SpeechProfileOption {
  id: SpeechProfileId;
  providerId: SpeechProviderId;
  model: string;
  label: string;
}

export interface SpeechProviderConfig {
  profileId: SpeechProfileId;
  id: SpeechProviderId;
  label: string;
  apiKey: string;
  endpoint: string;
  model: string;
  estimatedPricePerMinute: number | null;
}

export interface SpeechRateLimitSnapshot {
  providerId: SpeechProviderId;
  profileId: SpeechProfileId;
  remainingRequests: string | null;
  limitRequests: string | null;
  resetRequests: string | null;
  remainingTokens: string | null;
  updatedAt: string;
}

const PROVIDER_KEYS_STORAGE_KEY = 'ai_provider_keys';
const ACTIVE_SPEECH_PROVIDER_STORAGE_KEY = 'active_speech_provider';
const COMPATIBLE_SPEECH_ENDPOINT_STORAGE_KEY = 'compatible_speech_endpoint';
const COMPATIBLE_SPEECH_MODEL_STORAGE_KEY = 'compatible_speech_model';
const OPENAI_SPEECH_MODEL_STORAGE_KEY = 'openai_speech_model';
const GROQ_SPEECH_MODEL_STORAGE_KEY = 'groq_speech_model';
const SELECTED_SPEECH_PROFILE_STORAGE_KEY = 'selected_speech_profile';
const SPEECH_RATE_LIMIT_STORAGE_KEY = 'speech_rate_limit_snapshot';

const DEFAULT_COMPATIBLE_SPEECH_MODEL = 'whisper-1';
const DEFAULT_OPENAI_SPEECH_MODEL = 'whisper-1';
const DEFAULT_GROQ_SPEECH_MODEL = 'whisper-large-v3-turbo';

export const AI_PROVIDERS: AIProviderDefinition[] = [
  {
    id: 'openai',
    name: 'OpenAI',
    keyPlaceholder: 'sk-...',
    dashboardUrl: 'https://platform.openai.com/api-keys',
    supportsSpeech: true,
  },
  {
    id: 'groq',
    name: 'Groq',
    keyPlaceholder: 'gsk_...',
    dashboardUrl: 'https://console.groq.com/',
    supportsSpeech: true,
  },
  {
    id: 'openrouter',
    name: 'OpenRouter',
    keyPlaceholder: 'sk-or-...',
    dashboardUrl: 'https://openrouter.ai/',
    supportsSpeech: true,
  },
  {
    id: 'anthropic',
    name: 'Anthropic',
    keyPlaceholder: 'sk-ant-...',
    dashboardUrl: 'https://console.anthropic.com/',
    supportsSpeech: false,
  },
  {
    id: 'gemini',
    name: 'Google Gemini',
    keyPlaceholder: 'AIza...',
    dashboardUrl: 'https://aistudio.google.com/',
    supportsSpeech: false,
  },
  {
    id: 'mistral',
    name: 'Mistral',
    keyPlaceholder: 'mistral-...',
    dashboardUrl: 'https://console.mistral.ai/',
    supportsSpeech: false,
  },
  {
    id: 'together',
    name: 'Together',
    keyPlaceholder: 'together-...',
    dashboardUrl: 'https://api.together.xyz/',
    supportsSpeech: false,
  },
  {
    id: 'deepinfra',
    name: 'DeepInfra',
    keyPlaceholder: 'di_...',
    dashboardUrl: 'https://deepinfra.com/',
    supportsSpeech: false,
  },
  {
    id: 'fireworks',
    name: 'Fireworks',
    keyPlaceholder: 'fw_...',
    dashboardUrl: 'https://fireworks.ai/',
    supportsSpeech: false,
  },
];

export const SPEECH_PROVIDERS: SpeechProviderDefinition[] = [
  {
    id: 'openai',
    name: 'OpenAI',
    description: 'Official Whisper API',
  },
  {
    id: 'groq',
    name: 'Groq',
    description: 'Fast Whisper-compatible endpoint',
  },
  {
    id: 'openrouter',
    name: 'OpenRouter / Gateway',
    description: 'OpenRouter or any OpenAI-style gateway',
  },
];

export const SPEECH_PROVIDER_MODELS: Record<BuiltInSpeechProviderId, SpeechModelOption[]> = {
  openai: [
    {
      value: 'whisper-1',
      label: 'whisper-1',
      description: 'OpenAI Whisper',
    },
  ],
  groq: [
    {
      value: 'whisper-large-v3-turbo',
      label: 'whisper-large-v3-turbo',
      description: 'Fast default',
    },
    {
      value: 'whisper-large-v3',
      label: 'whisper-large-v3',
      description: 'Higher quality',
    },
  ],
};

export const SPEECH_PROFILE_OPTIONS: SpeechProfileOption[] = [
  {
    id: 'groq:whisper-large-v3-turbo',
    providerId: 'groq',
    model: 'whisper-large-v3-turbo',
    label: 'Groq · whisper-large-v3-turbo (Recommended)',
  },
  {
    id: 'groq:whisper-large-v3',
    providerId: 'groq',
    model: 'whisper-large-v3',
    label: 'Groq · whisper-large-v3',
  },
  {
    id: 'openai:whisper-1',
    providerId: 'openai',
    model: 'whisper-1',
    label: 'OpenAI · whisper-1',
  },
  {
    id: 'openrouter:custom',
    providerId: 'openrouter',
    model: 'whisper-1',
    label: 'OpenRouter / Gateway · custom model',
  },
];

type ProviderKeyMap = Record<AIProviderId, string>;

function createEmptyProviderKeyMap(): ProviderKeyMap {
  return {
    openai: '',
    groq: '',
    openrouter: '',
    anthropic: '',
    gemini: '',
    mistral: '',
    together: '',
    deepinfra: '',
    fireworks: '',
  };
}

function canUseStorage(): boolean {
  return typeof window !== 'undefined' && typeof localStorage !== 'undefined';
}

function readStoredProviderKeys(): ProviderKeyMap {
  const defaults = createEmptyProviderKeyMap();
  if (!canUseStorage()) {
    return defaults;
  }

  try {
    const parsed = JSON.parse(localStorage.getItem(PROVIDER_KEYS_STORAGE_KEY) ?? '{}') as Partial<ProviderKeyMap>;
    const merged = { ...defaults, ...parsed };
    const legacyOpenAIKey = localStorage.getItem('openai_api_key') ?? '';
    if (!merged.openai && legacyOpenAIKey) {
      merged.openai = legacyOpenAIKey;
    }
    return merged;
  } catch {
    return defaults;
  }
}

function persistProviderKeys(keys: ProviderKeyMap) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(PROVIDER_KEYS_STORAGE_KEY, JSON.stringify(keys));
  if (keys.openai) {
    localStorage.setItem('openai_api_key', keys.openai);
  } else {
    localStorage.removeItem('openai_api_key');
  }
}

export function getStoredProviderKeys(): ProviderKeyMap {
  return readStoredProviderKeys();
}

export function getStoredProviderKey(providerId: AIProviderId): string {
  return readStoredProviderKeys()[providerId];
}

export function setStoredProviderKey(providerId: AIProviderId, value: string) {
  const next = readStoredProviderKeys();
  next[providerId] = value.trim();
  persistProviderKeys(next);
}

export function getActiveSpeechProvider(): SpeechProviderId {
  if (!canUseStorage()) {
    return 'openai';
  }

  const stored = localStorage.getItem(ACTIVE_SPEECH_PROVIDER_STORAGE_KEY);
  return stored === 'groq' || stored === 'openrouter' ? stored : 'openai';
}

export function setActiveSpeechProvider(providerId: SpeechProviderId) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(ACTIVE_SPEECH_PROVIDER_STORAGE_KEY, providerId);
}

export function getStoredSpeechProfile(): SpeechProfileId {
  if (!canUseStorage()) {
    return 'groq:whisper-large-v3-turbo';
  }

  const stored = localStorage.getItem(SELECTED_SPEECH_PROFILE_STORAGE_KEY);
  const isValid = SPEECH_PROFILE_OPTIONS.some((option) => option.id === stored);
  return isValid ? (stored as SpeechProfileId) : 'groq:whisper-large-v3-turbo';
}

export function setStoredSpeechProfile(profileId: SpeechProfileId) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(SELECTED_SPEECH_PROFILE_STORAGE_KEY, profileId);
}

export function getStoredSpeechRateLimitSnapshot(): SpeechRateLimitSnapshot | null {
  if (!canUseStorage()) {
    return null;
  }

  try {
    const parsed = JSON.parse(localStorage.getItem(SPEECH_RATE_LIMIT_STORAGE_KEY) ?? 'null') as SpeechRateLimitSnapshot | null;
    if (!parsed || !parsed.profileId || !parsed.providerId) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function setStoredSpeechRateLimitSnapshot(snapshot: SpeechRateLimitSnapshot) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(SPEECH_RATE_LIMIT_STORAGE_KEY, JSON.stringify(snapshot));
}

export function getSpeechProfileOptions(providerKeys = readStoredProviderKeys()): SpeechProfileOption[] {
  const configured = SPEECH_PROFILE_OPTIONS.filter((option) => Boolean(providerKeys[option.providerId]));
  return configured.length > 0 ? configured : SPEECH_PROFILE_OPTIONS;
}

export function getStoredSpeechModel(providerId: BuiltInSpeechProviderId): string {
  if (!canUseStorage()) {
    return providerId === 'groq' ? DEFAULT_GROQ_SPEECH_MODEL : DEFAULT_OPENAI_SPEECH_MODEL;
  }

  const storageKey =
    providerId === 'groq' ? GROQ_SPEECH_MODEL_STORAGE_KEY : OPENAI_SPEECH_MODEL_STORAGE_KEY;
  const fallback =
    providerId === 'groq' ? DEFAULT_GROQ_SPEECH_MODEL : DEFAULT_OPENAI_SPEECH_MODEL;
  const stored = (localStorage.getItem(storageKey) ?? fallback).trim() || fallback;
  const allowed = SPEECH_PROVIDER_MODELS[providerId].some((model) => model.value === stored);
  return allowed ? stored : fallback;
}

export function setStoredSpeechModel(providerId: BuiltInSpeechProviderId, value: string) {
  if (!canUseStorage()) {
    return;
  }

  const storageKey =
    providerId === 'groq' ? GROQ_SPEECH_MODEL_STORAGE_KEY : OPENAI_SPEECH_MODEL_STORAGE_KEY;
  const fallback =
    providerId === 'groq' ? DEFAULT_GROQ_SPEECH_MODEL : DEFAULT_OPENAI_SPEECH_MODEL;
  const allowed = SPEECH_PROVIDER_MODELS[providerId].some((model) => model.value === value);
  localStorage.setItem(storageKey, allowed ? value : fallback);
}

export function getCompatibleSpeechEndpoint(): string {
  if (!canUseStorage()) {
    return '';
  }

  return (localStorage.getItem(COMPATIBLE_SPEECH_ENDPOINT_STORAGE_KEY) ?? '').trim();
}

export function setCompatibleSpeechEndpoint(value: string) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(COMPATIBLE_SPEECH_ENDPOINT_STORAGE_KEY, value.trim());
}

export function getCompatibleSpeechModel(): string {
  if (!canUseStorage()) {
    return DEFAULT_COMPATIBLE_SPEECH_MODEL;
  }

  return (localStorage.getItem(COMPATIBLE_SPEECH_MODEL_STORAGE_KEY) ?? DEFAULT_COMPATIBLE_SPEECH_MODEL).trim() || DEFAULT_COMPATIBLE_SPEECH_MODEL;
}

export function setCompatibleSpeechModel(value: string) {
  if (!canUseStorage()) {
    return;
  }

  localStorage.setItem(COMPATIBLE_SPEECH_MODEL_STORAGE_KEY, value.trim() || DEFAULT_COMPATIBLE_SPEECH_MODEL);
}

export function getActiveSpeechProviderConfig(): SpeechProviderConfig {
  const providerId = getActiveSpeechProvider();
  const providerKeys = readStoredProviderKeys();

  if (providerId === 'groq') {
    return {
      profileId: 'groq:whisper-large-v3-turbo',
      id: 'groq',
      label: 'Groq',
      apiKey: providerKeys.groq,
      endpoint: 'https://api.groq.com/openai/v1/audio/transcriptions',
      model: getStoredSpeechModel('groq'),
      estimatedPricePerMinute: null,
    };
  }

  if (providerId === 'openrouter') {
    return {
      profileId: 'openrouter:custom',
      id: 'openrouter',
      label: 'OpenRouter / Gateway',
      apiKey: providerKeys.openrouter,
      endpoint: getCompatibleSpeechEndpoint(),
      model: getCompatibleSpeechModel(),
      estimatedPricePerMinute: null,
    };
  }

  return {
    profileId: 'openai:whisper-1',
    id: 'openai',
    label: 'OpenAI',
    apiKey: providerKeys.openai,
    endpoint: 'https://api.openai.com/v1/audio/transcriptions',
    model: getStoredSpeechModel('openai'),
    estimatedPricePerMinute: 0.006,
  };
}

export function getSelectedSpeechProfileConfig(): SpeechProviderConfig {
  const providerKeys = readStoredProviderKeys();
  const allowedProfiles = getSpeechProfileOptions(providerKeys);
  const selectedProfileId = getStoredSpeechProfile();
  const selectedProfile =
    allowedProfiles.find((option) => option.id === selectedProfileId) ?? allowedProfiles[0] ?? SPEECH_PROFILE_OPTIONS[0];

  if (selectedProfile.providerId === 'groq') {
    return {
      profileId: selectedProfile.id,
      id: 'groq',
      label: 'Groq',
      apiKey: providerKeys.groq,
      endpoint: 'https://api.groq.com/openai/v1/audio/transcriptions',
      model: selectedProfile.model,
      estimatedPricePerMinute: null,
    };
  }

  if (selectedProfile.providerId === 'openrouter') {
    return {
      profileId: selectedProfile.id,
      id: 'openrouter',
      label: 'OpenRouter / Gateway',
      apiKey: providerKeys.openrouter,
      endpoint: getCompatibleSpeechEndpoint(),
      model: getCompatibleSpeechModel(),
      estimatedPricePerMinute: null,
    };
  }

  return {
    profileId: selectedProfile.id,
    id: 'openai',
    label: 'OpenAI',
    apiKey: providerKeys.openai,
    endpoint: 'https://api.openai.com/v1/audio/transcriptions',
    model: selectedProfile.model,
    estimatedPricePerMinute: 0.006,
  };
}
