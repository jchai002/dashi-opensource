import * as Clipboard from 'expo-clipboard';
import * as FileSystem from 'expo-file-system/legacy';
import * as MediaLibrary from 'expo-media-library';
import { VideoView, useVideoPlayer } from 'expo-video';
import { CheckCircle2, ChevronLeft, ClipboardCopy, Download, FileImage, Pencil, Video } from 'lucide-react-native';
import { router, useLocalSearchParams } from 'expo-router';
import { useEffect, useMemo, useState } from 'react';
import { ActivityIndicator, Image, NativeScrollEvent, NativeSyntheticEvent, Pressable, ScrollView, StyleSheet, Text, TextInput, useWindowDimensions, View } from 'react-native';
import { ApiRequestError } from '@/api/client';
import { getGeneratedPost, regenerateGeneratedPost, updateGeneratedPostCaption } from '@/api/generatedPosts';
import type { MobileAsset, MobileGeneratedPost } from '@/api/types';
import { Button } from '@/components/Button';
import { EmptyState } from '@/components/EmptyState';
import { Screen } from '@/components/Screen';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { useAiConsent } from '@/privacy/useAiConsent';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';
import {
  generatedPostContentTypeLabel,
  generatedPostCopyBody,
  generatedPostInProgress,
  generatedPostPlatformLabel,
  generatedPostSourceAssets,
  generatedPostStatusColor,
  generatedPostStatusLabel,
} from '@/utils/generatedPosts';

