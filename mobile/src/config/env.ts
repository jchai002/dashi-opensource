import Constants from 'expo-constants';
import { Platform } from 'react-native';

const configuredUrl =
  process.env.EXPO_PUBLIC_API_URL ||
  Constants.expoConfig?.extra?.apiUrl;

if (!configuredUrl) {
  throw new Error('Missing EXPO_PUBLIC_API_URL. Start Expo with npm run ios:local or npm run ios:prod.');
}

export const API_BASE_URL = normalizeApiUrl(configuredUrl);

export const deviceLabel =
  Platform.OS === 'ios'
    ? 'iPhone'
    : Platform.OS === 'android'
      ? 'Android'
      : 'Web';

function normalizeApiUrl(url: string): string {
  return url.replace(/\/+$/, '');
}
