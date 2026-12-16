import { Stack } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { AuthProvider } from '@/auth/AuthProvider';
import { I18nProvider, useAppLocale } from '@/i18n/I18nProvider';
import { colors } from '@/theme';

export default function RootLayout() {
  return (
    <I18nProvider>
      <AppShell />
    </I18nProvider>
  );
}

function AppShell() {
  const { locale } = useAppLocale();

  return (
    <AuthProvider>
      <StatusBar style="dark" />
      <Stack
        key={locale}
        screenOptions={{
          headerShown: false,
          contentStyle: { backgroundColor: colors.background },
        }}
      />
    </AuthProvider>
  );
}
