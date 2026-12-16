import { apiRequest } from './client';
import type { AccountUpdateResponse, ChangeEmailInput, ChangePasswordInput, DeleteAccountInput, DeleteAccountResponse } from './types';

export function changeEmail(token: string, input: ChangeEmailInput): Promise<AccountUpdateResponse> {
  return apiRequest<AccountUpdateResponse>('/api/mobile/v1/account/change_email', {
    method: 'PATCH',
    token,
    body: input,
  });
}

export function changePassword(token: string, input: ChangePasswordInput): Promise<AccountUpdateResponse> {
  return apiRequest<AccountUpdateResponse>('/api/mobile/v1/account/change_password', {
    method: 'PATCH',
    token,
    body: input,
  });
}

export function deleteAccount(token: string, input: DeleteAccountInput): Promise<DeleteAccountResponse> {
  return apiRequest<DeleteAccountResponse>('/api/mobile/v1/account', {
    method: 'DELETE',
    token,
    body: input,
  });
}
