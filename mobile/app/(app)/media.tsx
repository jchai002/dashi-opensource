import * as ImagePicker from 'expo-image-picker';
import { Camera, ImagePlus, Images } from 'lucide-react-native';
import { useEffect, useState } from 'react';
import { ActivityIndicator, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import { ApiRequestError } from '@/api/client';
import { deleteMediaItem, getMediaItems, uploadMediaItems } from '@/api/mediaItems';
import type { MobileMediaItem, UploadFile } from '@/api/types';
import { Button } from '@/components/Button';
import { EmptyState } from '@/components/EmptyState';
import { MediaTile } from '@/components/MediaTile';
import { Screen } from '@/components/Screen';
import { ScreenHeader } from '@/components/ScreenHeader';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { colors, layout, radii, spacing, typography } from '@/theme';

export default function MediaScreen() {
  const { width } = useWindowDimensions();
  const columns: 2 | 3 = width >= 768 ? 3 : 2;
  const contentWidth = Math.min(width - spacing.xl * 2, layout.screenMaxWidth);
  const tileWidth = Math.floor((contentWidth - spacing.sm * (columns - 1)) / columns);
  const { token } = useSession();
  const [items, setItems] = useState<MobileMediaItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  useEffect(() => {
    void loadMedia();
  }, [token]);

  async function loadMedia() {
    if (!token) return;

    setLoading(true);
    setError(null);

    try {
      const response = await getMediaItems(token);
      setItems(response.media_items);
    } catch (requestError) {
      setError(messageFromError(requestError, t('media.loadError')));
    } finally {
      setLoading(false);
    }
  }

  async function pickPhotos() {
    const permission = await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (!permission.granted) {
      setError(t('media.libraryDenied'));
      return;
    }

    const result = await ImagePicker.launchImageLibraryAsync({
      allowsMultipleSelection: true,
      mediaTypes: ImagePicker.MediaTypeOptions.Images,
      quality: 0.92,
    });

    if (result.canceled) return;
    await uploadAssets(result.assets.map(fileFromImageAsset));
  }

  async function takePhoto() {
    const permission = await ImagePicker.requestCameraPermissionsAsync();
    if (!permission.granted) {
      setError(t('media.cameraDenied'));
      return;
    }

    const result = await ImagePicker.launchCameraAsync({
      mediaTypes: ImagePicker.MediaTypeOptions.Images,
      quality: 0.92,
    });

    if (result.canceled) return;
    await uploadAssets(result.assets.map(fileFromImageAsset));
  }

  async function uploadAssets(files: UploadFile[]) {
    if (!token || files.length === 0) return;

    setUploading(true);
    setError(null);
    setNotice(null);

    try {
      const response = await uploadMediaItems(token, files);
      setItems((current) => mergeMediaItems([...response.media_items, ...response.duplicate_items], current));
      setNotice([
        t('media.uploadedCount', { count: response.counts.uploaded }),
        response.counts.duplicates > 0 ? t('media.duplicateCount', { count: response.counts.duplicates }) : null,
        response.errors.length > 0 ? t('media.skippedCount', { count: response.errors.length }) : null,
      ].filter(Boolean).join(' · '));
    } catch (requestError) {
      setError(messageFromError(requestError, t('media.uploadError')));
    } finally {
      setUploading(false);
    }
  }

  async function removeItem(item: MobileMediaItem) {
    if (!token) return;

    setError(null);

    try {
      await deleteMediaItem(token, item.id);
      setItems((current) => current.filter((candidate) => candidate.id !== item.id));
    } catch (requestError) {
      setError(messageFromError(requestError, t('errors.generic')));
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
    <Screen contentStyle={styles.content}>
      <ScreenHeader title={t('media.title')} subtitle={t('media.subtitle')} />

      <View style={styles.actions}>
        <Button
          disabled={uploading}
          icon={<ImagePlus color={colors.surface} size={20} />}
          label={t('media.pickPhotos')}
          loading={uploading}
          onPress={() => void pickPhotos()}
        />
        <Button
          disabled={uploading}
          icon={<Camera color={colors.accentPressed} size={20} />}
          label={t('media.takePhoto')}
          onPress={() => void takePhoto()}
          variant="secondary"
        />
      </View>

      {notice ? <Text style={styles.notice}>{notice}</Text> : null}
      {error ? <Text style={styles.error}>{error}</Text> : null}

      {items.length === 0 ? (
        <EmptyState
          body={t('media.empty')}
          icon={<Images color={colors.accent} size={24} />}
          title={t('media.emptyTitle')}
        />
      ) : (
        <View style={styles.grid}>
          {items.map((item) => (
            <MediaTile key={item.id} item={item} tileWidth={tileWidth} onDelete={(selected) => void removeItem(selected)} />
          ))}
        </View>
      )}
    </Screen>
  );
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

function messageFromError(error: unknown, fallback: string): string {
  if (error instanceof ApiRequestError) return error.message;
  if (error instanceof Error) return error.message;
  return fallback;
}

const styles = StyleSheet.create({
  content: {
    gap: spacing.lg,
  },
  actions: {
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.lg,
    borderWidth: 1,
    gap: spacing.md,
    padding: spacing.md,
  },
  grid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.sm,
    justifyContent: 'flex-start',
  },
  notice: {
    ...typography.small,
    color: colors.success,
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