export default function GeneratedPostDetailScreen() {
  const { token } = useSession();
  const { aiConsentSheet, requestAiConsent } = useAiConsent();
  const params = useLocalSearchParams<{ id?: string }>();
  const postId = Number(params.id);
  const [post, setPost] = useState<MobileGeneratedPost | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<'title' | 'body' | null>(null);
  const [editingTitle, setEditingTitle] = useState('');
  const [editingBody, setEditingBody] = useState('');
  const [editingHashtags, setEditingHashtags] = useState('');
  const [feedback, setFeedback] = useState('');
  const [isEditing, setIsEditing] = useState(false);
  const [saving, setSaving] = useState(false);
  const [regenerating, setRegenerating] = useState(false);
  const [downloadingAssetKey, setDownloadingAssetKey] = useState<number | 'all' | null>(null);
  const [formMessage, setFormMessage] = useState<string | null>(null);
  const [assetMessage, setAssetMessage] = useState<string | null>(null);
  const copyBody = useMemo(() => (post ? generatedPostCopyBody(post) : ''), [post]);
  const isPolling = post ? generatedPostInProgress(post.status) : false;
  const canRegenerate = post?.status === 'ready';

  useEffect(() => {
    resetTransientState();
    void loadPost();
  }, [token, postId]);

  useEffect(() => {
    if (!token || !post || !isPolling) return;

    const interval = setInterval(() => {
      void loadPost({ quiet: true });
    }, 3000);

    return () => clearInterval(interval);
  }, [token, post?.id, isPolling]);

  useEffect(() => {
    if (!post || isEditing) return;

    resetEditFields(post);
  }, [post?.id, post?.updated_at, isEditing]);

  async function loadPost(options: { quiet?: boolean } = {}) {
    if (!token || Number.isNaN(postId)) return;
    if (!options.quiet) setLoading(true);
    setError(null);

    try {
      const response = await getGeneratedPost(token, postId);
      setPost(response.generated_post);
    } catch (requestError) {
      setError(messageFromError(requestError, t('posts.detailLoadError')));
    } finally {
      setLoading(false);
    }
  }

  async function copyText(kind: 'title' | 'body', text: string) {
    if (!text.trim()) return;

    await Clipboard.setStringAsync(text);
    setCopied(kind);
    setTimeout(() => setCopied(null), 1800);
  }

  async function saveCaption() {
    if (!token || !post || saving) return;

    setSaving(true);
    setError(null);
    setFormMessage(null);

    try {
      const response = await updateGeneratedPostCaption(token, post.id, {
        title: editingTitle,
        post_body: editingBody,
        hashtags: editingHashtags,
      });
      setPost(response.generated_post);
      setFormMessage(t('posts.editSaved'));
      setIsEditing(false);
    } catch (requestError) {
      setError(messageFromError(requestError, t('posts.editError')));
    } finally {
      setSaving(false);
    }
  }

  async function regeneratePost() {
    if (!token || !post || regenerating || !canRegenerate) return;

    setRegenerating(true);
    setError(null);
    setFormMessage(null);

    try {
      const response = await regenerateGeneratedPost(token, post.id, { feedback: feedback.trim() || undefined });
      setPost(response.generated_post);
      setFeedback('');
      setFormMessage(t('posts.regenerating'));
    } catch (requestError) {
      setError(messageFromError(requestError, t('posts.regenerateError')));
    } finally {
      setRegenerating(false);
    }
  }

  async function downloadAsset(asset: MobileAsset) {
    await downloadAssets([asset]);
  }

  async function downloadAssets(assets: MobileAsset[]) {
    const downloadableAssets = assets.filter((asset) => asset.download_url || asset.url);
    if (!token || downloadableAssets.length === 0 || downloadingAssetKey) return;

    setDownloadingAssetKey(downloadableAssets.length > 1 ? 'all' : downloadableAssets[0].id);
    setError(null);
    setAssetMessage(null);

    try {
      const permissionTypes = downloadableAssets.some((asset) => asset.kind === 'video') ? ['photo', 'video'] as const : ['photo'] as const;
      const permission = await MediaLibrary.requestPermissionsAsync(true, [...permissionTypes]);
      if (!permission.granted) {
        setError(t('posts.downloadPermissionDenied'));
        return;
      }

      if (!FileSystem.cacheDirectory) throw new Error(t('posts.downloadError'));

      for (const asset of downloadableAssets) {
        const downloadUrl = asset.download_url || asset.url;
        if (!downloadUrl) continue;

        const localUri = `${FileSystem.cacheDirectory}${downloadFilename(asset)}`;
        const result = await FileSystem.downloadAsync(downloadUrl, localUri, {
          headers: { Authorization: `Bearer ${token}` },
        });

        if (result.status < 200 || result.status >= 300) throw new Error(t('posts.downloadError'));

        await MediaLibrary.saveToLibraryAsync(result.uri);
      }

      setAssetMessage(downloadableAssets.length > 1 ? t('posts.downloadAllSaved', { count: downloadableAssets.length }) : t('posts.downloadSaved'));
    } catch (downloadError) {
      setError(messageFromError(downloadError, t('posts.downloadError')));
    } finally {
      setDownloadingAssetKey(null);
    }
  }

  function startEditing() {
    if (!post) return;

    resetEditFields(post);
    setFormMessage(null);
    setIsEditing(true);
  }

  function cancelEditing() {
    resetEditFields(post);
    setFormMessage(null);
    setIsEditing(false);
  }

  function resetTransientState() {
    setAssetMessage(null);
    setCopied(null);
    setDownloadingAssetKey(null);
    setFeedback('');
    setFormMessage(null);
    setIsEditing(false);
  }

  function resetEditFields(nextPost: MobileGeneratedPost | null) {
    if (!nextPost) return;

    setEditingTitle(nextPost.title || '');
    setEditingBody(nextPost.post_body || '');
    setEditingHashtags(nextPost.hashtags.map((tag) => `#${tag.replace(/^#/, '')}`).join(' '));
  }

  if (loading) {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
        <Text style={styles.muted}>{t('common.loading')}</Text>
      </View>
    );
  }

  if (!post) {
    return (
      <Screen>
        <BackButton />
        <EmptyState
          body={error || t('posts.detailMissingBody')}
          icon={<FileImage color={colors.accent} size={24} />}
          title={t('posts.detailMissingTitle')}
        />
      </Screen>
    );
  }

  return (
    <Screen contentStyle={styles.content}>
      <BackButton />

      <View style={styles.hero}>
        <View style={styles.heroTop}>
          <Text style={styles.heroMeta}>{generatedPostPlatformLabel(post.platform)} · {generatedPostContentTypeLabel(post.content_type)}</Text>
          <StatusPill post={post} />
        </View>
        <Text style={styles.heroTitle}>{post.title || t('posts.untitled')}</Text>
      </View>

      {error ? <Text style={styles.error}>{error}</Text> : null}
      {formMessage ? <Text style={styles.success}>{formMessage}</Text> : null}

      <AssetPreview
        assetMessage={assetMessage}
        downloadingAssetKey={downloadingAssetKey}
        onDownload={(asset) => void downloadAsset(asset)}
        onDownloadAll={(assets) => void downloadAssets(assets)}
        post={post}
      />

      {isEditing ? (
        <View style={styles.copyPanel}>
          <View style={styles.copyPanelHeader}>
            <Text style={styles.copyPanelTitle}>{t('posts.editTitle')}</Text>
            <Pressable accessibilityRole="button" onPress={cancelEditing} style={styles.textButton}>
              <Text style={styles.textButtonLabel}>{t('common.cancel')}</Text>
            </Pressable>
          </View>
          <View style={styles.copyPanelBody}>
            <View style={styles.field}>
              <Text style={styles.sectionTitle}>{t('posts.titleLabel')}</Text>
              <TextInput
                onChangeText={setEditingTitle}
                placeholder={t('posts.titlePlaceholder')}
                placeholderTextColor={colors.textMuted}
                style={styles.input}
                value={editingTitle}
              />
            </View>
            <View style={styles.field}>
              <Text style={styles.sectionTitle}>{t('posts.bodyLabel')}</Text>
              <TextInput
                multiline
                onChangeText={setEditingBody}
                placeholder={t('posts.bodyPlaceholder')}
                placeholderTextColor={colors.textMuted}
                style={[styles.input, styles.bodyInput]}
                textAlignVertical="top"
                value={editingBody}
              />
            </View>
            <View style={styles.field}>
              <Text style={styles.sectionTitle}>{t('posts.hashtagsLabel')}</Text>
              <TextInput
                multiline
                onChangeText={setEditingHashtags}
                placeholder={t('posts.hashtagsPlaceholder')}
                placeholderTextColor={colors.textMuted}
                style={styles.input}
                value={editingHashtags}
              />
            </View>
            <Button label={t('posts.saveEdits')} loading={saving} onPress={() => void saveCaption()} />
          </View>
        </View>
      ) : (
        <View style={styles.copyPanel}>
          <View style={styles.copyPanelHeader}>
            <Text style={styles.copyPanelTitle}>{t('posts.copyTitle')}</Text>
            <Pressable accessibilityRole="button" onPress={startEditing} style={styles.editButton}>
              <Pencil color={colors.accentPressed} size={16} />
              <Text style={styles.editButtonLabel}>{t('posts.edit')}</Text>
            </Pressable>
          </View>
          <View style={styles.copyPanelBody}>
            <View style={styles.copyRow}>
              <View style={styles.copyText}>
                <Text style={styles.sectionTitle}>{t('posts.titleLabel')}</Text>
                <Text style={styles.copyValue}>{post.title || t('posts.untitled')}</Text>
              </View>
              <CopyButton
                copied={copied === 'title'}
                disabled={!post.title}
                onPress={() => void copyText('title', post.title || '')}
              />
            </View>

            <View style={styles.divider} />

            <View style={styles.copyRow}>
              <View style={styles.copyText}>
                <Text style={styles.sectionTitle}>{t('posts.bodyLabel')}</Text>
                <Text style={styles.copyValue}>{copyBody || t('posts.noCaption')}</Text>
              </View>
              <CopyButton
                copied={copied === 'body'}
                disabled={!copyBody}
                onPress={() => void copyText('body', copyBody)}
              />
            </View>
          </View>
        </View>
      )}

      <View style={styles.panel}>
        <Text style={styles.assetsTitle}>{t('posts.regenerateTitle')}</Text>
        <Text style={styles.regenerateHint}>{canRegenerate ? t('posts.regenerateBody') : t('posts.regenerateUnavailable')}</Text>
        <TextInput
          multiline
          editable={canRegenerate}
          onChangeText={setFeedback}
          placeholder={t('posts.feedbackPlaceholder')}
          placeholderTextColor={colors.textMuted}
          style={[styles.input, styles.feedbackInput, !canRegenerate ? styles.inputDisabled : null]}
          textAlignVertical="top"
          value={feedback}
        />
        <Button
          disabled={!canRegenerate}
          label={t('posts.regenerate')}
          loading={regenerating}
          onPress={() => void requestAiConsent(regeneratePost)}
        />
      </View>
      {aiConsentSheet}
    </Screen>
  );
}

