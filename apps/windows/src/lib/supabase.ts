import { createClient, type SupabaseClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL?.trim();
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY?.trim();
const authBridgeUrl = import.meta.env.VITE_AUTH_BRIDGE_URL?.trim();
const isConfigured = Boolean(supabaseUrl && supabaseAnonKey);
const TAURI_DEEP_LINK_URL = 'voca://auth-callback';

const supabase = isConfigured
  ? createClient(supabaseUrl!, supabaseAnonKey!, {
      auth: {
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUrl: true,
        flowType: 'pkce',
      },
    })
  : null;

export function getSupabaseClient(): SupabaseClient | null {
  return supabase;
}

export function isSupabaseConfigured(): boolean {
  return isConfigured;
}

export function getAuthRedirectUrl(): string {
  if (isTauriApp()) {
    const browserBridgeUrl = getBrowserAuthBridgeUrl();
    if (browserBridgeUrl) {
      return browserBridgeUrl;
    }

    return TAURI_DEEP_LINK_URL;
  }

  return `${window.location.origin}${window.location.pathname}`;
}

function getBrowserAuthBridgeUrl(): string | null {
  if (authBridgeUrl) {
    if (isUsableBrowserBridgeUrl(authBridgeUrl)) {
      return authBridgeUrl;
    }

    return null;
  }

  if (typeof window !== 'undefined' && /^https?:/i.test(window.location.origin)) {
    const url = new URL(`${window.location.origin}/auth-complete.html`);
    if (url.hostname === 'localhost') {
      url.hostname = '127.0.0.1';
    }
    const candidateUrl = url.toString();
    if (isUsableBrowserBridgeUrl(candidateUrl)) {
      return candidateUrl;
    }
  }

  return null;
}

function isUsableBrowserBridgeUrl(value: string): boolean {
  try {
    const url = new URL(value);
    const isLoopbackHost =
      url.hostname === '127.0.0.1' ||
      url.hostname === 'localhost' ||
      url.hostname === '::1';

    if (isTauriApp() && !import.meta.env.DEV) {
      return url.protocol === 'https:' && !isLoopbackHost;
    }

    if (import.meta.env.DEV) {
      return url.protocol === 'http:' || url.protocol === 'https:';
    }

    return url.protocol === 'https:';
  } catch {
    return false;
  }
}

export function isTauriApp(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}
