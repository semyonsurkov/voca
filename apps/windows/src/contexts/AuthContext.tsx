import {
  createContext,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { getAuthRedirectUrl, getSupabaseClient, isSupabaseConfigured } from '../lib/supabase';
import { syncLocalHistoryToCloud } from '../lib/transcriptHistory';

type OAuthProvider = 'google' | 'apple';
type AuthMode = 'account' | 'local';

const AUTH_MODE_STORAGE_KEY = 'voca_auth_mode';

function readStoredAuthMode(): AuthMode {
  const stored = localStorage.getItem(AUTH_MODE_STORAGE_KEY);
  return stored === 'local' ? 'local' : 'account';
}

function persistAuthMode(mode: AuthMode) {
  localStorage.setItem(AUTH_MODE_STORAGE_KEY, mode);
}

interface AuthContextValue {
  session: Session | null;
  user: User | null;
  mode: AuthMode;
  isReady: boolean;
  isConfigured: boolean;
  error: string | null;
  clearError: () => void;
  continueLocally: () => void;
  useAccountMode: () => void;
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
  const [hasSyncedLocal, setHasSyncedLocal] = useState(false);

  // Синхронизация локальных записей при появлении пользователя
  useEffect(() => {
    if (!user || hasSyncedLocal) {
      return;
    }

    setHasSyncedLocal(true);
    syncLocalHistoryToCloud().then((count) => {
      if (count > 0) {
        console.log(`✅ Synced ${count} local entries to cloud`);
      }
    }).catch((err) => {
      console.error('Failed to sync local history:', err);
    });
  }, [user, hasSyncedLocal]);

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

  const signInWithProvider = async (provider: OAuthProvider) => {
    const supabase = getSupabaseClient();
    if (!supabase) {
      return false;
    }

    setMode('account');
    persistAuthMode('account');
    setError(null);

    const { error: authError } = await supabase.auth.signInWithOAuth({
      provider,
      options: {
        redirectTo: getAuthRedirectUrl(),
        queryParams: provider === 'google' ? { prompt: 'select_account' } : undefined,
      },
    });

    if (authError) {
      setError(authError.message);
      return false;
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

  return (
    <AuthContext.Provider
      value={{
        session,
        user,
        mode,
        isReady,
        isConfigured: isSupabaseConfigured(),
        error,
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
