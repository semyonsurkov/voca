import {
  createContext,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { getCurrent, onOpenUrl, register } from '@tauri-apps/plugin-deep-link';
import { openUrl } from '@tauri-apps/plugin-opener';
import { getAuthRedirectUrl, getSupabaseClient, isSupabaseConfigured, isTauriApp } from '../lib/supabase';
import {
  getLocalHistoryImportSnapshot,
  getPendingLocalHistoryImportCount,
  syncLocalHistoryToCloud,
} from '../lib/transcriptHistory';

type OAuthProvider = 'google' | 'github';
type AuthMode = 'account' | 'local';

const AUTH_MODE_STORAGE_KEY = 'voca_auth_mode';
const LOCAL_HISTORY_IMPORT_SKIPPED_PREFIX = 'voca_local_history_import_skipped:';

function readStoredAuthMode(): AuthMode {
  const stored = localStorage.getItem(AUTH_MODE_STORAGE_KEY);
  return stored === 'local' ? 'local' : 'account';
}

function persistAuthMode(mode: AuthMode) {
  localStorage.setItem(AUTH_MODE_STORAGE_KEY, mode);
}

function getLocalImportSkippedKey(userId: string) {
  return `${LOCAL_HISTORY_IMPORT_SKIPPED_PREFIX}${userId}`;
}

function readSkippedLocalImportSignature(userId: string) {
  return localStorage.getItem(getLocalImportSkippedKey(userId));
}

function persistSkippedLocalImportSignature(userId: string, signature: string) {
  localStorage.setItem(getLocalImportSkippedKey(userId), `skip:${signature}`);
}

interface AuthContextValue {
  session: Session | null;
  user: User | null;
  mode: AuthMode;
  isReady: boolean;
  isConfigured: boolean;
  error: string | null;
  pendingLocalImportCount: number;
  isImportingLocalHistory: boolean;
  clearError: () => void;
  continueLocally: () => void;
  useAccountMode: () => void;
  syncLocalHistoryIntoAccount: () => Promise<void>;
  dismissLocalHistoryImport: () => void;
  signInWithProvider: (provider: OAuthProvider) => Promise<boolean>;
  signInWithEmail: (email: string) => Promise<boolean>;
  signInWithPassword: (email: string, password: string) => Promise<boolean>;
  signUpWithPassword: (email: string, password: string) => Promise<boolean>;
  signOut: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [user, setUser] = useState<User | null>(null);
  const [mode, setMode] = useState<AuthMode>(() => readStoredAuthMode());
  const [isReady, setIsReady] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [pendingLocalImportCount, setPendingLocalImportCount] = useState(0);
  const [isImportingLocalHistory, setIsImportingLocalHistory] = useState(false);

  useEffect(() => {
    if (!user) {
      setPendingLocalImportCount(0);
      setIsImportingLocalHistory(false);
      return;
    }

    const snapshot = getLocalHistoryImportSnapshot();
    if (!snapshot.signature || snapshot.count === 0) {
      setPendingLocalImportCount(0);
      return;
    }

    const skippedSignature = readSkippedLocalImportSignature(user.id);
    if (skippedSignature === `skip:${snapshot.signature}`) {
      setPendingLocalImportCount(0);
      return;
    }

    let cancelled = false;

    void getPendingLocalHistoryImportCount()
      .then((count) => {
        if (!cancelled) {
          setPendingLocalImportCount(count);
        }
      })
      .catch((importError) => {
        console.error('Failed to check local import state:', importError);
        if (!cancelled) {
          setPendingLocalImportCount(snapshot.count);
        }
      });

    return () => {
      cancelled = true;
    };
  }, [user]);

  useEffect(() => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      setIsReady(true);
      return;
    }

    let disposed = false;

    supabase.auth.getSession().then(({ data, error: sessionError }) => {
      if (disposed) {
        return;
      }

      if (sessionError) {
        setError(sessionError.message);
      }

      setSession(data.session);
      setUser(data.session?.user ?? null);
      if (data.session?.user) {
        setMode('account');
        persistAuthMode('account');
      }
      setIsReady(true);
    });

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((_event, nextSession) => {
      setSession(nextSession);
      setUser(nextSession?.user ?? null);
      if (nextSession?.user) {
        setMode('account');
        persistAuthMode('account');
      }
      setIsReady(true);
      setError(null);
    });

    return () => {
      disposed = true;
      subscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    const supabase = getSupabaseClient();
    if (!supabase || !isTauriApp()) {
      return;
    }

    let disposed = false;
    let unlisten: (() => void) | undefined;
    const processedCallbackUrls = new Set<string>();

    const consumeAuthCallbackUrl = async (url: string) => {
      if (!url.startsWith('voca://auth-callback')) {
        return;
      }

      if (processedCallbackUrls.has(url)) {
        return;
      }
      processedCallbackUrls.add(url);

      try {
        const parsed = new URL(url);
        const callbackError =
          parsed.searchParams.get('error_description') ??
          parsed.searchParams.get('error');

        if (callbackError) {
          setError(callbackError);
          return;
        }

        const code = parsed.searchParams.get('code');

        if (code) {
          const { error } = await supabase.auth.exchangeCodeForSession(code);
          if (error) {
            setError(error.message);
          }
          return;
        }

        const hashParams = new URLSearchParams(parsed.hash.startsWith('#') ? parsed.hash.slice(1) : parsed.hash);
        const accessToken = hashParams.get('access_token');
        const refreshToken = hashParams.get('refresh_token');

        if (accessToken && refreshToken) {
          const { error } = await supabase.auth.setSession({
            access_token: accessToken,
            refresh_token: refreshToken,
          });

          if (error) {
            setError(error.message);
          }
        }
      } catch (error) {
        setError(error instanceof Error ? error.message : String(error));
      }
    };

    register('voca').catch((error) => {
      console.error('Failed to register deep link handler:', error);
      setError(error instanceof Error ? error.message : String(error));
    });

    getCurrent()
      .then((urls) => Promise.all((urls ?? []).map(consumeAuthCallbackUrl)))
      .catch(() => {
        // Ignore if the app was not opened by a deep link.
      });

    onOpenUrl((urls) => {
      if (disposed) {
        return;
      }

      void Promise.all(urls.map(consumeAuthCallbackUrl));
    })
      .then((fn) => {
        if (disposed) {
          fn();
        } else {
          unlisten = fn;
        }
      })
      .catch(() => {
        // On some runtimes this needs single-instance support; ignore if unavailable.
      });

    return () => {
      disposed = true;
      unlisten?.();
    };
  }, []);

  const signInWithProvider = async (provider: OAuthProvider) => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return false;
    }

    setMode('account');
    persistAuthMode('account');
    setError(null);

    const signInPayload = {
      provider,
      options: {
        redirectTo: getAuthRedirectUrl(),
        queryParams: provider === 'google' ? { prompt: 'select_account' } : undefined,
        skipBrowserRedirect: isTauriApp(),
      },
    } as any;

    const { data, error: authError } = await supabase.auth.signInWithOAuth(signInPayload);

    if (authError) {
      setError(authError.message);
      return false;
    }

    if (isTauriApp() && data?.url) {
      try {
        await openUrl(data.url);
      } catch (error) {
        setError(error instanceof Error ? error.message : String(error));
        return false;
      }
    }

    return true;
  };

  const signInWithEmail = async (email: string) => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return false;
    }

    setMode('account');
    persistAuthMode('account');
    setError(null);

    const { error: authError } = await supabase.auth.signInWithOtp({
      email,
      options: {
        emailRedirectTo: getAuthRedirectUrl(),
        shouldCreateUser: true,
      },
    });

    if (authError) {
      setError(authError.message);
      return false;
    }

    return true;
  };

  const signInWithPassword = async (email: string, password: string) => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return false;
    }

    setMode('account');
    persistAuthMode('account');
    setError(null);

    const { error: authError } = await supabase.auth.signInWithPassword({
      email,
      password,
    });

    if (authError) {
      setError(authError.message);
      return false;
    }

    return true;
  };

  const signUpWithPassword = async (email: string, password: string) => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return false;
    }

    setMode('account');
    persistAuthMode('account');
    setError(null);

    const { error: authError } = await supabase.auth.signUp({
      email,
      password,
      options: {
        emailRedirectTo: getAuthRedirectUrl(),
      },
    });

    if (authError) {
      setError(authError.message);
      return false;
    }

    return true;
  };

  const signOut = async () => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return;
    }

    const { error: authError } = await supabase.auth.signOut();
    if (authError) {
      setError(authError.message);
    }
  };

  const syncLocalHistoryIntoAccount = async () => {
    if (!user) {
      return;
    }

    const snapshot = getLocalHistoryImportSnapshot();
    if (!snapshot.signature || snapshot.count === 0) {
      setPendingLocalImportCount(0);
      return;
    }

    setIsImportingLocalHistory(true);
    setError(null);

    try {
      const { syncedCount, failedCount } = await syncLocalHistoryToCloud();
      const remainingCount = await getPendingLocalHistoryImportCount();
      setPendingLocalImportCount(remainingCount);

      if (syncedCount > 0) {
        console.log(`✅ Synced ${syncedCount} local entries to cloud`);
      }

      if (failedCount > 0) {
        setError(
          failedCount === 1
            ? 'Не удалось перенести 1 локальную запись. Попробуйте ещё раз.'
            : `Не удалось перенести ${failedCount} локальных записей. Попробуйте ещё раз.`,
        );
      }
    } catch (syncError) {
      const message =
        syncError instanceof Error ? syncError.message : String(syncError);
      setError(message);
    } finally {
      setIsImportingLocalHistory(false);
    }
  };

  const dismissLocalHistoryImport = () => {
    if (!user) {
      return;
    }

    const snapshot = getLocalHistoryImportSnapshot();
    if (snapshot.signature) {
      persistSkippedLocalImportSignature(user.id, snapshot.signature);
    }

    setPendingLocalImportCount(0);
    setError(null);
  };

  return (
    <AuthContext.Provider
      value={{
        session,
        user,
        mode,
        isReady,
        isConfigured: isSupabaseConfigured(),
        error,
        pendingLocalImportCount,
        isImportingLocalHistory,
        clearError: () => setError(null),
        continueLocally: () => {
          setMode('local');
          persistAuthMode('local');
          setError(null);
        },
        useAccountMode: () => {
          setMode('account');
          persistAuthMode('account');
          setError(null);
        },
        syncLocalHistoryIntoAccount,
        dismissLocalHistoryImport,
        signInWithProvider,
        signInWithEmail,
        signInWithPassword,
        signUpWithPassword,
        signOut,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth must be used within AuthProvider');
  }

  return context;
}
