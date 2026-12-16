import { FileImage, Plus, Video } from 'lucide-react-native';
import { router, useFocusEffect, useLocalSearchParams } from 'expo-router';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ActivityIndicator, Image, Pressable, StyleSheet, Text, View } from 'react-native';
import { ApiRequestError } from '@/api/client';
import { getGeneratedPost, getGeneratedPosts } from '@/api/generatedPosts';
import type { MobileGeneratedPost } from '@/api/types';
import { Button } from '@/components/Button';
import { EmptyState } from '@/components/EmptyState';
import { Pill } from '@/components/Pill';
import { Screen } from '@/components/Screen';
import { ScreenHeader } from '@/components/ScreenHeader';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { colors, radii, shadows, spacing, typography } from '@/theme';
import GenerateScreen from '../generate';
import {
  generatedPostContentTypeLabel,
  generatedPostInProgress,
  generatedPostPlatformLabel,
  generatedPostPreviewImage,
  generatedPostStatusLabel,
} from '@/utils/generatedPosts';

type GeneratedPostsScreenProps = {
  emptyFallback?: 'creator' | 'empty_state';
};

export default function GeneratedPostsScreen({ emptyFallback = 'empty_state' }: GeneratedPostsScreenProps = {}) {
  const { token } = useSession();
  const params = useLocalSearchParams<{ created_post_id?: string }>();
  const [posts, setPosts] = useState<MobileGeneratedPost[]>([]);
  const [pendingPostIds, setPendingPostIds] = useState<number[]>([]);
  const pendingPostIdsRef = useRef<number[]>([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const createdPostId = Number(params.created_post_id);
  const watchedPostIds = useMemo(() => (
    uniqueNumbers([
      ...pendingPostIds,
      ...posts.filter((post) => generatedPostInProgress(post.status)).map((post) => post.id),
    ])
  ), [pendingPostIds, posts]);
  const hasActivePost = watchedPostIds.length > 0;

  useEffect(() => {
    void loadPosts();
  }, [token]);

  useEffect(() => {
    pendingPostIdsRef.current = pendingPostIds;
  }, [pendingPostIds]);

  useFocusEffect(
    useCallback(() => {
      void loadPosts({ quiet: true });
    }, [token]),
  );

  useEffect(() => {
    if (!token || Number.isNaN(createdPostId)) return;

    updatePendingPostIds((current) => uniqueNumbers([createdPostId, ...current]));
    void loadSinglePost(createdPostId);
  }, [token, createdPostId]);

  useEffect(() => {
    if (!token || !hasActivePost) return;

    const interval = setInterval(() => {
      void refreshActivePosts();
    }, 3500);

    return () => clearInterval(interval);
  }, [token, hasActivePost, watchedPostIds.join(',')]);

  async function loadPosts(options: { quiet?: boolean } = {}) {
    if (!token) return;
    if (!options.quiet) setRefreshing(true);
    setError(null);

    try {
      const response = await getGeneratedPosts(token);
      setPosts((current) => {
        const pendingIds = pendingPostIdsRef.current;
        const pinnedPendingPosts = current.filter((post) => pendingIds.includes(post.id) && generatedPostInProgress(post.status));
        return mergePosts(response.generated_posts, pinnedPendingPosts);
      });
    } catch (requestError) {
      setError(messageFromError(requestError, t('posts.loadError')));
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }

  async function loadSinglePost(id: number) {
    if (!token) return;

    try {
      const response = await getGeneratedPost(token, id);
      mergePost(response.generated_post);
    } catch (requestError) {
      setError(messageFromError(requestError, t('posts.loadError')));
    }
  }

  async function refreshActivePosts() {
    if (!token) return;

    await Promise.all(watchedPostIds.map(async (id) => {
      try {
        const response = await getGeneratedPost(token, id);
        mergePost(response.generated_post);
      } catch {
        // Keep the last visible state; the full-list refresh/focus path can surface errors.
      }
    }));

    void loadPosts({ quiet: true });
  }

  function mergePost(post: MobileGeneratedPost) {
    setPosts((current) => {
      const withoutPost = current.filter((item) => item.id !== post.id);
      return [post, ...withoutPost].sort((a, b) => timestampNumber(b.created_at) - timestampNumber(a.created_at));
    });

    if (!generatedPostInProgress(post.status)) {
      updatePendingPostIds((current) => current.filter((id) => id !== post.id));
    }
  }

  function updatePendingPostIds(updater: (current: number[]) => number[]) {
    setPendingPostIds((current) => {
      const next = updater(current);
      pendingPostIdsRef.current = next;
      return next;
    });
  }

  if (loading) {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
        <Text style={styles.muted}>{t('common.loading')}</Text>
      </View>
    );
  }

  if (!error && posts.length === 0 && emptyFallback === 'creator') {
    return <GenerateScreen showPostsLink={false} />;
  }

  return (
    <Screen contentStyle={styles.content}>
      <ScreenHeader
        accessory={<CreateButton />}
        title={t('posts.title')}
        subtitle={t('posts.subtitle')}
      />

      {error ? (
        <View style={styles.errorCard}>
          <Text style={styles.error}>{error}</Text>
          <Button label={t('common.retry')} loading={refreshing} onPress={() => void loadPosts()} variant="secondary" />
        </View>
      ) : null}

      {posts.length === 0 ? (
        <EmptyState
          body={t('posts.emptyBody')}
          icon={<FileImage color={colors.accent} size={24} />}
          title={t('posts.emptyTitle')}
        />
      ) : (
        <View style={styles.list}>
          {posts.map((post) => (
            <GeneratedPostCard key={post.id} post={post} />
          ))}
        </View>
      )}
    </Screen>
  );
}

function CreateButton() {
  return (
    <Pressable accessibilityRole="button" onPress={() => router.push('/(app)/generate')} style={styles.createButton}>
      <Plus color={colors.surface} size={18} />
      <Text style={styles.createButtonText}>{t('posts.create')}</Text>
    </Pressable>
  );
}

function GeneratedPostCard({ post }: { post: MobileGeneratedPost }) {
  const previewImage = generatedPostPreviewImage(post);
  const hasVideo = post.content_type === 'slideshow' || post.content_type === 'ai_video' || Boolean(post.assets.video?.url);
  const canOpenDetails = post.status === 'ready';

  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ disabled: !canOpenDetails }}
      disabled={!canOpenDetails}
      onPress={() => router.push({ pathname: '/(app)/posts/[id]', params: { id: String(post.id) } })}
      style={({ pressed }) => [styles.card, !canOpenDetails ? styles.cardDisabled : null, pressed ? styles.cardPressed : null]}
    >
      <View style={styles.preview}>
        {previewImage ? <Image source={{ uri: previewImage }} style={styles.previewImage} /> : <View style={styles.previewPlaceholder} />}
        <View style={styles.assetType}>
          {hasVideo ? <Video color={colors.surface} size={16} /> : <FileImage color={colors.surface} size={16} />}
        </View>
      </View>
      <View style={styles.cardCopy}>
        <View style={styles.cardTop}>
          <Pill label={generatedPostStatusLabel(post.status)} tone={post.status === 'failed' ? 'coral' : post.status === 'ready' || post.status === 'posted' ? 'teal' : 'neutral'} />
          {generatedPostInProgress(post.status) ? <ActivityIndicator color={colors.primaryPressed} size="small" /> : null}
        </View>
        <Text numberOfLines={2} style={styles.cardTitle}>{post.title || t('posts.untitled')}</Text>
        <Text style={styles.cardMeta}>
          {generatedPostPlatformLabel(post.platform)} · {generatedPostContentTypeLabel(post.content_type)}
        </Text>
      </View>
    </Pressable>
  );
}

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

