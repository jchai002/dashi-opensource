import { Link } from 'expo-router';
import * as AppleAuthentication from 'expo-apple-authentication';
import { ArrowRight } from 'lucide-react-native';
import { useEffect, useState } from 'react';
import { ActivityIndicator, Image, KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import Svg, { Path } from 'react-native-svg';
import { ApiRequestError } from '@/api/client';
import { Button } from '@/components/Button';
import { FormField } from '@/components/FormField';
import { useSession } from '@/hooks/useSession';
import { isRTL, t } from '@/i18n';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';

export default function LoginScreen() {
  const { login, loginWithApple, loginWithGoogle } = useSession();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [appleAvailable, setAppleAvailable] = useState(false);
  const [appleSubmitting, setAppleSubmitting] = useState(false);
  const [oauthSubmitting, setOauthSubmitting] = useState(false);

  const canSubmit = email.trim().length > 0 && password.length >= 8;
  const socialSubmitting = appleSubmitting || oauthSubmitting;

  useEffect(() => {
    if (Platform.OS !== 'ios') return;

    AppleAuthentication.isAvailableAsync()
      .then(setAppleAvailable)
      .catch(() => setAppleAvailable(false));
  }, []);

  async function handleSubmit() {
    if (!canSubmit || submitting || socialSubmitting) return;

    setSubmitting(true);
    setError(null);

    try {
      await login({ email: email.trim(), password });
    } catch (requestError) {
      setError(messageFromError(requestError));
    } finally {
      setSubmitting(false);
    }
  }

  async function handleAppleSubmit() {
    if (submitting || socialSubmitting) return;

    setAppleSubmitting(true);
    setError(null);

    try {
      await loginWithApple();
    } catch (requestError) {
      setError(messageFromError(requestError));
    } finally {
      setAppleSubmitting(false);
    }
  }

  async function handleGoogleSubmit() {
    if (submitting || socialSubmitting) return;

    setOauthSubmitting(true);
    setError(null);

    try {
      await loginWithGoogle();
    } catch (requestError) {
      setError(messageFromError(requestError));
    } finally {
      setOauthSubmitting(false);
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
          <Text style={styles.title}>{t('auth.login.title')}</Text>
        </View>

        <View style={styles.form}>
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
            label={t('auth.password.label')}
            onChangeText={setPassword}
            placeholder={t('auth.password.placeholder')}
            secureTextEntry
            textContentType="password"
            value={password}
          />
          {error ? <Text style={styles.error}>{error}</Text> : null}
          <Button
            disabled={!canSubmit || socialSubmitting}
            icon={<ArrowRight color={colors.surface} size={20} />}
            label={t('auth.login.submit')}
            loading={submitting}
            onPress={handleSubmit}
          />
          <View style={styles.divider}>
            <View style={styles.dividerLine} />
            <Text style={styles.dividerText}>{t('common.or')}</Text>
            <View style={styles.dividerLine} />
          </View>
          <GoogleButton
            disabled={submitting || appleSubmitting}
            loading={oauthSubmitting}
            onPress={handleGoogleSubmit}
          />
          {appleAvailable ? (
            <View style={[styles.appleButtonWrap, appleSubmitting ? styles.appleButtonDisabled : null]}>
              <AppleAuthentication.AppleAuthenticationButton
                buttonStyle={AppleAuthentication.AppleAuthenticationButtonStyle.BLACK}
                buttonType={AppleAuthentication.AppleAuthenticationButtonType.SIGN_IN}
                cornerRadius={12}
                onPress={() => void handleAppleSubmit()}
                style={styles.appleButton}
              />
            </View>
          ) : null}
        </View>

        <View style={[styles.signupPrompt, isRTL ? styles.signupPromptRtl : null]}>
          <Text style={styles.signupPromptText}>{t('auth.login.noAccount')}</Text>
          <Link href="/(auth)/signup" style={styles.signupPromptLink}>
            {t('auth.login.signUp')}
          </Link>
        </View>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

function messageFromError(error: unknown): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return t('auth.login.errorFallback');
}

function GoogleButton({ disabled, loading, onPress }: { disabled?: boolean; loading?: boolean; onPress: () => void }) {
  const isDisabled = disabled || loading;

  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ disabled: isDisabled, busy: loading }}
      disabled={isDisabled}
      onPress={onPress}
      style={({ pressed }) => [
        styles.googleButton,
        pressed && !isDisabled ? styles.googleButtonPressed : null,
        isDisabled ? styles.googleButtonDisabled : null,
      ]}
    >
      {loading ? <ActivityIndicator color={colors.text} size="small" /> : <GoogleG />}
      <Text style={styles.googleButtonText}>{t('auth.login.google')}</Text>
    </Pressable>
  );
}

function GoogleG() {
  return (
    <Svg height={22} viewBox="0 0 24 24" width={22}>
      <Path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" fill="#4285F4" />
      <Path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853" />
      <Path d="M5.84 14.1c-.22-.66-.35-1.36-.35-2.1s.13-1.44.35-2.1V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l3.66-2.84z" fill="#FBBC05" />
      <Path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06L5.84 9.9C6.71 7.31 9.14 5.38 12 5.38z" fill="#EA4335" />
    </Svg>
  );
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
  appleButtonWrap: {
    height: 54,
    width: '100%',
  },
  appleButton: {
    height: 54,
    width: '100%',
  },
  appleButtonDisabled: {
    opacity: 0.55,
  },
  googleButton: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.text,
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    justifyContent: 'center',
    minHeight: 54,
    paddingHorizontal: spacing.lg,
  },
  googleButtonPressed: {
    opacity: 0.86,
  },
  googleButtonDisabled: {
    opacity: 0.55,
  },
  googleButtonText: {
    ...typography.label,
    color: colors.text,
  },
  divider: {
    alignItems: 'center',
    flexDirection: 'row',
    gap: spacing.md,
  },
  dividerLine: {
    backgroundColor: colors.border,
    flex: 1,
    height: 1,
  },
  dividerText: {
    ...typography.small,
    color: colors.textMuted,
    textTransform: 'uppercase',
  },
  signupPrompt: {
    alignItems: 'center',
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.xs,
    justifyContent: 'center',
    maxWidth: layout.authMaxWidth,
    width: '100%',
  },
  signupPromptRtl: {
    flexDirection: 'row-reverse',
  },
  signupPromptText: {
    ...typography.body,
    color: colors.textMuted,
    textAlign: 'center',
  },
  signupPromptLink: {
    ...typography.label,
    color: colors.primary,
    textAlign: 'center',
  },
});
