import { apiRequest } from './client';
import type {
  CreateGeneratedPostInput,
  GeneratedPostContentType,
  GeneratedPostPlatform,
  GeneratedPostResponse,
  GeneratedPostsResponse,
  RegenerateGeneratedPostInput,
  UpdateGeneratedPostCaptionInput,
} from './types';

export function getGeneratedPosts(token: string, page = 1): Promise<GeneratedPostsResponse> {
  return apiRequest<GeneratedPostsResponse>(`/api/mobile/v1/generated_posts?page=${page}`, { token });
}

export function getGeneratedPost(token: string, id: number): Promise<GeneratedPostResponse> {
  return apiRequest<GeneratedPostResponse>(`/api/mobile/v1/generated_posts/${id}`, { token });
}

export function createGeneratedPost(token: string, input: CreateGeneratedPostInput): Promise<GeneratedPostResponse> {
  return apiRequest<GeneratedPostResponse>('/api/mobile/v1/generated_posts', {
    method: 'POST',
    token,
    body: input,
  });
}

export function quickCreateGeneratedPost(
  token: string,
  input: { platform: GeneratedPostPlatform; content_type: GeneratedPostContentType },
): Promise<GeneratedPostResponse> {
  return apiRequest<GeneratedPostResponse>('/api/mobile/v1/generated_posts/quick_create', {
    method: 'POST',
    token,
    body: input,
  });
}

export function updateGeneratedPostCaption(
  token: string,
  id: number,
  input: UpdateGeneratedPostCaptionInput,
): Promise<GeneratedPostResponse> {
  return apiRequest<GeneratedPostResponse>(`/api/mobile/v1/generated_posts/${id}/update_caption`, {
    method: 'PATCH',
    token,
    body: input,
  });
}

export function regenerateGeneratedPost(
  token: string,
  id: number,
  input: RegenerateGeneratedPostInput,
): Promise<GeneratedPostResponse> {
  return apiRequest<GeneratedPostResponse>(`/api/mobile/v1/generated_posts/${id}/regenerate`, {
    method: 'POST',
    token,
    body: input,
  });
}
