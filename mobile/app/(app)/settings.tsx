import { ApiRequestError } from '@/api/client';
import { changeEmail, changePassword, deleteAccount } from '@/api/account';
import { useFocusEffect } from 'expo-router';
import { AlertCircle, Building2, CheckCircle2, ChevronDown, ChevronLeft, ChevronRight, Globe2, KeyRound, LogOut, Mail, Smartphone, Trash2 } from 'lucide-react-native';
import type { ReactNode } from 'react';
import { useCallback, useState } from 'react';
import { Alert, Pressable, StyleSheet, Text, View } from 'react-native';
import Markdown from 'react-native-markdown-display';
import { Button } from '@/components/Button';
import { FormField } from '@/components/FormField';
import { Screen } from '@/components/Screen';
import { ScreenHeader } from '@/components/ScreenHeader';
import { useSession } from '@/hooks/useSession';
import { languageName, supportedLocales, t } from '@/i18n';
import type { SupportedLocale } from '@/i18n';
import { useAppLocale } from '@/i18n/I18nProvider';
import { colors, radii, shadows, spacing, typography } from '@/theme';

export default function SettingsScreen() {
  const { logout, profile, refreshProfile, token } = useSession();
  const { locale, setLocale } = useAppLocale();
  const business = profile?.business;
  const hasPassword = Boolean(profile?.user.has_password);
  const [showKnowledgeBase, setShowKnowledgeBase] = useState(false);
  const [languageOpen, setLanguageOpen] = useState(false);
  const [email, setEmail] = useState('');
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [passwordConfirmation, setPasswordConfirmation] = useState('');
  const [deletePassword, setDeletePassword] = useState('');
  const [savingEmail, setSavingEmail] = useState(false);
  const [savingPassword, setSavingPassword] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [passwordNotice, setPasswordNotice] = useState<string | null>(null);
  const [passwordError, setPasswordError] = useState<string | null>(null);
  const passwordMismatch = passwordConfirmation.length > 0 && newPassword !== passwordConfirmation;

  useFocusEffect(
    useCallback(() => {
      void refreshProfile();
    }, [refreshProfile]),
  );

  async function submitEmailChange() {
    if (!token || savingEmail) return;

    setSavingEmail(true);
    setNotice(null);
    setError(null);

    try {
      const response = await changeEmail(token, { new_email: email });
      setNotice(response.message);
      setEmail('');
      await refreshProfile();
    } catch (requestError) {
      setError(messageFromError(requestError, t('settings.email.error')));
    } finally {
      setSavingEmail(false);
    }
  }

  async function submitPasswordChange() {
    if (!token || savingPassword) return;

    if (passwordMismatch) {
      setNotice(null);
      setError(null);
      setPasswordNotice(null);
      setPasswordError(t('auth.signup.passwordMismatch'));
      return;
    }

    setSavingPassword(true);
    setNotice(null);
    setError(null);
    setPasswordNotice(null);
    setPasswordError(null);

    try {
      const response = await changePassword(token, {
        current_password: currentPassword || undefined,
        password: newPassword,
        password_confirmation: passwordConfirmation,
      });
      setPasswordNotice(response.message);
      setCurrentPassword('');
      setNewPassword('');
      setPasswordConfirmation('');
      await refreshProfile();
    } catch (requestError) {
      setPasswordError(messageFromError(requestError, t('settings.password.error')));
    } finally {
      setSavingPassword(false);
    }
  }

  function updatePasswordField(setter: (value: string) => void, value: string) {
    setPasswordNotice(null);
    setPasswordError(null);
    setter(value);
  }

  function confirmAccountDelete() {
    if (deleting) return;

    Alert.alert(
      t('settings.delete.confirmTitle'),
      t('settings.delete.confirmMessage'),
      [
        { text: t('common.cancel'), style: 'cancel' },
        {
          text: t('settings.delete.confirmButton'),
          style: 'destructive',
          onPress: () => void submitAccountDelete(),
        },
      ],
    );
  }

  async function submitAccountDelete() {
    if (!token || deleting) return;

    setDeleting(true);
    setNotice(null);
    setError(null);

    try {
      await deleteAccount(token, { password: deletePassword || undefined });
      await logout();
    } catch (requestError) {
      setError(messageFromError(requestError, t('settings.delete.error')));
    } finally {
      setDeleting(false);
    }
  }

  function updateDeletePassword(value: string) {
    setDeletePassword(value);
    if (error) {
      setNotice(null);
      setError(null);
    }
  }

  if (showKnowledgeBase) {
    return (
      <Screen contentStyle={styles.content}>
        <Pressable accessibilityRole="button" onPress={() => setShowKnowledgeBase(false)} style={styles.backButton}>
          <ChevronLeft color={colors.accentPressed} size={20} />
          <Text style={styles.backButtonText}>{t('settings.knowledge.back')}</Text>
        </Pressable>
        <ScreenHeader title={t('settings.knowledge.title')} subtitle={business?.name || t('settings.business.empty')} />
        <View style={styles.knowledgePanel}>
          {business?.knowledge_base?.trim() ? (
            <Markdown style={markdownStyles}>{business.knowledge_base.trim()}</Markdown>
          ) : (
            <Text style={styles.knowledgeText}>{t('settings.business.kbEmpty')}</Text>
          )}
        </View>
      </Screen>
    );
  }

  return (
    <Screen contentStyle={styles.content}>
      <ScreenHeader title={t('settings.title')} subtitle={t('settings.subtitle')} />

      {notice ? <Text style={styles.notice}>{notice}</Text> : null}
      {error ? <Text style={styles.error}>{error}</Text> : null}

      <SettingsSection
        icon={<Building2 color={colors.accentPressed} size={22} />}
        title={t('settings.business.title')}
      >
        <InfoRow label={t('settings.business.name')} value={business?.name || t('settings.business.empty')} />
        <Pressable accessibilityRole="button" onPress={() => setShowKnowledgeBase(true)} style={styles.kbRow}>
          <View style={styles.kbCopy}>
            <Text style={styles.infoLabel}>{t('settings.knowledge.title')}</Text>
            <Text style={styles.infoValue}>
              {business?.knowledge_base_present ? t('settings.business.kbOpen') : t('settings.business.kbEmpty')}
            </Text>
          </View>
          <ChevronRight color={colors.accentPressed} size={20} />
        </Pressable>
      </SettingsSection>

      <SettingsSection
        body={t('settings.language.subtitle')}
        icon={<Globe2 color={colors.accentPressed} size={22} />}
        title={t('settings.language.title')}
      >
        <Pressable accessibilityRole="button" onPress={() => setLanguageOpen((open) => !open)} style={styles.languageDropdownButton}>
          <Text style={styles.languageDropdownText}>{languageName(locale)}</Text>
          <ChevronDown color={colors.accentPressed} size={20} />
        </Pressable>
        {languageOpen ? (
          <View style={styles.languageList}>
            {supportedLocales.map((option) => (
              <LanguageOption
                key={option}
                active={locale === option}
                locale={option}
                onPress={() => {
                  setLanguageOpen(false);
                  void setLocale(option);
                }}
              />
            ))}
          </View>
        ) : null}
      </SettingsSection>

      <SettingsSection
        body={profile?.user.unconfirmed_email ? t('settings.email.pending', { email: profile.user.unconfirmed_email }) : undefined}
        icon={<Mail color={colors.accentPressed} size={22} />}
        title={t('settings.email.title')}
      >
        <InfoRow label={t('settings.email.current')} value={profile?.user.email || ''} />
        <FormField
          autoCapitalize="none"
          keyboardType="email-address"
          label={t('settings.email.new')}
          onChangeText={setEmail}
          placeholder={t('auth.email.placeholder')}
          textContentType="emailAddress"
          value={email}
        />
        <Button
          disabled={!email.trim() || Boolean(profile?.user.admin)}
          label={profile?.user.admin ? t('settings.email.adminLocked') : t('settings.email.submit')}
          loading={savingEmail}
          onPress={() => void submitEmailChange()}
        />
      </SettingsSection>

      <SettingsSection
        body={hasPassword ? undefined : t('settings.password.setHint')}
        icon={<KeyRound color={colors.accentPressed} size={22} />}
        title={hasPassword ? t('settings.password.title') : t('settings.password.setTitle')}
      >
        {hasPassword ? (
          <FormField
            label={t('settings.password.current')}
            onChangeText={(value) => updatePasswordField(setCurrentPassword, value)}
            secureTextEntry
            textContentType="password"
            value={currentPassword}
          />
        ) : null}
        <FormField
          autoComplete="off"
          label={t('settings.password.new')}
          onChangeText={(value) => updatePasswordField(setNewPassword, value)}
          secureTextEntry
          value={newPassword}
        />
        <FormField
          autoComplete="off"
          error={passwordMismatch ? t('auth.signup.passwordMismatch') : null}
          label={t('settings.password.confirm')}
          onChangeText={(value) => updatePasswordField(setPasswordConfirmation, value)}
          secureTextEntry
          value={passwordConfirmation}
        />
        <Button
          disabled={(hasPassword && !currentPassword) || !newPassword || !passwordConfirmation}
          label={hasPassword ? t('settings.password.submit') : t('settings.password.setSubmit')}
          loading={savingPassword}
          onPress={() => void submitPasswordChange()}
        />
        {passwordNotice ? <SectionFeedback message={passwordNotice} tone="success" /> : null}
        {passwordError ? <SectionFeedback message={passwordError} tone="danger" /> : null}
      </SettingsSection>

      <SettingsSection
        body={t('settings.session.body')}
        icon={<Smartphone color={colors.accentPressed} size={22} />}
        title={t('settings.session.title')}
      >
        <Button
          icon={<LogOut color={colors.danger} size={20} />}
          label={t('settings.logout')}
          onPress={() => void logout()}
          variant="danger"
        />
      </SettingsSection>

      <SettingsSection
        body={t('settings.delete.warning')}
        icon={<Trash2 color={colors.danger} size={22} />}
        title={t('settings.delete.title')}
        tone="danger"
      >
        {hasPassword ? (
          <FormField
            label={t('settings.password.current')}
            onChangeText={updateDeletePassword}
            secureTextEntry
            textContentType="password"
            value={deletePassword}
          />
        ) : null}
        <Button
          disabled={hasPassword && !deletePassword}
          icon={<Trash2 color={colors.danger} size={20} />}
          label={t('settings.delete.button')}
          loading={deleting}
          onPress={confirmAccountDelete}
          variant="danger"
        />
      </SettingsSection>
    </Screen>
  );
}

