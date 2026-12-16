import * as ImagePicker from 'expo-image-picker';
import { CheckCircle2, ChevronDown, ChevronUp, ImagePlus, Images, ListChecks, Upload, WandSparkles } from 'lucide-react-native';
import { router } from 'expo-router';
import type { ReactNode } from 'react';
import { useEffect, useState } from 'react';
import { ActivityIndicator, Image, Pressable, StyleSheet, Text, TextInput, useWindowDimensions, View } from 'react-native';
import { ApiRequestError } from '@/api/client';
import { createGeneratedPost, quickCreateGeneratedPost } from '@/api/generatedPosts';
import { getMediaItems, uploadMediaItems } from '@/api/mediaItems';
import type { GeneratedPostContentType, GeneratedPostPlatform, MobileMediaItem, UploadFile } from '@/api/types';
import { Button } from '@/components/Button';
import { EmptyState } from '@/components/EmptyState';
import { Pill } from '@/components/Pill';
import { Screen } from '@/components/Screen';
import { ScreenHeader } from '@/components/ScreenHeader';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { useAiConsent } from '@/privacy/useAiConsent';
import { colors, layout, radii, shadows, spacing, typography } from '@/theme';

const PLATFORMS: GeneratedPostPlatform[] = ['instagram', 'facebook', 'tiktok', 'xiaohongshu'];
const CONTENT_TYPES: GeneratedPostContentType[] = ['slideshow', 'photo_post'];
const MAX_SELECTED_MEDIA = 20;
const UPLOAD_LIMIT = 8;
type MediaMode = 'quick' | 'manual';

type GenerateScreenProps = {
  showPostsLink?: boolean;
};