function BackButton() {
  return (
    <Pressable accessibilityRole="button" onPress={() => router.push('/(app)/posts')} style={styles.backButton}>
      <ChevronLeft color={colors.accentPressed} size={20} />
      <Text style={styles.backText}>{t('common.back')}</Text>
    </Pressable>
  );
}

function StatusPill({ post }: { post: MobileGeneratedPost }) {
  return (
    <View style={[styles.statusPill, { borderColor: generatedPostStatusColor(post.status) }]}>
      {generatedPostInProgress(post.status) ? <ActivityIndicator color={generatedPostStatusColor(post.status)} size="small" /> : null}
      <Text style={[styles.statusPillText, { color: generatedPostStatusColor(post.status) }]}>{generatedPostStatusLabel(post.status)}</Text>
    </View>
  );
}

function CopyButton({ copied, disabled, onPress }: { copied: boolean; disabled?: boolean; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      disabled={disabled}
      onPress={onPress}
      style={[styles.copyButton, disabled ? styles.disabledCopyButton : null]}
    >
      <ClipboardCopy color={disabled ? colors.disabled : colors.accentPressed} size={18} />
      <Text style={[styles.copyButtonText, disabled ? styles.disabledCopyText : null]}>{copied ? t('common.copied') : t('common.copy')}</Text>
    </Pressable>
  );
}

