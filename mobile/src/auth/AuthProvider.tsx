import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import * as AppleAuthentication from 'expo-apple-authentication';
import { router } from 'expo-router';
import * as Linking from 'expo-linking';
import * as WebBrowser from 'expo-web-browser';
import { createContext, PropsWithChildren, useCallback, useEffect, useMemo, useState } from 'react';
import { ApiRequestError, checkOAuthStart, exchangeOAuthCode, login as loginRequest, loginWithApple as loginWithAppleRequest, logout as logoutRequest, oauthStartUrl, restoreSession, signup as signupRequest } from '@/api/client';
import type { AuthResponse, MobileProfile, SignupInput, SignupResponse } from '@/api/types';
import { deviceLabel } from '@/config/env';
import { t } from '@/i18n';
import { deleteStoredToken, getStoredToken, saveStoredToken } from './sessionStore';

WebBrowser.maybeCompleteAuthSession();

type AuthStatus = 'loading' | 'authenticated' | 'anonymous';

type LoginParams = {
  email: string;
  password: string;
};

type AuthContextValue = {
  status: AuthStatus;
  token: string | null;
  profile: MobileProfile | null;
  errorMessage: string | null;
  login: (params: LoginParams) => Promise<void>;
  loginWithApple: () => Promise<void>;
  loginWithGoogle: () => Promise<void>;
  signup: (params: SignupInput) => Promise<SignupResponse>;
  logout: () => Promise<void>;
  refreshProfile: () => Promise<void>;
  clearError: () => void;
};

export const AuthContext = createContext<AuthContextValue | null>(null);

const queryClient = new QueryClient();

export function AuthProvider({ children }: PropsWithChildren) {
  return (
    <QueryClientProvider client={queryClient}>
      <AuthStateProvider>{children}</AuthStateProvider>
    </QueryClientProvider>
  );
}

function AuthStateProvider({ children }: PropsWithChildren) {
  const [status, setStatus] = useState<AuthStatus>('loading');
  const [token, setToken] = useState<string | null>(null);
  const [profile, setProfile] = useState<MobileProfile | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const clearSession = useCallback(async () => {
    await deleteStoredToken();
    setToken(null);
    setProfile(null);
    setStatus('anonymous');
  }, []);

  const applyAuthResponse = useCallback(async (response: AuthResponse) => {
    if (response.token) {
      await saveStoredToken(response.token);
      setToken(response.token);
    }
    setProfile(response.profile);
    setStatus('authenticated');
  }, []);

  const restore = useCallback(async () => {
    setStatus('loading');
    const storedToken = await getStoredToken();

    if (!storedToken) {
      setStatus('anonymous');
      return;
    }

    try {
      const response = await restoreSession(storedToken);
      setToken(storedToken);
      setProfile(response.profile);
      setStatus('authenticated');
    } catch (error) {
      if (isUnauthorized(error)) {
        await clearSession();
      } else {
        setToken(storedToken);
        setErrorMessage(messageFromError(error));
        setStatus('authenticated');
      }
    }
  }, [clearSession]);

  useEffect(() => {
    void restore();
  }, [restore]);

  const login = useCallback(async (params: LoginParams) => {
    setErrorMessage(null);
    const response = await loginRequest({
      email: params.email,
      password: params.password,
      device_name: deviceLabel,
    });
    await applyAuthResponse(response);
    router.replace('/(app)');
  }, [applyAuthResponse]);

  const loginWithApple = useCallback(async () => {
    setErrorMessage(null);

    const available = await AppleAuthentication.isAvailableAsync();
    if (!available) {
      throw new Error(t('auth.apple.unavailable'));
    }

    try {
      const credential = await AppleAuthentication.signInAsync({
        requestedScopes: [
          AppleAuthentication.AppleAuthenticationScope.FULL_NAME,
          AppleAuthentication.AppleAuthenticationScope.EMAIL,
        ],
      });

      if (!credential.identityToken) {
        throw new Error(t('auth.apple.noToken'));
      }

      const response = await loginWithAppleRequest({
        identity_token: credential.identityToken,
        email: credential.email || undefined,
        user_identifier: credential.user,
        device_name: deviceLabel,
        full_name: {
          given_name: credential.fullName?.givenName || undefined,
          family_name: credential.fullName?.familyName || undefined,
          nickname: credential.fullName?.nickname || undefined,
        },
      });
      await applyAuthResponse(response);
      router.replace('/(app)');
    } catch (error) {
      if (isAppleCancellation(error)) {
        throw new Error(t('auth.apple.cancelled'));
      }
      throw error;
    }
  }, [applyAuthResponse]);

  const loginWithGoogle = useCallback(async () => {
    setErrorMessage(null);

    const redirectUri = Linking.createURL('oauth/callback');
    await checkOAuthStart('google', redirectUri);

    const result = await WebBrowser.openAuthSessionAsync(
      oauthStartUrl('google', redirectUri, deviceLabel),
      redirectUri,
    );

    if (result.type !== 'success') {
      throw new Error(t('auth.google.cancelled'));
    }

    const parsed = Linking.parse(result.url);
    const error = singleParam(parsed.queryParams?.error);
    if (error) {
      throw new Error(singleParam(parsed.queryParams?.message) || t('auth.google.failed'));
    }

    const code = singleParam(parsed.queryParams?.code);
    if (!code) {
      throw new Error(t('auth.google.noCode'));
    }

    const response = await exchangeOAuthCode({ code, device_name: deviceLabel });
    await applyAuthResponse(response);
    router.replace('/(app)');
  }, [applyAuthResponse]);

  const signup = useCallback(async (params: SignupInput) => {
    setErrorMessage(null);
    return signupRequest(params);
  }, []);

  const logout = useCallback(async () => {
    const activeToken = token;
    await clearSession();
    queryClient.clear();

    if (activeToken) {
      try {
        await logoutRequest(activeToken);
      } catch {
        // Local logout should still succeed if the token is already invalid server-side.
      }
    }

    router.replace('/(auth)/login');
  }, [clearSession, token]);

  const refreshProfile = useCallback(async () => {
    if (!token) return;

    try {
      const response = await restoreSession(token);
      setProfile(response.profile);
      setStatus('authenticated');
    } catch (error) {
      if (isUnauthorized(error)) {
        await clearSession();
      } else {
        setErrorMessage(messageFromError(error));
      }
    }
  }, [clearSession, token]);

  const value = useMemo<AuthContextValue>(() => ({
    status,
    token,
    profile,
    errorMessage,
    login,
    loginWithApple,
    loginWithGoogle,
    signup,
    logout,
    refreshProfile,
    clearError: () => setErrorMessage(null),
  }), [errorMessage, login, loginWithApple, loginWithGoogle, logout, profile, refreshProfile, signup, status, token]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

function isUnauthorized(error: unknown): boolean {
  return error instanceof ApiRequestError && error.status === 401;
}

function messageFromError(error: unknown): string {
  if (error instanceof Error) return error.message;
  return t('errors.generic');
}

function isAppleCancellation(error: unknown): boolean {
  return error instanceof Error && (error as { code?: string }).code === 'ERR_REQUEST_CANCELED';
}

function singleParam(value: string | string[] | undefined): string | undefined {
  if (Array.isArray(value)) return value[0];
  return value;
}
