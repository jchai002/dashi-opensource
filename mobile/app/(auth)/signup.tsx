import { router } from 'expo-router';
import { ArrowRight, ChevronLeft } from 'lucide-react-native';
import { useState } from 'react';
import { Image, KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, View } from 'react-native';
import { ApiRequestError } from '@/api/client';
import { Button } from '@/components/Button';
import { FormField } from '@/components/FormField';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';

export default function SignupScreen() {
  const { signup } = useSession();
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [passwordConfirmation, setPasswordConfirmation] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const passwordMismatch = passwordConfirmation.length > 0 && password !== passwordConfirmation;
  const canSubmit = name.trim().length > 0 && email.trim().length > 0 && password.length >= 8 && !passwordMismatch;

  async function handleSubmit() {
    if (!canSubmit || submitting) return;

    setSubmitting(true);
    setError(null);

    try {
      await signup({
        name: name.trim(),
        email: email.trim(),
        password,
        password_confirmation: passwordConfirmation,
      });
      router.replace({ pathname: '/(auth)/pending-confirmation', params: { email: email.trim() } });
    } catch (requestError) {
      setError(messageFromError(requestError));
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <KeyboardAvoidingView behavior={Platform.select({ ios: 'padding', default: undefined })} style={styles.screen}>
      <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
        <View style={styles.header}>
          <View style={styles.brandMark}>
            <Image
              accessibilityIgnoresInvertColors
              resizeMode="contain"
              source={require('../../assets/dashi-logo.png')}
              style={styles.brandLogo}
            />
          </View>
          <Text style={styles.kicker}>{t('common.brand')}</Text>
          <Text style={styles.title}>{t('auth.signup.title')}</Text>
        </View>

        <View style={styles.form}>
          <FormField
            label={t('auth.signup.name.label')}
            onChangeText={setName}
            placeholder={t('auth.signup.name.placeholder')}
            textContentType="name"
            value={name}
          />
          <FormField
            autoCapitalize="none"
            keyboardType="email-address"
            label={t('auth.email.label')}
            onChangeText={setEmail}
            placeholder={t('auth.email.placeholder')}
            textContentType="emailAddress"
            value={email}
          />
          <FormField
            autoComplete="off"
            label={t('auth.password.label')}
            onChangeText={setPassword}
            placeholder={t('auth.signup.password.placeholder')}
            secureTextEntry
            value={password}
          />
          <FormField
            autoComplete="off"
            error={passwordMismatch ? t('auth.signup.passwordMismatch') : null}
            label={t('auth.signup.confirmPassword.label')}
            onChangeText={setPasswordConfirmation}
            placeholder={t('auth.signup.confirmPassword.placeholder')}
            secureTextEntry
            value={passwordConfirmation}
          />
          {error ? <Text style={styles.error}>{error}</Text> : null}
          <Button
            disabled={!canSubmit}
            icon={<ArrowRight color={colors.surface} size={20} />}
            label={t('auth.signup.submit')}
            loading={submitting}
            onPress={handleSubmit}
          />
          <Button
            icon={<ChevronLeft color={colors.accentPressed} size={20} />}
            label={t('auth.signup.backToSignIn')}
            onPress={() => router.back()}
            variant="secondary"
          />
        </View>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

function messageFromError(error: unknown): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return t('auth.signup.errorFallback');
}

const styles = StyleSheet.create({
  screen: {
    flex: 1,
    backgroundColor: colors.background,
  },
  content: {
    alignItems: 'center',
    flexGrow: 1,
    gap: spacing.xl,
    justifyContent: 'center',
    padding: spacing.xl,
  },
  header: {
    alignItems: 'center',
    gap: spacing.sm,
    maxWidth: layout.authMaxWidth,
    width: '100%',
  },
  brandMark: {
    alignItems: 'center',
    height: 74,
    justifyContent: 'center',
    marginBottom: spacing.sm,
    width: 74,
  },
  brandLogo: {
    height: '100%',
    width: '100%',
  },
  kicker: {
    ...typography.label,
    color: colors.accent,
  },
  title: {
    ...typography.hero,
    color: colors.text,
    textAlign: 'center',
  },
  form: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.xl,
    borderWidth: 1,
    gap: spacing.lg,
    maxWidth: layout.authMaxWidth,
    padding: spacing.xl,
    width: '100%',
  },
  error: {
    ...typography.small,
    color: colors.danger,
  },
});