export default function GenerateScreen({ showPostsLink = true }: GenerateScreenProps = {}) {
  const { width } = useWindowDimensions();
  const { token } = useSession();
  const { aiConsentSheet, requestAiConsent } = useAiConsent();
  const [mediaItems, setMediaItems] = useState<MobileMediaItem[]>([]);
  const [selectedIds, setSelectedIds] = useState<number[]>([]);
  const [platform, setPlatform] = useState<GeneratedPostPlatform>('instagram');
  const [contentType, setContentType] = useState<GeneratedPostContentType>('slideshow');
  const [prompt, setPrompt] = useState('');
  const [mediaMode, setMediaMode] = useState<MediaMode>('manual');
  const [platformOpen, setPlatformOpen] = useState(false);
  const [mediaLibraryOpen, setMediaLibraryOpen] = useState(false);
  const [loading, setLoading] = useState(true);
  const [generating, setGenerating] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const selectedCount = selectedIds.length;
  const mediaColumns: 2 | 3 = width >= 768 ? 3 : 2;
  const contentWidth = Math.min(width - spacing.xl * 2, layout.screenMaxWidth);
  const mediaTileWidth = Math.floor((contentWidth - spacing.sm * (mediaColumns - 1)) / mediaColumns);
  const canGenerate = mediaMode === 'quick' ? !generating && !uploading : selectedCount > 0 && !generating && !uploading;

  useEffect(() => {
    void loadTools();
  }, [token]);

  async function loadTools() {
    if (!token) return;

    setLoading(true);
    setError(null);

    try {
      const response = await getMediaItems(token);
      setMediaItems(response.media_items);
    } catch (requestError) {
      setError(messageFromError(requestError, t('generate.loadError')));
    } finally {
      setLoading(false);
    }
  }

  function choosePlatform(nextPlatform: GeneratedPostPlatform) {
    setPlatform(nextPlatform);
    setPlatformOpen(false);
    if (nextPlatform === 'tiktok' && contentType === 'photo_post') {
      setContentType('slideshow');
    }
  }

  function chooseContentType(nextContentType: GeneratedPostContentType) {
    if (platform === 'tiktok' && nextContentType === 'photo_post') return;
    setContentType(nextContentType);
  }

  function toggleMedia(item: MobileMediaItem) {
    setError(null);
    setMediaMode('manual');
    if (!selectedIds.includes(item.id) && selectedIds.length >= MAX_SELECTED_MEDIA) {
      setError(t('generate.validation.selectionLimit', { count: MAX_SELECTED_MEDIA }));
      return;
    }

    setSelectedIds((current) => (
      current.includes(item.id) ? current.filter((id) => id !== item.id) : addSelectedId(current, item.id)
    ));
  }

  async function uploadNewPhotos() {
    if (!token || uploading) return;

    setMediaMode('manual');
    const permission = await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (!permission.granted) {
      setError(t('media.libraryDenied'));
      return;
    }

    const result = await ImagePicker.launchImageLibraryAsync({
      allowsMultipleSelection: true,
      mediaTypes: ImagePicker.MediaTypeOptions.Images,
      quality: 0.92,
      selectionLimit: UPLOAD_LIMIT,
    });

    if (result.canceled) return;

    const limitedAssets = result.assets.slice(0, UPLOAD_LIMIT);
    setUploading(true);
    setError(null);

    try {
      const response = await uploadMediaItems(token, limitedAssets.map(fileFromImageAsset));
      const uploadedItems = [...response.media_items, ...response.duplicate_items];
      setMediaItems((current) => mergeMediaItems(uploadedItems, current));
      setSelectedIds((current) => uploadedItems.reduce((ids, item) => addSelectedId(ids, item.id), current));
      setMediaLibraryOpen(true);
      if (result.assets.length > UPLOAD_LIMIT) setError(t('generate.validation.uploadLimit', { count: UPLOAD_LIMIT }));
    } catch (requestError) {
      setError(messageFromError(requestError, t('media.uploadError')));
    } finally {
      setUploading(false);
    }
  }

  async function generatePost() {
    if (!token || generating) return;
    if (mediaMode === 'quick') {
      await quickGenerate();
      return;
    }

    if (selectedIds.length === 0) {
      setError(t('generate.validation.mediaRequired'));
      return;
    }

    setGenerating(true);
    setError(null);

    try {
      const response = await createGeneratedPost(token, {
        platform,
        content_type: contentType,
        user_prompt: prompt.trim() || undefined,
        media_item_ids: selectedIds,
      });
      router.replace({ pathname: '/(app)/posts', params: { created_post_id: String(response.generated_post.id) } });
    } catch (requestError) {
      setError(messageFromError(requestError, t('generate.createError')));
    } finally {
      setGenerating(false);
    }
  }

  async function quickGenerate() {
    if (!token || generating) return;

    setGenerating(true);
    setError(null);

    try {
      const response = await quickCreateGeneratedPost(token, { platform, content_type: contentType });
      router.replace({ pathname: '/(app)/posts', params: { created_post_id: String(response.generated_post.id) } });
    } catch (requestError) {
      setError(messageFromError(requestError, t('generate.createError')));
    } finally {
      setGenerating(false);
    }
  }

  function selectQuickMode() {
    setMediaMode('quick');
    setPrompt('');
    setMediaLibraryOpen(false);
    setError(null);
  }

  function toggleMediaLibrary() {
    setMediaMode('manual');
    setMediaLibraryOpen((open) => !open);
    setError(null);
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
    <Screen contentStyle={styles.content}>
      <ScreenHeader
        accessory={showPostsLink ? <HeaderLink /> : undefined}
        title={t('generate.title')}
      />

      <View style={styles.section}>
        <Text style={styles.sectionTitle}>{t('generate.contentType')}</Text>
        <View style={styles.segmentRow}>
          {CONTENT_TYPES.map((item) => (
            <SegmentButton
              key={item}
              active={contentType === item}
              disabled={platform === 'tiktok' && item === 'photo_post'}
              label={contentTypeLabel(item)}
              onPress={() => chooseContentType(item)}
            />
          ))}
        </View>
      </View>

      <View style={styles.section}>
        <Text style={styles.sectionTitle}>{t('generate.platform')}</Text>
        <Pressable accessibilityRole="button" onPress={() => setPlatformOpen((open) => !open)} style={styles.dropdownButton}>
          <Text style={styles.dropdownText}>{platformLabel(platform)}</Text>
          <ChevronDown color={colors.accentPressed} size={20} />
        </Pressable>
        {platformOpen ? (
          <View style={styles.dropdownMenu}>
            {PLATFORMS.map((item) => (
              <Pressable key={item} accessibilityRole="button" onPress={() => choosePlatform(item)} style={styles.dropdownItem}>
                <Text style={[styles.dropdownItemText, platform === item ? styles.dropdownItemTextActive : null]}>{platformLabel(item)}</Text>
                {platform === item ? <CheckCircle2 color={colors.accentPressed} size={18} /> : null}
              </Pressable>
            ))}
          </View>
        ) : null}
      </View>

      {error ? <Text style={styles.error}>{error}</Text> : null}

      <View style={styles.section}>
        <View style={styles.sectionHeader}>
          <Text style={styles.sectionTitle}>{t('generate.mediaSource')}</Text>
          <Pill
            label={mediaMode === 'quick' ? t('generate.quickPost') : t('generate.selectedPhotos', { count: selectedCount })}
            tone={mediaMode === 'quick' || selectedCount > 0 ? 'coral' : 'neutral'}
          />
        </View>

        <View style={styles.mediaOptions}>
          <MediaOption
            active={mediaMode === 'quick'}
            body={t('generate.quickCreateBody')}
            disabled={generating || uploading}
            icon={<WandSparkles color={colors.accent} size={22} />}
            title={t('generate.quickPost')}
            onPress={selectQuickMode}
          />
          <MediaOption
            body={t('generate.uploadNewPhotosBody', { count: UPLOAD_LIMIT })}
            disabled={generating || uploading}
            icon={<Upload color={colors.accentPressed} size={22} />}
            loading={uploading}
            title={t('generate.uploadNewPhotos')}
            onPress={() => void uploadNewPhotos()}
          />
          <MediaOption
            active={mediaMode === 'manual' && mediaLibraryOpen}
            body={mediaLibraryOpen ? t('generate.collapseLibraryBody') : t('generate.chooseLibraryBody', { count: selectedCount })}
            icon={<Images color={colors.accentPressed} size={22} />}
            title={mediaLibraryOpen ? t('generate.collapseLibrary') : t('generate.chooseLibrary')}
            trailing={mediaLibraryOpen ? <ChevronUp color={colors.textMuted} size={18} /> : <ChevronDown color={colors.textMuted} size={18} />}
            onPress={toggleMediaLibrary}
          />
        </View>

        {mediaLibraryOpen ? (
          mediaItems.length === 0 ? (
            <EmptyState
              body={t('generate.noMediaBody')}
              icon={<ImagePlus color={colors.accent} size={24} />}
              title={t('generate.noMediaTitle')}
            />
          ) : (
            <View style={styles.grid}>
              {mediaItems.map((item) => (
                <SelectableMediaTile
                  key={item.id}
                  item={item}
                  tileWidth={mediaTileWidth}
                  selected={selectedIds.includes(item.id)}
                  onPress={() => toggleMedia(item)}
                />
              ))}
            </View>
          )
        ) : null}
      </View>

      {mediaMode === 'manual' ? (
        <View style={styles.section}>
          <Text style={styles.sectionTitle}>{t('generate.prompt')}</Text>
          <TextInput
            multiline
            onChangeText={setPrompt}
            placeholder={t('generate.promptPlaceholder')}
            placeholderTextColor={colors.textMuted}
            style={styles.prompt}
            value={prompt}
          />
        </View>
      ) : null}

      <Button
        disabled={!canGenerate}
        icon={<WandSparkles color={colors.surface} size={20} />}
        label={t('generate.generate')}
        loading={generating}
        onPress={() => void requestAiConsent(generatePost)}
      />
      <Text style={styles.aiNotice}>{t('generate.aiNotice')}</Text>
      {aiConsentSheet}
    </Screen>
  );
}