function SettingsSection({
  body,
  children,
  icon,
  title,
  tone = 'default',
}: {
  body?: string;
  children: ReactNode;
  icon: ReactNode;
  title: string;
  tone?: 'default' | 'danger';
}) {
  return (
    <View style={[styles.section, tone === 'danger' ? styles.dangerSection : null]}>
      <View style={styles.sectionHeader}>
        <View style={[styles.iconWrap, tone === 'danger' ? styles.dangerIconWrap : null]}>{icon}</View>
        <View style={styles.sectionCopy}>
          <Text style={[styles.sectionTitle, tone === 'danger' ? styles.dangerTitle : null]}>{title}</Text>
          {body ? <Text style={styles.sectionBody}>{body}</Text> : null}
        </View>
      </View>
      {children}
    </View>
  );
}

function LanguageOption({ active, locale, onPress }: { active: boolean; locale: SupportedLocale; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ selected: active }}
      onPress={onPress}
      style={[styles.languageOption, active ? styles.languageOptionActive : null]}
    >
      <Text style={[styles.languageOptionText, active ? styles.languageOptionTextActive : null]}>{languageName(locale)}</Text>
      {active ? <CheckCircle2 color={colors.accentPressed} size={20} /> : null}
    </Pressable>
  );
}

function InfoRow({ label, value }: { label: string; value: string }) {
  return (
    <View style={styles.infoRow}>
      <Text style={styles.infoLabel}>{label}</Text>
      <Text style={styles.infoValue}>{value}</Text>
    </View>
  );
}