function AssetPreview({
  assetMessage,
  downloadingAssetKey,
  onDownload,
  onDownloadAll,
  post,
}: {
  assetMessage: string | null;
  downloadingAssetKey: number | 'all' | null;
  onDownload: (asset: MobileAsset) => void;
  onDownloadAll: (assets: MobileAsset[]) => void;
  post: MobileGeneratedPost;
}) {
  const { width } = useWindowDimensions();
  const [activeSlideIndex, setActiveSlideIndex] = useState(0);
  const processedImages = post.assets.output_images;
  const sourceImages = generatedPostSourceAssets(post);
  const imageAssets = processedImages.length > 0 ? processedImages : sourceImages;
  const videoAsset = post.assets.video?.url ? post.assets.video : null;
  const hasVideo = Boolean(videoAsset);
  const slideWidth = Math.max(260, Math.min(width - spacing.xl * 3.5, layout.assetPreviewMaxWidth));
  const snapInterval = slideWidth + spacing.md;

  function handleSlideshowScroll(event: NativeSyntheticEvent<NativeScrollEvent>) {
    const nextIndex = Math.round(event.nativeEvent.contentOffset.x / snapInterval);
    setActiveSlideIndex(Math.min(Math.max(nextIndex, 0), imageAssets.length - 1));
  }

  return (
    <View style={styles.assetsPanel}>
      <View style={styles.assetsHeader}>
        <Text style={styles.assetsTitle}>{hasVideo ? t('posts.videoSectionTitle') : t('posts.photosSectionTitle')}</Text>
      </View>

      {videoAsset ? (
        <View style={styles.videoStack}>
          <VideoPreview asset={videoAsset} />
          <DownloadButton
            downloading={downloadingAssetKey === videoAsset.id}
            onPress={() => onDownload(videoAsset)}
          />
          {assetMessage ? <DownloadFeedback message={assetMessage} /> : null}
        </View>
      ) : null}

      {!hasVideo && imageAssets.length > 0 ? (
        <View style={styles.slideshowStack}>
          <ScrollView
            horizontal
            contentContainerStyle={styles.slideshowContent}
            decelerationRate="fast"
            onMomentumScrollEnd={handleSlideshowScroll}
            showsHorizontalScrollIndicator={false}
            snapToInterval={snapInterval}
            snapToAlignment="start"
            style={styles.slideshowScroll}
          >
            {imageAssets.map((asset, index) => (
              <View key={`${asset.id}-${index}`} style={[styles.imageSlide, { width: slideWidth }, index === imageAssets.length - 1 ? styles.lastImageSlide : null]}>
                <View style={styles.imageAsset}>
                  {asset.url ? <Image resizeMode="cover" source={{ uri: asset.url }} style={styles.assetImage} /> : <View style={styles.assetPlaceholder} />}
                  <CompactDownloadButton
                    downloading={downloadingAssetKey === asset.id}
                    onPress={() => onDownload(asset)}
                  />
                  {imageAssets.length > 1 ? <SlideDots activeIndex={activeSlideIndex} count={imageAssets.length} /> : null}
                </View>
              </View>
            ))}
          </ScrollView>
          <DownloadButton
            downloading={downloadingAssetKey === 'all'}
            label={imageAssets.length > 1 ? t('posts.downloadAll', { count: imageAssets.length }) : t('common.download')}
            onPress={() => onDownloadAll(imageAssets)}
          />
          {assetMessage ? <DownloadFeedback message={assetMessage} /> : null}
        </View>
      ) : null}

      {!hasVideo && imageAssets.length === 0 ? (
        <EmptyState
          body={generatedPostInProgress(post.status) ? t('posts.assetsPendingBody') : t('posts.assetsEmptyBody')}
          icon={<Video color={colors.accent} size={24} />}
          title={generatedPostInProgress(post.status) ? t('posts.assetsPendingTitle') : t('posts.assetsEmptyTitle')}
        />
      ) : null}
    </View>
  );
}

