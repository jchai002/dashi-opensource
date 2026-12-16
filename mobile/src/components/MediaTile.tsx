import { Image, Pressable, StyleSheet, Text, View } from 'react-native';
import { Trash2 } from 'lucide-react-native';
import type { MobileMediaItem } from '@/api/types';
import { t } from '@/i18n';
import { colors, radii, spacing, typography } from '@/theme';

type MediaTileProps = {
  item: MobileMediaItem;
  tileWidth: number;
  onDelete: (item: MobileMediaItem) => void;
};

export function MediaTile({ item, tileWidth, onDelete }: MediaTileProps) {
  const imageUrl = item.thumbnail?.url || item.asset?.url;

  return (
    <View style={[styles.tile, { width: tileWidth }]}>
      {imageUrl ? <Image source={{ uri: imageUrl }} style={styles.image} /> : <View style={styles.placeholder} />}
      <View style={styles.footer}>
        <Text style={styles.meta}>{t('media.timesUsed', { count: item.times_selected })}</Text>
        <Pressable accessibilityLabel={t('media.delete')} accessibilityRole="button" onPress={() => onDelete(item)} style={styles.deleteButton}>
          <Trash2 color={colors.danger} size={16} />
        </Pressable>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  tile: {
    backgroundColor: colors.surface,
    borderColor: colors.border,
    borderRadius: radii.md,
    borderWidth: 1,
    overflow: 'hidden',
  },
  image: {
    aspectRatio: 1,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  placeholder: {
    aspectRatio: 1,
    backgroundColor: colors.surfaceMuted,
    width: '100%',
  },
  footer: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 44,
    paddingHorizontal: spacing.md,
  },
  meta: {
    ...typography.small,
    color: colors.textMuted,
  },
  deleteButton: {
    alignItems: 'center',
    borderRadius: radii.pill,
    height: 32,
    justifyContent: 'center',
    width: 32,
  },
});
