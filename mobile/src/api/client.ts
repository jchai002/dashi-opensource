import { API_BASE_URL } from '@/config/env';
import { currentLocale, t } from '@/i18n';
import type { ApiErrorPayload, AppleLoginInput, AuthResponse, LoginInput, OAuthExchangeInput, SignupInput, SignupResponse } from './types';

type RequestOptions = {
  method?: 'GET' | 'POST' | 'PATCH' | 'DELETE';
  token?: string | null;
  body?: unknown;
};

type FormRequestOptions = {
  method?: 'POST' | 'PATCH';
  token?: string | null;
  body: FormData;
};

export class ApiRequestError extends Error {
  status: number;
  code: string;
  details?: Record<string, unknown>;

  constructor(status: number, code: string, message: string, details?: Record<string, unknown>) {
    super(message);
    this.name = 'ApiRequestError';
    this.status = status;
    this.code = code;
    this.details = details;
  }
}

export async function apiRequest<T>(path: string, options: RequestOptions = {}): Promise<T> {
  const headers: Record<string, string> = {
    Accept: 'application/json',
    'X-Locale': currentLocale,
  };

  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }

  if (options.token) {
    headers.Authorization = `Bearer ${options.token}`;
  }

  const response = await safeFetch(`${API_BASE_URL}${path}`, {
    method: options.method || 'GET',
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
  });

  const payload = await parseJson(response, path);

  if (!response.ok) {
    throw errorFromResponse(response.status, payload);
  }

  return payload as T;
}

export async function apiFormRequest<T>(path: string, options: FormRequestOptions): Promise<T> {
  const headers: Record<string, string> = {
    Accept: 'application/json',
    'X-Locale': currentLocale,
  };

  if (options.token) {
    headers.Authorization = `Bearer ${options.token}`;
  }

  const response = await safeFetch(`${API_BASE_URL}${path}`, {
    method: options.method || 'POST',
    headers,
    body: options.body,
  });

  const payload = await parseJson(response, path);

  if (!response.ok) {
    throw errorFromResponse(response.status, payload);
  }

  return payload as T;
}

export function login(input: LoginInput): Promise<AuthResponse> {
  return apiRequest<AuthResponse>('/api/mobile/v1/login', {
    method: 'POST',
    body: input,
  });
}

export function loginWithApple(input: AppleLoginInput): Promise<AuthResponse> {
  return apiRequest<AuthResponse>('/api/mobile/v1/login/apple', {
    method: 'POST',
    body: input,
  });
}

export function signup(input: SignupInput): Promise<SignupResponse> {
  return apiRequest<SignupResponse>('/api/mobile/v1/signup', {
    method: 'POST',
    body: input,
  });
}

export function restoreSession(token: string): Promise<AuthResponse> {
  return apiRequest<AuthResponse>('/api/mobile/v1/me', { token });
}

export function logout(token: string): Promise<{ status: 'logged_out' }> {
  return apiRequest<{ status: 'logged_out' }>('/api/mobile/v1/logout', {
    method: 'DELETE',
    token,
  });
}

export function oauthStartUrl(provider: 'google', redirectUri: string, deviceName?: string): string {
  const params = new URLSearchParams({ redirect_uri: redirectUri });
  if (deviceName) params.set('device_name', deviceName);

  return `${API_BASE_URL}/api/mobile/v1/oauth/${provider}/start?${params.toString()}`;
}

export function checkOAuthStart(provider: 'google', redirectUri: string): Promise<{ ok: true; provider: 'google' }> {
  const params = new URLSearchParams({ redirect_uri: redirectUri, check: '1' });
  return apiRequest<{ ok: true; provider: 'google' }>(`/api/mobile/v1/oauth/${provider}/start?${params.toString()}`);
}

export function exchangeOAuthCode(input: OAuthExchangeInput): Promise<AuthResponse> {
  return apiRequest<AuthResponse>('/api/mobile/v1/oauth/exchange', {
    method: 'POST',
    body: input,
  });
}

async function safeFetch(url: string, init: RequestInit): Promise<Response> {
  try {
    return await fetch(url, init);
  } catch {
    throw new ApiRequestError(0, 'network_error', t('errors.network'));
  }
}

async function parseJson(response: Response, path: string): Promise<unknown> {
  const text = await response.text();
  if (!text) {
    if (!response.ok) throw emptyResponseError(response, path);
    return null;
  }

  try {
    return JSON.parse(text);
  } catch {
    throw nonJsonResponseError(response, path, text);
  }
}

function errorFromResponse(status: number, payload: unknown): ApiRequestError {
  const parsed = payload as Partial<ApiErrorPayload> | null;
  const error = parsed?.error;

  return new ApiRequestError(
    status,
    error?.code || 'request_failed',
    error?.message || statusFallbackMessage(status),
    error?.details,
  );
}

function emptyResponseError(response: Response, path: string): ApiRequestError {
  if (response.status === 404 && path.startsWith('/api/mobile/')) {
    return new ApiRequestError(response.status, 'mobile_api_not_deployed', t('errors.mobileApiNotDeployed'));
  }

  return new ApiRequestError(response.status, 'empty_response', statusFallbackMessage(response.status));
}

function nonJsonResponseError(response: Response, path: string, body: string): ApiRequestError {
  if (response.status === 404 && path.startsWith('/api/mobile/')) {
    return new ApiRequestError(response.status, 'mobile_api_not_deployed', t('errors.mobileApiNotDeployed'));
  }

  if (response.status >= 500) {
    return new ApiRequestError(response.status, 'server_error', t('errors.server'));
  }

  if (looksLikeHtml(body)) {
    return new ApiRequestError(response.status, 'html_response', t('errors.htmlResponse'));
  }

  return new ApiRequestError(response.status, 'invalid_json', t('errors.invalidJson'));
}

function statusFallbackMessage(status: number): string {
  if (status === 401) return t('errors.unauthorized');
  if (status === 403) return t('errors.forbidden');
  if (status === 404) return t('errors.notFound');
  if (status === 422) return t('errors.validation');
  if (status >= 500) return t('errors.server');

  return t('errors.requestFailed');
}

function looksLikeHtml(body: string): boolean {
  return /<\s*(?:!doctype|html|body|head)\b/i.test(body);
}
