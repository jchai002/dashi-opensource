import * as DocumentPicker from 'expo-document-picker';
import { useFocusEffect } from 'expo-router';
import { Paperclip, SendHorizontal } from 'lucide-react-native';
import { useCallback, useEffect, useRef, useState } from 'react';
import { ActivityIndicator, KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ApiRequestError } from '@/api/client';
import { getAssistantMessages, sendAssistantMessage } from '@/api/assistantMessages';
import type { MobileAssistantMessage, UploadFile } from '@/api/types';
import { Button } from '@/components/Button';
import { ChatMessage } from '@/components/ChatMessage';
import { ScreenHeader } from '@/components/ScreenHeader';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { useAiConsent } from '@/privacy/useAiConsent';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';

export default function OnboardingScreen() {
  const { refreshProfile, token } = useSession();
  const { aiConsentSheet, requestAiConsent } = useAiConsent();
  const scrollViewRef = useRef<ScrollView | null>(null);
  const [messages, setMessages] = useState<MobileAssistantMessage[]>([]);
  const [content, setContent] = useState('');
  const [files, setFiles] = useState<UploadFile[]>([]);
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void loadMessages();
  }, [token]);

  useEffect(() => {
    scrollToLatestMessage();
  }, [messages.length, loading]);

  useFocusEffect(
    useCallback(() => {
      scrollToLatestMessage();
    }, [messages.length, loading]),
  );

  function scrollToLatestMessage() {
    if (loading) return;

    requestAnimationFrame(() => {
      scrollViewRef.current?.scrollToEnd({ animated: true });
    });
  }

  async function loadMessages() {
    if (!token) return;

    setLoading(true);
    setError(null);

    try {
      const response = await getAssistantMessages(token);
      setMessages(response.messages);
    } catch (requestError) {
      setError(messageFromError(requestError, t('onboarding.loadError')));
    } finally {
      setLoading(false);
    }
  }

  async function pickDocument() {
    const result = await DocumentPicker.getDocumentAsync({
      copyToCacheDirectory: true,
      multiple: true,
      type: ['application/pdf', 'text/*', 'text/csv', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
    });

    if (result.canceled) return;

    setFiles((current) => [
      ...current,
      ...result.assets.map((asset) => ({
        uri: asset.uri,
        name: asset.name,
        type: asset.mimeType || 'application/octet-stream',
      })),
    ]);
  }

  async function submitMessage() {
    if (!token || submitting) return;
    if (content.trim().length === 0 && files.length === 0) return;

    setSubmitting(true);
    setError(null);

    try {
      const response = await sendAssistantMessage(token, { content: content.trim(), files });
      setMessages(response.messages);
      setContent('');
      setFiles([]);
      await refreshProfile();
      setTimeout(() => void refreshProfile(), 3000);
      setTimeout(() => void refreshProfile(), 8000);
    } catch (requestError) {
      setError(messageFromError(requestError, t('onboarding.sendError')));
    } finally {
      setSubmitting(false);
    }
  }

  if (loading) {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
        <Text style={styles.muted}>{t('common.loading')}</Text>
      </View>
    );
  }

  return (
    <KeyboardAvoidingView behavior={Platform.select({ ios: 'padding', default: undefined })} style={styles.screen}>
      <SafeAreaView edges={['top', 'left', 'right']} style={styles.safe}>
        <ScrollView
          contentContainerStyle={styles.content}
          keyboardShouldPersistTaps="handled"
          onContentSizeChange={scrollToLatestMessage}
          ref={scrollViewRef}
        >
          <View style={styles.chatColumn}>
            <ScreenHeader title={t('onboarding.title')} subtitle={t('onboarding.subtitle')} />
            {messages.length === 0 ? <Text style={styles.muted}>{t('onboarding.empty')}</Text> : null}
            {messages.map((message) => <ChatMessage key={message.id} message={message} />)}
          </View>
        </ScrollView>

        <View style={styles.composer}>
          {error ? <Text style={styles.error}>{error}</Text> : null}
          {files.length > 0 ? <Text style={styles.fileChip}>{t('onboarding.documentsCount', { count: files.length })}</Text> : null}
          <TextInput
            multiline
            onChangeText={setContent}
            placeholder={t('onboarding.inputPlaceholder')}
            placeholderTextColor={colors.textMuted}
            style={styles.input}
            value={content}
          />
          <View style={styles.actions}>
            <Button
              icon={<Paperclip color={colors.accentPressed} size={18} />}
              label={t('onboarding.attachDocument')}
              onPress={() => void pickDocument()}
              style={styles.actionButton}
              variant="secondary"
            />
            <Button
              disabled={submitting}
              icon={<SendHorizontal color={colors.surface} size={18} />}
              label={t('onboarding.send')}
              loading={submitting}
              onPress={() => void requestAiConsent(submitMessage)}
              style={styles.actionButton}
            />
          </View>
          <Text style={styles.aiNotice}>{t('onboarding.aiNotice')}</Text>
        </View>
        {aiConsentSheet}
      </SafeAreaView>
    </KeyboardAvoidingView>
  );
}

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

const styles = StyleSheet.create({
  screen: {
    backgroundColor: colors.background,
    flex: 1,
  },
  safe: {
    flex: 1,
  },
  content: {
    alignItems: 'center',
    gap: spacing.md,
    padding: spacing.lg,
    paddingBottom: spacing.xl,
  },
  chatColumn: {
    gap: spacing.md,
    maxWidth: layout.chatMaxWidth,
    width: '100%',
  },
  composer: {
    ...shadows.card,
    alignSelf: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderTopLeftRadius: radii.xl,
    borderTopRightRadius: radii.xl,
    borderTopWidth: 1,
    gap: spacing.md,
    maxWidth: layout.chatMaxWidth,
    padding: spacing.lg,
    width: '100%',
  },
  input: {
    ...typography.body,
    backgroundColor: colors.background,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    color: colors.text,
    minHeight: 86,
    padding: spacing.md,
    textAlignVertical: 'top',
  },
  actions: {
    flexDirection: 'row',
    gap: spacing.md,
  },
  actionButton: {
    flex: 1,
  },
  fileChip: {
    ...typography.small,
    alignSelf: 'flex-start',
    backgroundColor: colors.primarySoft,
    borderRadius: radii.pill,
    color: colors.primaryPressed,
    fontWeight: '700',
    overflow: 'hidden',
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.xs,
  },
  muted: {
    ...typography.small,
    color: colors.textMuted,
    textAlign: 'center',
  },
  error: {
    ...typography.small,
    color: colors.danger,
  },
  aiNotice: {
    ...typography.small,
    color: colors.textMuted,
  },
  center: {
    alignItems: 'center',
    backgroundColor: colors.background,
    flex: 1,
    gap: spacing.md,
    justifyContent: 'center',
  },
});
