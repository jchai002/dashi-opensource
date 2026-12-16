import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';
import type { SupportedLocale } from './index';
import { supportedLocales } from './index';

const LOCALE_KEY = 'dashi.mobileLocale';

export async function getStoredLocale(): Promise<SupportedLocale | null> {
  const value = Platform.OS === 'web' ? webStorage()?.getItem(LOCALE_KEY) : await SecureStore.getItemAsync(LOCALE_KEY);
  return isSupportedLocale(value) ? value : null;
}

export async function saveStoredLocale(locale: SupportedLocale): Promise<void> {
  if (Platform.OS === 'web') {
    webStorage()?.setItem(LOCALE_KEY, locale);
    return;
  }

  await SecureStore.setItemAsync(LOCALE_KEY, locale);
}

function isSupportedLocale(value: string | null | undefined): value is SupportedLocale {
  return supportedLocales.includes(value as SupportedLocale);
}

function webStorage(): Storage | null {
  if (typeof window === 'undefined') return null;
  return window.localStorage;
}
