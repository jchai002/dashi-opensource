import { X } from 'lucide-react-native';
import { Linking, Modal, Pressable, StyleSheet, Text, View } from 'react-native';
import { t } from '@/i18n';
import { colors, radii, shadows, spacing, typography } from '@/theme';

const PRIVACY_POLICY_URL = 'https://heydashi.com/privacy-policy/';

type AiConsentSheetProps = {
  visible: boolean;
  onAccept: () => void;
  onCancel: () => void;
};

export function AiConsentSheet({ visible, onAccept, onCancel }: AiConsentSheetProps) {
  return (
    <Modal animationType="fade" transparent visible={visible} onRequestClose={onCancel}>
      <View style={styles.backdrop}>
        <View style={styles.sheet}>
          <View style={styles.header}>
            <Text style={styles.title}>{t('aiConsent.title')}</Text>
            <Pressable accessibilityLabel={t('common.cancel')} accessibilityRole="button" onPress={onCancel} style={styles.closeButton}>
              <X color={colors.textMuted} size={20} />
            </Pressable>
          </View>

          <Text style={styles.body}>{t('aiConsent.body')}</Text>
          <Text style={styles.body}>{t('aiConsent.notSent')}</Text>

          <Pressable accessibilityRole="link" onPress={() => void Linking.openURL(PRIVACY_POLICY_URL)}>
            <Text style={styles.link}>{t('aiConsent.privacyLink')}</Text>
          </Pressable>

          <View style={styles.actions}>
            <Pressable accessibilityRole="button" onPress={onAccept} style={styles.acceptButton}>
              <Text style={styles.acceptLabel}>{t('aiConsent.accept')}</Text>
            </Pressable>
            <Pressable accessibilityRole="button" onPress={onCancel} style={styles.cancelButton}>
              <Text style={styles.cancelLabel}>{t('aiConsent.cancel')}</Text>
            </Pressable>
          </View>
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: {
    alignItems: 'center',
    backgroundColor: 'rgba(26, 20, 18, 0.42)',
    flex: 1,
    justifyContent: 'center',
    padding: spacing.xl,
  },
  sheet: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.xl,
    borderWidth: 1,
    gap: spacing.md,
    maxWidth: 520,
    padding: spacing.xl,
    width: '100%',
  },
  header: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
  },
  title: {
    ...typography.heading,
    color: colors.text,
    flex: 1,
  },
  closeButton: {
    alignItems: 'center',
    height: 40,
    justifyContent: 'center',
    width: 40,
  },
  body: {
    ...typography.body,
    color: colors.textMuted,
  },
  link: {
    ...typography.label,
    color: colors.accentPressed,
  },
  actions: {
    gap: spacing.md,
    marginTop: spacing.sm,
  },
  cancelButton: {
    alignItems: 'center',
    borderColor: colors.borderStrong,
    borderRadius: radii.md,
    borderWidth: 1,
    minHeight: 50,
    justifyContent: 'center',
    paddingHorizontal: spacing.md,
  },
  cancelLabel: {
    ...typography.label,
    color: colors.text,
  },
  acceptButton: {
    alignItems: 'center',
    backgroundColor: colors.accent,
    borderRadius: radii.md,
    minHeight: 50,
    justifyContent: 'center',
    paddingHorizontal: spacing.md,
  },
  acceptLabel: {
    ...typography.label,
    color: colors.surface,
  },
});
