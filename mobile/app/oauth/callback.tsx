import { router } from 'expo-router';
import { StyleSheet, Text, View } from 'react-native';
import { Button } from '@/components/Button';
import { t } from '@/i18n';
import { colors, spacing, typography } from '@/theme';

export default function OAuthCallbackScreen() {
  return (
    <View style={styles.screen}>
      <View style={styles.content}>
        <Text style={styles.title}>{t('oauthCallback.title')}</Text>
        <Text style={styles.body}>{t('oauthCallback.body')}</Text>
        <Button label={t('auth.signup.backToSignIn')} onPress={() => router.replace('/(auth)/login')} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: {
    flex: 1,
    backgroundColor: colors.background,
    padding: spacing.xl,
  },
  content: {
    flex: 1,
    justifyContent: 'center',
    gap: spacing.lg,
  },
  title: {
    ...typography.title,
    color: colors.text,
  },
  body: {
    ...typography.body,
    color: colors.textMuted,
  },
});