function HeaderLink() {
  return (
    <Pressable accessibilityRole="button" onPress={() => router.push('/(app)/posts')} style={styles.headerLink}>
      <ListChecks color={colors.accentPressed} size={18} />
      <Text style={styles.headerLinkText}>{t('generate.backToPosts')}</Text>
    </Pressable>
  );
}

function MediaOption({
  active,
  body,
  disabled,
  icon,
  loading,
  onPress,
  title,
  trailing,
}: {
  active?: boolean;
  body: string;
  disabled?: boolean;
  icon: ReactNode;
  loading?: boolean;
  onPress: () => void;
  title: string;
  trailing?: ReactNode;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ busy: loading, disabled, selected: active }}
      disabled={disabled}
      onPress={onPress}
      style={[styles.mediaOption, active ? styles.mediaOptionActive : null, disabled ? styles.mediaOptionDisabled : null]}
    >
      <View style={styles.mediaOptionIcon}>{loading ? <ActivityIndicator color={colors.accentPressed} /> : icon}</View>
      <View style={styles.mediaOptionCopy}>
        <Text style={styles.mediaOptionTitle}>{title}</Text>
        <Text style={styles.mediaOptionBody}>{body}</Text>
      </View>
      {trailing ? <View style={styles.mediaOptionTrailing}>{trailing}</View> : null}
    </Pressable>
  );
}

