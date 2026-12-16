import { router, useLocalSearchParams } from 'expo-router';
import { ChevronLeft, MailCheck } from 'lucide-react-native';
import { StyleSheet, Text, View } from 'react-native';
import { Button } from '@/components/Button';
import { t } from '@/i18n';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';

export default function PendingConfirmationScreen() {
  const { email } = useLocalSearchParams<{ email?: string }>();

  return (
    <View style={styles.screen}>
      <View style={styles.content}>
        <View style={styles.iconWrap}>
          <MailCheck color={colors.accent} size={30} />
        </View>
        <Text style={styles.kicker}>{t('common.brand')}</Text>
        <Text style={styles.title}>{t('auth.pending.title')}</Text>
        <Text style={styles.body}>
          {email ? t('auth.pending.bodyWithEmail', { email }) : t('auth.pending.body')}
        </Text>
        <Button
          icon={<ChevronLeft color={colors.surface} size={20} />}
          label={t('auth.signup.backToSignIn')}
          onPress={() => router.replace('/(auth)/login')}
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: {
    alignItems: 'center',
    flex: 1,
    backgroundColor: colors.background,
    justifyContent: 'center',
    padding: spacing.xl,
  },
  content: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.xl,
    borderWidth: 1,
    justifyContent: 'center',
    gap: spacing.lg,
    maxWidth: layout.authMaxWidth,
    padding: spacing.xl,
    width: '100%',
  },
  iconWrap: {
    alignItems: 'center',
    backgroundColor: colors.accentSoft,
    borderRadius: radii.pill,
    height: 64,
    justifyContent: 'center',
    width: 64,
  },
  kicker: {
    ...typography.label,
    color: colors.accent,
  },
  title: {
    ...typography.hero,
    color: colors.text,
  },
  body: {
    ...typography.body,
    color: colors.textMuted,
  },
});
