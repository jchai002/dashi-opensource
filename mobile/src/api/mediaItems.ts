import { apiFormRequest, apiRequest } from './client';
import type { MediaItemsResponse, UploadFile, UploadMediaItemsResponse } from './types';

export function getMediaItems(token: string, page = 1): Promise<MediaItemsResponse> {
  return apiRequest<MediaItemsResponse>(`/api/mobile/v1/media_items?page=${page}`, { token });
}

export function uploadMediaItems(token: string, files: UploadFile[]): Promise<UploadMediaItemsResponse> {
  const body = new FormData();

  files.forEach((file) => {
    body.append('files[]', file as unknown as Blob);
  });

  return apiFormRequest<UploadMediaItemsResponse>('/api/mobile/v1/media_items', {
    token,
    body,
  });
}

export function deleteMediaItem(token: string, id: number): Promise<{ status: 'deleted'; id: number }> {
  return apiRequest<{ status: 'deleted'; id: number }>(`/api/mobile/v1/media_items/${id}`, {
    method: 'DELETE',
    token,
  });
}
