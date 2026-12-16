import { apiFormRequest, apiRequest } from './client';
import type { AssistantMessagesResponse, SendAssistantMessageResponse, UploadFile } from './types';

export function getAssistantMessages(token: string): Promise<AssistantMessagesResponse> {
  return apiRequest<AssistantMessagesResponse>('/api/mobile/v1/assistant_messages', { token });
}

export function sendAssistantMessage(token: string, input: { content: string; files?: UploadFile[] }): Promise<SendAssistantMessageResponse> {
  const body = new FormData();
  body.append('content', input.content);

  input.files?.forEach((file) => {
    body.append('files[]', file as unknown as Blob);
  });

  return apiFormRequest<SendAssistantMessageResponse>('/api/mobile/v1/assistant_messages', {
    token,
    body,
  });
}
