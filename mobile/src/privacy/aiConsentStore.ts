import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';

const AI_CONSENT_KEY = 'dashi.googleGeminiConsent.v1';

export async function hasAiConsent(): Promise<boolean> {
  const value = Platform.OS === 'web'
    ? webStorage()?.getItem(AI_CONSENT_KEY)
    : await SecureStore.getItemAsync(AI_CONSENT_KEY);

  return value === 'granted';
}

export async function saveAiConsent(): Promise<void> {
  if (Platform.OS === 'web') {
    webStorage()?.setItem(AI_CONSENT_KEY, 'granted');
    return;
  }

  await SecureStore.setItemAsync(AI_CONSENT_KEY, 'granted');
}

function webStorage(): Storage | null {
  if (typeof window === 'undefined') return null;
  return window.localStorage;
}