function SelectableMediaTile({
  item,
  selected,
  tileWidth,
  onPress,
}: {
  item: MobileMediaItem;
  selected: boolean;
  tileWidth: number;
  onPress: () => void;
}) {
  const imageUrl = item.thumbnail?.url || item.asset?.url;

  return (
    <Pressable accessibilityRole="button" onPress={onPress} style={[styles.mediaTile, { width: tileWidth }, selected ? styles.mediaTileSelected : null]}>
      {imageUrl ? <Image source={{ uri: imageUrl }} style={styles.mediaImage} /> : <View style={styles.mediaPlaceholder} />}
      {selected ? (
        <View style={styles.checkBadge}>
          <CheckCircle2 color={colors.surface} size={18} />
        </View>
      ) : null}
    </Pressable>
  );
}

function SegmentButton({ active, disabled, label, onPress }: { active: boolean; disabled?: boolean; label: string; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      disabled={disabled}
      onPress={onPress}
      style={[styles.segment, active ? styles.segmentActive : null, disabled ? styles.segmentDisabled : null]}
    >
      <Text style={[styles.segmentText, active ? styles.segmentTextActive : null, disabled ? styles.segmentTextDisabled : null]}>{label}</Text>
    </Pressable>
  );
}

function platformLabel(platform: GeneratedPostPlatform): string {
  switch (platform) {
    case 'facebook':
      return t('platform.facebook');
    case 'instagram':
      return t('platform.instagram');
    case 'tiktok':
      return t('platform.tiktok');
    case 'xiaohongshu':
      return t('platform.xiaohongshu');
  }
}

function contentTypeLabel(contentType: GeneratedPostContentType): string {
  switch (contentType) {
    case 'photo_post':
      return t('contentType.photo_post');
    case 'slideshow':
      return t('contentType.slideshow');
    case 'ai_video':
      return t('contentType.ai_video');
  }
}

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

function fileFromImageAsset(asset: ImagePicker.ImagePickerAsset, index: number): UploadFile {
  return {
    uri: asset.uri,
    name: asset.fileName || fallbackImageName(asset, index),
    type: asset.mimeType || 'image/jpeg',
  };
}

function fallbackImageName(asset: ImagePicker.ImagePickerAsset, index: number): string {
  const id = asset.assetId || `${Date.now()}-${index}`;
  return `photo-${id.replace(/[^a-z0-9_-]/gi, '-')}.jpg`;
}

function mergeMediaItems(newItems: MobileMediaItem[], currentItems: MobileMediaItem[]): MobileMediaItem[] {
  const seen = new Set<number>();
  return [...newItems, ...currentItems].filter((item) => {
    if (seen.has(item.id)) return false;
    seen.add(item.id);
    return true;
  });
}

function addSelectedId(current: number[], id: number): number[] {
  if (current.includes(id)) return current;
  if (current.length >= MAX_SELECTED_MEDIA) return current;
  return [...current, id];
}