function DownloadFeedback({ message }: { message: string }) {
  return (
    <View style={styles.downloadFeedback}>
      <CheckCircle2 color={colors.success} size={18} />
      <Text style={styles.downloadFeedbackText}>{message}</Text>
    </View>
  );
}

function CompactDownloadButton({ downloading, onPress }: { downloading: boolean; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ busy: downloading, disabled: downloading }}
      disabled={downloading}
      onPress={onPress}
      style={[styles.compactDownloadButton, downloading ? styles.downloadButtonDisabled : null]}
    >
      {downloading ? (
        <ActivityIndicator color={colors.surface} size="small" />
      ) : (
        <Download color={colors.surface} size={18} />
      )}
    </Pressable>
  );
}

function SlideDots({ activeIndex, count }: { activeIndex: number; count: number }) {
  return (
    <View style={styles.slideDots}>
      {Array.from({ length: count }).map((_, index) => (
        <View key={index} style={[styles.slideDot, index === activeIndex ? styles.slideDotActive : null]} />
      ))}
    </View>
  );
}

function DownloadButton({
  downloading,
  label = t('common.download'),
  onPress,
}: {
  downloading: boolean;
  label?: string;
  onPress: () => void;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ busy: downloading, disabled: downloading }}
      disabled={downloading}
      onPress={onPress}
      style={[styles.downloadButton, downloading ? styles.downloadButtonDisabled : null]}
    >
      {downloading ? (
        <ActivityIndicator color={colors.accentPressed} size="small" />
      ) : (
        <Download color={colors.accentPressed} size={20} />
      )}
      <Text style={styles.downloadButtonText}>{label}</Text>
    </Pressable>
  );
}

function VideoPreview({ asset }: { asset: MobileAsset }) {
  const player = useVideoPlayer(asset.url || '', (videoPlayer) => {
    videoPlayer.loop = true;
  });

  if (!asset.url) return null;

  return (
    <View style={styles.videoWrap}>
      <VideoView
        allowsFullscreen
        allowsPictureInPicture
        contentFit="contain"
        nativeControls
        player={player}
        style={styles.video}
      />
    </View>
  );
}

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

function downloadFilename(asset: MobileAsset): string {
  const extension = asset.filename.includes('.') ? '' : extensionForContentType(asset.content_type);
  return `dashi-${asset.id}-${asset.filename || 'asset'}${extension}`.replace(/[^a-z0-9._-]/gi, '-');
}

function extensionForContentType(contentType: string): string {
  if (contentType.includes('mp4')) return '.mp4';
  if (contentType.includes('png')) return '.png';
  if (contentType.includes('webp')) return '.webp';
  return '.jpg';
}

