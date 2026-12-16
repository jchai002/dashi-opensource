import type { GeneratedPostContentType, GeneratedPostPlatform, GeneratedPostStatus, MobileAsset, MobileGeneratedPost } from '@/api/types';
import { t } from '@/i18n';
import { colors } from '@/theme';

export function generatedPostStatusLabel(status: GeneratedPostStatus): string {
  switch (status) {
    case 'analyzing':
      return t('generate.status.analyzing');
    case 'planning':
      return t('generate.status.planning');
    case 'rendering':
      return t('generate.status.rendering');
    case 'ready':
      return t('generate.status.ready');
    case 'posted':
      return t('generate.status.posted');
    case 'failed':
      return t('generate.status.failed');
  }
}

export function generatedPostPlatformLabel(platform: GeneratedPostPlatform): string {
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

export function generatedPostContentTypeLabel(contentType: GeneratedPostContentType): string {
  switch (contentType) {
    case 'photo_post':
      return t('contentType.photo_post');
    case 'slideshow':
      return t('contentType.slideshow');
    case 'ai_video':
      return t('contentType.ai_video');
  }
}

export function generatedPostInProgress(status: GeneratedPostStatus): boolean {
  return ['analyzing', 'planning', 'rendering'].includes(status);
}

export function generatedPostStatusColor(status: GeneratedPostStatus): string {
  if (status === 'ready' || status === 'posted') return colors.success;
  if (status === 'failed') return colors.danger;
  return colors.primaryPressed;
}

export function generatedPostCopyBody(post: MobileGeneratedPost): string {
  const body = post.post_body?.trim() || '';
  const hashtags = post.hashtags.map((tag) => `#${tag.replace(/^#/, '')}`).join(' ');

  return [body, hashtags].filter(Boolean).join('\n\n');
}

export function generatedPostPreviewImage(post: MobileGeneratedPost): string | null {
  return (
    post.assets.preview_image?.url ||
    post.assets.output_images[0]?.url ||
    post.assets.photos[0]?.url ||
    post.media_items[0]?.thumbnail?.url ||
    post.media_items[0]?.asset?.url ||
    null
  );
}

export function generatedPostSourceAssets(post: MobileGeneratedPost): MobileAsset[] {
  if (post.assets.photos.length > 0) return post.assets.photos;

  return post.media_items
    .map((item) => item.asset || item.thumbnail)
    .filter((asset): asset is MobileAsset => Boolean(asset?.url));
}