function uniqueNumbers(values: number[]): number[] {
  return [...new Set(values.filter((value) => Number.isFinite(value)))];
}

function mergePosts(primary: MobileGeneratedPost[], pinned: MobileGeneratedPost[]): MobileGeneratedPost[] {
  const byId = new Map<number, MobileGeneratedPost>();
  [...pinned, ...primary].forEach((post) => byId.set(post.id, post));
  return [...byId.values()].sort((a, b) => timestampNumber(b.created_at) - timestampNumber(a.created_at));
}

function timestampNumber(value: string | null): number {
  return value ? new Date(value).getTime() : 0;
}

const styles = StyleSheet.create({
  content: {
    gap: spacing.lg,
  },
  list: {
    gap: spacing.md,
  },
  card: {
    ...shadows.card,
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    padding: spacing.md,
  },
  cardPressed: {
    opacity: 0.82,
  },
  cardDisabled: {
    opacity: 0.76,
  },
  preview: {
    borderRadius: radii.md,
    height: 96,
    overflow: 'hidden',
    width: 96,
  },
  previewImage: {
    backgroundColor: colors.surfaceMuted,
    height: '100%',
    width: '100%',
  },
  previewPlaceholder: {
    alignItems: 'center',
    backgroundColor: colors.surfaceMuted,
    height: '100%',
    justifyContent: 'center',
    width: '100%',
  },
  assetType: {
    alignItems: 'center',
    backgroundColor: colors.text,
    borderRadius: radii.pill,
    bottom: spacing.xs,
    height: 28,
    justifyContent: 'center',
    position: 'absolute',
    right: spacing.xs,
    width: 28,
  },
  cardCopy: {
    flex: 1,
    gap: spacing.sm,
    justifyContent: 'center',
  },
  cardTop: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
  },
  cardTitle: {
    ...typography.heading,
    color: colors.text,
  },
  cardMeta: {
    ...typography.small,
    color: colors.textMuted,
  },
  createButton: {
    alignItems: 'center',
    backgroundColor: colors.accent,
    borderRadius: radii.pill,
    flexDirection: 'row',
    gap: spacing.xs,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  createButtonText: {
    ...typography.small,
    color: colors.surface,
    fontWeight: '700',
  },
  errorCard: {
    backgroundColor: colors.surfaceCoral,
    borderColor: colors.danger,
    borderRadius: radii.lg,
    borderWidth: 1,
    gap: spacing.md,
    padding: spacing.lg,
  },
  error: {
    ...typography.small,
    color: colors.danger,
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
