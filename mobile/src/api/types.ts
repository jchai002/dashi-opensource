export type JsonRecord = Record<string, unknown>;

export type ApiErrorPayload = {
  error: {
    code: string;
    message: string;
    details?: JsonRecord;
  };
};

export type MobileUser = {
  id: number;
  email: string;
  name: string | null;
  avatar_url: string | null;
  provider: string;
  confirmed: boolean;
  has_password: boolean;
  unconfirmed_email: string | null;
  admin: boolean;
  created_at: string | null;
  updated_at: string | null;
};

export type MobileBusiness = {
  id: number;
  name: string | null;
  owner_name: string | null;
  preferred_language: string | null;
  timezone: string | null;
  knowledge_base: string | null;
  content_onboarding_complete: boolean;
  content_onboarding_completed_at: string | null;
  knowledge_base_present: boolean;
  knowledge_base_length: number;
  created_at: string | null;
  updated_at: string | null;
};

export type MobileProfile = {
  user: MobileUser;
  business: MobileBusiness | null;
  onboarding: {
    account_complete: boolean;
    business_created: boolean;
    content_complete: boolean;
    next_step: 'create_business' | 'content_onboarding' | 'ready';
  };
  feature_flags: {
    account_creation: boolean;
    knowledge_base_onboarding: boolean;
    media_upload: boolean;
    ai_post_generation: boolean;
    camera_roll_download: boolean;
    direct_publishing: boolean;
  };
};

export type MobileSessionPayload = {
  id: number;
  device_name: string | null;
  last_used_at: string | null;
  created_at: string | null;
};

export type AuthResponse = {
  authenticated: true;
  token_type: 'Bearer';
  token?: string;
  mobile_session: MobileSessionPayload;
  profile: MobileProfile;
};

export type SignupResponse = {
  status: 'pending_confirmation';
  confirmation_required: boolean;
  confirmation_email_sent: boolean;
  resent: boolean;
  user: MobileUser;
};

export type LoginInput = {
  email: string;
  password: string;
  device_name?: string;
};

export type SignupInput = {
  name: string;
  email: string;
  password: string;
  password_confirmation: string;
};

export type OAuthExchangeInput = {
  code: string;
  device_name?: string;
};

export type AppleLoginInput = {
  identity_token: string;
  email?: string;
  user_identifier?: string;
  device_name?: string;
  full_name?: {
    given_name?: string;
    family_name?: string;
    nickname?: string;
  };
};

export type MobileAsset = {
  id: number;
  filename: string;
  content_type: string;
  byte_size: number;
  checksum: string | null;
  kind: 'image' | 'video';
  url: string | null;
  download_url: string | null;
  created_at: string | null;
};

export type MobileAssistantMessage = {
  id: number;
  role: 'user' | 'assistant';
  content: string;
  display_text: string | null;
  channel: string;
  tool_data: JsonRecord | JsonRecord[];
  attachment_summary: {
    document_count: number;
    website_count: number;
  };
  created_at: string | null;
  updated_at: string | null;
};

export type AssistantMessagesResponse = {
  messages: MobileAssistantMessage[];
  profile: MobileProfile;
};

export type SendAssistantMessageResponse = AssistantMessagesResponse & {
  user_message: MobileAssistantMessage;
  assistant_message: MobileAssistantMessage;
};

export type MobileMediaItem = {
  id: number;
  media_type: 'image';
  source: 'upload' | 'platform_import';
  checksum: string | null;
  analyzed: boolean;
  analyzed_at: string | null;
  ai_analysis: JsonRecord;
  times_selected: number;
  times_posted: number;
  platform_post_counts: Record<string, number>;
  asset: MobileAsset | null;
  thumbnail: MobileAsset | null;
  created_at: string | null;
  updated_at: string | null;
};

export type GeneratedPostPlatform = 'facebook' | 'instagram' | 'tiktok' | 'xiaohongshu';
export type GeneratedPostContentType = 'photo_post' | 'slideshow' | 'ai_video';
export type GeneratedPostStatus = 'analyzing' | 'planning' | 'rendering' | 'ready' | 'posted' | 'failed';

export type MobileGeneratedPost = {
  id: number;
  platform: GeneratedPostPlatform;
  status: GeneratedPostStatus;
  content_type: GeneratedPostContentType;
  source: 'manual' | 'scheduled';
  title: string | null;
  post_body: string | null;
  hashtags: string[];
  user_prompt: string | null;
  owner_feedback: string | null;
  aspect_ratio: string | null;
  content_spec: JsonRecord;
  photo_analysis: JsonRecord[];
  publishing: boolean;
  publish_error: string | null;
  posted_at: string | null;
  render_duration_ms: number | null;
  ai_provider: string | null;
  ai_cost_cents: number | null;
  assets: {
    preview_image: MobileAsset | null;
    video: MobileAsset | null;
    output_images: MobileAsset[];
    photos: MobileAsset[];
  };
  media_items: MobileMediaItem[];
  created_at: string | null;
  updated_at: string | null;
};

export type MediaItemsResponse = {
  media_items: MobileMediaItem[];
  pagination: {
    page: number;
    per_page: number;
    has_more: boolean;
  };
};

export type UploadMediaItemsResponse = {
  media_items: MobileMediaItem[];
  duplicate_items: MobileMediaItem[];
  counts: {
    uploaded: number;
    duplicates: number;
  };
  errors: string[];
};

export type GeneratedPostsResponse = {
  generated_posts: MobileGeneratedPost[];
  pagination: {
    page: number;
    per_page: number;
    has_more: boolean;
  };
};

export type GeneratedPostResponse = {
  generated_post: MobileGeneratedPost;
};

export type CreateGeneratedPostInput = {
  platform: GeneratedPostPlatform;
  content_type: GeneratedPostContentType;
  user_prompt?: string;
  title?: string;
  media_item_ids: number[];
};

export type UpdateGeneratedPostCaptionInput = {
  title?: string;
  post_body?: string;
  hashtags?: string;
};

export type RegenerateGeneratedPostInput = {
  feedback?: string;
};

export type ChangeEmailInput = {
  new_email: string;
};

export type ChangePasswordInput = {
  current_password?: string;
  password: string;
  password_confirmation: string;
};

export type DeleteAccountInput = {
  password?: string;
};

export type AccountUpdateResponse = {
  status: 'pending_email_confirmation' | 'password_updated';
  message: string;
  profile: MobileProfile;
};

export type DeleteAccountResponse = {
  status: 'account_deleted';
  message: string;
};

export type UploadFile = {
  uri: string;
  name: string;
  type: string;
};