const styles = StyleSheet.create({
  content: {
    gap: spacing.lg,
  },
  section: {
    gap: spacing.md,
  },
  sectionHeader: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
  },
  sectionTitle: {
    ...typography.label,
    color: colors.text,
  },
  segmentRow: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.sm,
  },
  segment: {
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.pill,
    borderWidth: 1,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  segmentActive: {
    backgroundColor: colors.accent,
    borderColor: colors.accent,
  },
  segmentDisabled: {
    opacity: 0.42,
  },
  segmentText: {
    ...typography.label,
    color: colors.textMuted,
  },
  segmentTextActive: {
    color: colors.surface,
  },
  segmentTextDisabled: {
    color: colors.disabled,
  },
  dropdownButton: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 54,
    paddingHorizontal: spacing.md,
  },
  dropdownText: {
    ...typography.body,
    color: colors.text,
    fontWeight: '700',
  },
  dropdownMenu: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    overflow: 'hidden',
  },
  dropdownItem: {
    alignItems: 'center',
    borderBottomColor: colors.border,
    borderBottomWidth: 1,
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 48,
    paddingHorizontal: spacing.md,
  },
  dropdownItemText: {
    ...typography.body,
    color: colors.textMuted,
  },
  dropdownItemTextActive: {
    color: colors.accentPressed,
    fontWeight: '700',
  },
  headerLink: {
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
  headerLinkText: {
    ...typography.small,
    color: colors.accentPressed,
    fontWeight: '700',
  },
  prompt: {
    ...typography.body,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    color: colors.text,
    minHeight: 92,
    padding: spacing.md,
    textAlignVertical: 'top',
  },
  quickCard: {
    ...shadows.card,
    alignItems: 'center',
    backgroundColor: colors.surfaceCoral,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    padding: spacing.lg,
  },
  quickIcon: {
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderRadius: radii.md,
    height: 44,
    justifyContent: 'center',
    width: 44,
  },
  quickCopy: {
    flex: 1,
    gap: spacing.xs,
  },
  quickTitle: {
    ...typography.label,
    color: colors.text,
  },
  quickText: {
    ...typography.small,
    color: colors.textMuted,
  },
  quickButton: {
    minWidth: 116,
  },
  mediaOptions: {
    gap: spacing.md,
  },
  mediaOption: {
    ...shadows.card,
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    padding: spacing.lg,
  },
  mediaOptionActive: {
    backgroundColor: colors.accentSoft,
    borderColor: colors.accent,
    borderWidth: 2,
  },
  mediaOptionDisabled: {
    opacity: 0.55,
  },
  mediaOptionIcon: {
    alignItems: 'center',
    backgroundColor: colors.accentSoft,
    borderRadius: radii.md,
    height: 46,
    justifyContent: 'center',
    width: 46,
  },
  mediaOptionCopy: {
    flex: 1,
    gap: spacing.xs,
  },
  mediaOptionTrailing: {
    alignItems: 'center',
    justifyContent: 'center',
    paddingStart: spacing.xs,
  },
  mediaOptionTitle: {
    ...typography.body,
    color: colors.text,
    fontWeight: '800',
  },
  mediaOptionBody: {
    ...typography.small,
    color: colors.textMuted,
    fontWeight: '500',
  },
  grid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.sm,
    justifyContent: 'flex-start',
  },
  mediaTile: {
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    overflow: 'hidden',
  },
  mediaTileSelected: {
    borderColor: colors.accent,
    borderWidth: 2,
  },
  mediaImage: {
    aspectRatio: 1,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  mediaPlaceholder: {
    aspectRatio: 1,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  checkBadge: {
    alignItems: 'center',
    backgroundColor: colors.accent,
    borderRadius: radii.pill,
    height: 28,
    justifyContent: 'center',
    position: 'absolute',
    right: spacing.xs,
    top: spacing.xs,
    width: 28,
  },
  error: {
    ...typography.small,
    color: colors.danger,
  },
  aiNotice: {
    ...typography.small,
    color: colors.textMuted,
    textAlign: 'center',
  },
  muted: {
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