const styles = StyleSheet.create({
  content: {
    gap: spacing.md,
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
  backText: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  statusPill: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderRadius: radii.pill,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.xs,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  statusPillText: {
    ...typography.small,
    fontWeight: '700',
  },
  hero: {
    gap: spacing.sm,
    paddingBottom: spacing.sm,
  },
  heroTop: {
    alignItems: 'center',
    flexDirection: 'row',
    gap: spacing.md,
    justifyContent: 'space-between',
  },
  heroMeta: {
    ...typography.small,
    color: colors.textMuted,
    flex: 1,
    fontWeight: '700',
  },
  heroTitle: {
    ...typography.title,
    color: colors.text,
  },
  panel: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    gap: spacing.lg,
    padding: spacing.lg,
  },
  copyPanel: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    overflow: 'hidden',
  },
  copyPanelHeader: {
    alignItems: 'center',
    backgroundColor: colors.primary,
    borderBottomColor: colors.accentPressed,
    borderBottomWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    justifyContent: 'space-between',
    paddingHorizontal: spacing.lg,
    paddingVertical: spacing.md,
  },
  copyPanelTitle: {
    ...typography.heading,
    color: colors.surface,
    flex: 1,
  },
  copyPanelBody: {
    gap: spacing.lg,
    padding: spacing.lg,
  },
  cardHeader: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
    gap: spacing.md,
  },
  assetsPanel: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    gap: spacing.md,
    padding: spacing.lg,
  },
  field: {
    gap: spacing.xs,
  },
  editButton: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.surface,
    borderRadius: radii.pill,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.xs,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  editButtonLabel: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  textButton: {
    backgroundColor: colors.surface,
    borderRadius: radii.pill,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  textButtonLabel: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  input: {
    ...typography.body,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    color: colors.text,
    minHeight: 48,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  bodyInput: {
    minHeight: 150,
  },
  feedbackInput: {
    minHeight: 96,
  },
  inputDisabled: {
    backgroundColor: colors.surfaceMuted,
    color: colors.disabled,
  },
  regenerateHint: {
    ...typography.small,
    color: colors.textMuted,
  },
  copyRow: {
    alignItems: 'flex-start',
    flexDirection: 'row',
    gap: spacing.md,
  },
  copyText: {
    flex: 1,
    gap: spacing.xs,
  },
  sectionTitle: {
    ...typography.label,
    color: colors.text,
  },
  copyValue: {
    ...typography.body,
    color: colors.textMuted,
  },
  divider: {
    backgroundColor: colors.border,
    height: 1,
  },
  copyButton: {
    alignItems: 'center',
    backgroundColor: colors.accentSoft,
    borderColor: colors.accent,
    borderRadius: radii.pill,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.xs,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  disabledCopyButton: {
    backgroundColor: colors.surfaceMuted,
    borderColor: colors.border,
  },
  copyButtonText: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  disabledCopyText: {
    color: colors.disabled,
  },
  assetsHeader: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
  },
  assetsTitle: {
    ...typography.heading,
    color: colors.text,
  },
  videoWrap: {
    alignSelf: 'center',
    backgroundColor: colors.text,
    borderRadius: radii.md,
    maxWidth: layout.assetPreviewMaxWidth,
    overflow: 'hidden',
    width: '100%',
  },
  video: {
    aspectRatio: 4 / 5,
    width: '100%',
  },
  videoStack: {
    gap: spacing.md,
  },
  slideshowStack: {
    gap: spacing.sm,
  },
  slideshowScroll: {
    alignSelf: 'center',
    marginHorizontal: -spacing.xs,
    maxWidth: layout.assetPreviewMaxWidth,
    width: '100%',
  },
  slideshowContent: {
    paddingHorizontal: spacing.xs,
  },
  imageSlide: {
    marginRight: spacing.md,
  },
  lastImageSlide: {
    marginRight: 0,
  },
  imageAsset: {
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    overflow: 'hidden',
  },
  assetImage: {
    aspectRatio: 3 / 4,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  assetPlaceholder: {
    aspectRatio: 3 / 4,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  compactDownloadButton: {
    alignItems: 'center',
    backgroundColor: colors.text,
    borderRadius: radii.pill,
    bottom: spacing.sm,
    height: 42,
    justifyContent: 'center',
    position: 'absolute',
    right: spacing.sm,
    width: 42,
  },
  slideDots: {
    alignItems: 'center',
    alignSelf: 'center',
    backgroundColor: 'rgba(26, 20, 18, 0.54)',
    borderRadius: radii.pill,
    bottom: spacing.sm,
    flexDirection: 'row',
    gap: spacing.xs,
    justifyContent: 'center',
    paddingHorizontal: spacing.sm,
    paddingVertical: spacing.xs,
    position: 'absolute',
  },
  slideDot: {
    backgroundColor: 'rgba(255, 255, 255, 0.58)',
    borderRadius: radii.pill,
    height: 6,
    width: 6,
  },
  slideDotActive: {
    backgroundColor: colors.surface,
    width: 18,
  },
  downloadButton: {
    alignItems: 'center',
    alignSelf: 'stretch',
    backgroundColor: colors.accentSoft,
    borderColor: colors.accent,
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.sm,
    justifyContent: 'center',
    minHeight: 48,
    paddingHorizontal: spacing.md,
  },
  downloadButtonDisabled: {
    opacity: 0.55,
  },
  downloadButtonText: {
    ...typography.label,
    color: colors.accentPressed,
  },
  downloadFeedback: {
    alignItems: 'center',
    alignSelf: 'stretch',
    backgroundColor: colors.surfaceTeal,
    borderColor: colors.primarySoft,
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.sm,
    justifyContent: 'center',
    minHeight: 42,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  downloadFeedbackText: {
    ...typography.label,
    color: colors.primaryPressed,
    flexShrink: 1,
    fontWeight: '800',
    textAlign: 'center',
  },
  muted: {
    ...typography.small,
    color: colors.textMuted,
  },
  error: {
    ...typography.small,
    color: colors.danger,
  },
  success: {
    ...typography.small,
    color: colors.success,
  },
  center: {
    alignItems: 'center',
    backgroundColor: colors.background,
    flex: 1,
    gap: spacing.md,
    justifyContent: 'center',
  },
});
