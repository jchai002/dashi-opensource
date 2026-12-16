import { StyleSheet, Text, View } from 'react-native';
import type { MobileAssistantMessage } from '@/api/types';
import { t } from '@/i18n';
import { colors, radii, spacing, typography } from '@/theme';

type ChatMessageProps = {
  message: MobileAssistantMessage;
};

export function ChatMessage({ message }: ChatMessageProps) {
  const isUser = message.role === 'user';
  const summary = attachmentSummary(message);

  return (
    <View style={[styles.row, isUser ? styles.rowEnd : null]}>
      <View style={[styles.bubble, isUser ? styles.userBubble : styles.assistantBubble]}>
        {message.display_text ? (
          <Text style={[styles.text, isUser ? styles.userText : null]}>{message.display_text}</Text>
        ) : null}
        {summary ? <Text style={[styles.summary, isUser ? styles.userSummary : null]}>{summary}</Text> : null}
      </View>
    </View>
  );
}

function attachmentSummary(message: MobileAssistantMessage): string | null {
  const parts = [];
  const documentCount = message.attachment_summary.document_count;
  const websiteCount = message.attachment_summary.website_count;

  if (documentCount > 0) parts.push(t('onboarding.documentsCount', { count: documentCount }));
  if (websiteCount > 0) parts.push(t('onboarding.websitesCount', { count: websiteCount }));

  return parts.length > 0 ? parts.join(' · ') : null;
}

const styles = StyleSheet.create({
  row: {
    alignItems: 'flex-start',
  },
  rowEnd: {
    alignItems: 'flex-end',
  },
  bubble: {
    borderRadius: radii.lg,
    maxWidth: '86%',
    padding: spacing.md,
    gap: spacing.xs,
  },
  assistantBubble: {
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderWidth: 1,
  },
  userBubble: {
    backgroundColor: colors.primary,
  },
  text: {
    ...typography.body,
    color: colors.text,
  },
  userText: {
    color: colors.surface,
  },
  summary: {
    ...typography.small,
    color: colors.textMuted,
  },
  userSummary: {
    color: colors.surface,
    opacity: 0.82,
  },
});
