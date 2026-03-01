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
    return getBrowserAuthBridgeUrl() ?? TAURI_DEEP_LINK_URL;
  }

  return `${window.location.origin}${window.location.pathname}`;
}

function getBrowserAuthBridgeUrl(): string | null {
  if (authBridgeUrl) {
    return authBridgeUrl;
  }

  if (typeof window !== 'undefined' && /^https?:/i.test(window.location.origin)) {
    const url = new URL(`${window.location.origin}/auth-complete.html`);
    if (url.hostname === 'localhost') {
      url.hostname = '127.0.0.1';
    }
    return url.toString();
  }

  return null;
}

export function isTauriApp(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}