function SectionFeedback({ message, tone }: { message: string; tone: 'success' | 'danger' }) {
  const isDanger = tone === 'danger';

  return (
    <View style={[styles.feedback, isDanger ? styles.feedbackDanger : styles.feedbackSuccess]}>
      {isDanger ? <AlertCircle color={colors.danger} size={18} /> : <CheckCircle2 color={colors.success} size={18} />}
      <Text style={[styles.feedbackText, isDanger ? styles.feedbackDangerText : styles.feedbackSuccessText]}>{message}</Text>
    </View>
  );
}

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

const styles = StyleSheet.create({
  content: {
    gap: spacing.lg,
  },
  backButton: {
    alignItems: 'center',
    alignSelf: 'flex-start',
    backgroundColor: colors.accentSoft,
    borderColor: colors.accent,
    borderRadius: radii.pill,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.xs,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  backButtonText: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  section: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    gap: spacing.lg,
    padding: spacing.lg,
  },
  dangerSection: {
    borderColor: colors.danger,
  },
  sectionHeader: {
    alignItems: 'center',
    flexDirection: 'row',
    gap: spacing.md,
  },
  iconWrap: {
    alignItems: 'center',
    backgroundColor: colors.accentSoft,
    borderRadius: radii.md,
    height: 44,
    justifyContent: 'center',
    width: 44,
  },
  dangerIconWrap: {
    backgroundColor: colors.surfaceCoral,
  },
  sectionCopy: {
    flex: 1,
    gap: spacing.xs,
  },
  sectionTitle: {
    ...typography.label,
    color: colors.text,
  },
  dangerTitle: {
    color: colors.danger,
  },
  sectionBody: {
    ...typography.small,
    color: colors.textMuted,
  },
  languageDropdownButton: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 52,
    paddingHorizontal: spacing.md,
  },
  languageDropdownText: {
    ...typography.body,
    color: colors.text,
    fontWeight: '700',
  },
  languageList: {
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    overflow: 'hidden',
  },
  languageOption: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderBottomColor: colors.border,
    borderBottomWidth: 1,
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 50,
    paddingHorizontal: spacing.md,
  },
  languageOptionActive: {
    backgroundColor: colors.accentSoft,
  },
  languageOptionText: {
    ...typography.body,
    color: colors.text,
    fontWeight: '600',
  },
  languageOptionTextActive: {
    color: colors.accentPressed,
    fontWeight: '800',
  },
  infoRow: {
    borderTopColor: colors.border,
    borderTopWidth: 1,
    gap: spacing.xs,
    paddingTop: spacing.md,
  },
  kbRow: {
    alignItems: 'center',
    borderTopColor: colors.border,
    borderTopWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    paddingTop: spacing.md,
  },
  kbCopy: {
    flex: 1,
    gap: spacing.xs,
  },
  infoLabel: {
    ...typography.small,
    color: colors.textMuted,
    fontWeight: '700',
  },
  infoValue: {
    ...typography.body,
    color: colors.text,
  },
  notice: {
    ...typography.small,
    color: colors.primaryPressed,
    fontWeight: '700',
  },
  error: {
    ...typography.small,
    color: colors.danger,
    fontWeight: '700',
  },
  feedback: {
    alignItems: 'center',
    alignSelf: 'stretch',
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.sm,
    justifyContent: 'center',
    minHeight: 42,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  feedbackSuccess: {
    backgroundColor: colors.surfaceTeal,
    borderColor: colors.primarySoft,
  },
  feedbackDanger: {
    backgroundColor: colors.surfaceCoral,
    borderColor: colors.accentSoft,
  },
  feedbackText: {
    ...typography.label,
    flexShrink: 1,
    fontWeight: '800',
    textAlign: 'center',
  },
  feedbackSuccessText: {
    color: colors.primaryPressed,
  },
  feedbackDangerText: {
    color: colors.danger,
  },
  knowledgePanel: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    padding: spacing.lg,
  },
  knowledgeText: {
    ...typography.body,
    color: colors.text,
  },
});

const markdownStyles = StyleSheet.create({
  body: {
    ...typography.body,
    color: colors.text,
  },
  heading1: {
    ...typography.title,
    color: colors.text,
    marginBottom: spacing.sm,
  },
  heading2: {
    ...typography.heading,
    color: colors.text,
    marginBottom: spacing.xs,
    marginTop: spacing.md,
  },
  heading3: {
    ...typography.label,
    color: colors.text,
    marginBottom: spacing.xs,
    marginTop: spacing.sm,
  },
  paragraph: {
    marginBottom: spacing.sm,
  },
  strong: {
    fontWeight: '800',
  },
  bullet_list: {
    marginBottom: spacing.sm,
  },
  ordered_list: {
    marginBottom: spacing.sm,
  },
  list_item: {
    marginBottom: spacing.xs,
  },
});
