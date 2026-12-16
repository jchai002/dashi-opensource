# Mobile AI Post Generator - Implementation Plan

Dashi already has the hard server-side pieces for AI post generation: media library uploads, cached photo analysis, AI planning, Remotion rendering, generated captions, regeneration, and finished image/video assets stored in Active Storage. A mobile app should reuse that Rails pipeline instead of rebuilding generation logic in React Native.

The mobile product should be a narrow owner-facing app: create an account, build the business knowledge base, upload/select media, generate a post, review/edit copy, and save the generated image/video to the phone's camera roll.

Detailed implementation milestones: `1.0_docs/mobile-ai-post-gen/milestones.md`.

---

## Codebase Findings

### What already exists

- Account creation exists for email/password and Google OAuth.
  - `RegistrationsController` creates unconfirmed email users.
  - `ConfirmationsController` confirms email users, creates their `Business`, signs them in, and sends them into onboarding.
  - `SessionsController` creates a `Business` on first Google OAuth login.
- Knowledge-base onboarding exists as an AI chat.
  - `BusinessAssistantController` wraps `OnboardingAgentService`.
  - The assistant accepts text, website URLs, and uploaded documents through `DocumentContentExtractor`.
  - `ExtractKnowledgeJob` updates `businesses.knowledge_base` and temporary notes after assistant exchanges.
- Media upload exists.
  - `MediaItemsController#create` accepts one or more image files, deduplicates by checksum, attaches files through Active Storage, and returns JSON for AJAX upload flows.
  - `MediaItem` already validates image content type and max size.
- AI post generation exists.
  - `GeneratedPostsController#create` creates a `GeneratedPost`, links selected `MediaItem` records, and enqueues `GeneratePostJob`.
  - `GeneratePostJob` runs analysis, creative strategy, planning, and rendering.
  - Finished slideshows attach `video`; photo posts attach `output_images`.
  - Owners can update title/caption/hashtags, regenerate with feedback, generate for another platform, publish, or mark posted.
- Mobile browser support partially exists.
  - The web show page exposes mobile copy buttons.
  - Generated videos use the Web Share API through `share_file_controller.js`.
  - Generated images currently rely on press-and-hold browser saving.

### What is missing for a native mobile MVP

- A real mobile JSON API.
  - Existing authenticated controllers mostly assume Rails sessions, redirects, Turbo, and HTML.
  - The only `/api/generated_posts` endpoint is for the Chrome extension's "mark posted" flow.
- Mobile token authentication.
  - Native React Native should not depend on a browser session cookie.
  - Add bearer-token auth stored on the device, preferably in secure storage.
- A content-only onboarding path.
  - Current `after_login_path` forces notification setup before the Business Assistant because the main product is reply approval.
  - For a mobile app that only generates posts, SMS/WhatsApp/Telegram notification setup should be optional or skipped.
- Native camera-roll saving.
  - The generated assets already exist as Active Storage blobs, but the app needs to download them to local file URIs and call a native media-library save API.
- Mobile-friendly progress.
  - Turbo Streams update the web UI today. Mobile can start with polling `GET /api/v1/generated_posts/:id`; Action Cable push can come later.

Conclusion: the proposed scope is mostly correct, but the MVP also needs API auth, mobile JSON endpoints, optional notification setup, progress polling, and native asset saving.

---

## React Native Recommendation

Use an Expo React Native app with one shared TypeScript codebase for iOS and Android.

Why this fits:

- The app is mostly forms, chat, upload, status tracking, previews, and local media saving.
- There are no heavy native-only features in the MVP.
- React Native supports shared code with small platform-specific branches when needed.
- Expo has maintained libraries for image picking, file download, secure token storage, OAuth browser flows, and saving assets to the user's media library.

Useful official references:

- React Native platform-specific code: https://reactnative.dev/docs/platform-specific-code.html
- Expo ImagePicker: https://docs.expo.dev/versions/latest/sdk/imagepicker/
- Expo FileSystem: https://docs.expo.dev/versions/latest/sdk/filesystem/
- Expo MediaLibrary: https://docs.expo.dev/versions/latest/sdk/media-library/
- Expo SecureStore: https://docs.expo.dev/versions/latest/sdk/securestore/
- Expo authentication/AuthSession: https://docs.expo.dev/develop/authentication/

---

## MVP Scope

### Include

- Email/password signup, login, logout, and session restore.
- Optional Google sign-in if OAuth setup time is acceptable.
- Email confirmation that opens the app through a deep link when possible.
- Business profile / KB onboarding chat.
- Website URL and document upload support for onboarding.
- Media library upload from camera roll and camera.
- Media library browsing and selecting.
- Generate post from selected media.
- Quick-generate from existing media.
- Show generation status.
- Preview generated image/video.
- Edit title, caption, and hashtags.
- Regenerate with owner feedback.
- Save generated images/videos to camera roll.

### Exclude From MVP

- Customer DM/comment/review inbox.
- Owner approval notifications over SMS, WhatsApp, or Telegram.
- Platform OAuth setup for Facebook/Instagram/Google.
- Direct publish to Facebook/Instagram.
- Chrome extension posting.
- Bookings.
- Admin.
- Content Bridge.
- Full desktop dashboard parity.

Direct publishing can be a later mobile phase. Saving to camera roll gives owners the simple workflow first: generate in Dashi, then post manually in the native social app.

---

## Product Flow

1. Owner opens the mobile app.
2. Owner signs up or signs in.
3. New owner enters the KB onboarding chat.
4. Owner answers questions, uploads a menu/service document, or shares a website URL.
5. Owner taps "Finish setup" once the KB has enough information.
6. Owner uploads/selects photos.
7. Owner chooses platform and content type.
8. Owner optionally adds a prompt.
9. Rails creates a `GeneratedPost` and runs the existing background pipeline.
10. Mobile app polls until the post becomes `ready` or `failed`.
11. Owner reviews media and copy.
12. Owner edits/regenerates if needed.
13. Owner taps "Save to Photos" / "Save to Camera Roll".
14. App downloads the asset and saves it locally through native media-library APIs.

---

## Backend Plan

Add new API routes under `Api::V1` and leave the existing web/Turbo controllers and Chrome extension API untouched.

### Phase 1 - API Foundation

Add mobile-friendly API infrastructure:

| Area | Plan |
|---|---|
| Auth token model | Add `ApiToken` or `MobileSession` with `user_id`, digest, last used timestamp, optional device name, and revocation timestamp. Store only token digests server-side. |
| API base controller | Add `Api::V1::BaseController` with bearer-token auth, JSON errors, locale handling, and `current_user/current_business`. |
| Error shape | Standardize `{ error: { code, message } }`. |
| Serialization | Add small serializer methods/objects for business, assistant messages, media items, generated posts, and assets. Keep it simple; no new serializer gem required. |
| Rate limiting | Reuse `rack-attack` where useful; add login/signup upload limits if needed. |
| Tests | Add request specs for auth failures, ownership scoping, and happy paths. |

Candidate routes:

```ruby
namespace :api do
  namespace :v1 do
    post "signup", to: "registrations#create"
    post "login", to: "sessions#create"
    delete "logout", to: "sessions#destroy"
    get "me", to: "sessions#show"

    resource :business_profile, only: [:show, :update] do
      patch :complete_onboarding
    end

    resources :assistant_messages, only: [:index, :create]
    resources :media_items, only: [:index, :create, :destroy]
    resources :generated_posts, only: [:index, :create, :show, :destroy] do
      post :quick_create, on: :collection
      patch :update_caption, on: :member
      post :regenerate, on: :member
    end
  end
end
```

### Phase 2 - Mobile Account Creation

Implement API signup/login without changing the web flow.

- `POST /api/v1/signup`
  - Creates an email user.
  - Sends confirmation email.
  - Returns a pending-confirmation response.
- `GET /confirm`
  - Keep the existing web confirmation URL.
  - Add mobile deep-link support in the email template later if needed.
- `POST /api/v1/login`
  - Authenticates confirmed users.
  - Returns bearer token and current business state.
- `GET /api/v1/me`
  - Restores session from token.
  - Returns user, business, onboarding state, and feature flags.

Important mobile-specific change:

- Do not require notification setup before KB onboarding for this app.
- Add a content-focused onboarding predicate or API state, for example:
  - `business.content_onboarding_complete?`
  - true when `onboarded_at` is present or KB is sufficient.

The current `Business#onboarding_complete?` can still drive the web dashboard, but mobile should not be blocked by `contact_info_saved?`.

### Phase 3 - KB Onboarding API

Reuse `OnboardingAgentService`; do not create a separate mobile assistant.

Endpoints:

- `GET /api/v1/assistant_messages`
  - Starts the assistant if needed.
  - Returns chronological messages, skipping the seed user message just like the web UI.
- `POST /api/v1/assistant_messages`
  - Accepts text, website URLs embedded in text, and optional files.
  - Calls `DocumentContentExtractor.extract`.
  - Calls `OnboardingAgentService#reply`.
  - Returns the new user message, assistant message, current KB/TN preview, and whether extraction is still running.
- `PATCH /api/v1/business_profile/complete_onboarding`
  - Sets `onboarded_at`.

Implementation notes:

- Keep the service behavior identical across web and mobile.
- Return a `kb_preview` and `temporary_notes_preview` so mobile can show progress.
- If `ExtractKnowledgeJob` is async, mobile can poll `GET /api/v1/business_profile` after sending a message.

### Phase 4 - Media API

Reuse `MediaItemsController` logic, but expose a clean JSON API instead of server-rendered card HTML.

Endpoints:

- `GET /api/v1/media_items`
  - Paginated list.
  - Returns id, thumbnail URL, original URL if needed, created date, analysis status, and usage counts.
- `POST /api/v1/media_items`
  - Multipart upload: `files[]`.
  - Reuse checksum dedup logic.
  - Return uploaded and duplicate items.
- `DELETE /api/v1/media_items/:id`
  - Scoped to `current_business`.

Mobile upload behavior:

- Use `expo-image-picker` to select photos or take a photo.
- Upload selected assets as multipart form data.
- Keep the existing server-side max file size and content-type validation.
- Preserve dedup behavior so repeated camera-roll uploads do not duplicate records.

### Phase 5 - Generated Post API

Reuse `GeneratedPost`, `PostMediaItem`, `GeneratePostJob`, `VideoGenerator::*`, and `ContentGenerator::PhotoPostRenderer`.

Endpoints:

- `GET /api/v1/generated_posts`
  - Recent posts.
- `POST /api/v1/generated_posts`
  - Params: `platform`, `content_type`, `user_prompt`, `media_item_ids[]`.
  - Same validation as web.
  - Enqueue `GeneratePostJob`.
- `POST /api/v1/generated_posts/quick_create`
  - Params: `platform`, `content_type`.
  - Same auto-selection behavior as web.
- `GET /api/v1/generated_posts/:id`
  - Returns full status, copy, spec summary, selected media, and output assets.
- `PATCH /api/v1/generated_posts/:id/update_caption`
  - Update title, body, hashtags.
- `POST /api/v1/generated_posts/:id/regenerate`
  - Same feedback-based regeneration as web.
- `DELETE /api/v1/generated_posts/:id`
  - Delete generated post.

Generated post response shape:

```json
{
  "id": 123,
  "status": "ready",
  "platform": "instagram",
  "content_type": "slideshow",
  "title": "Weekend Specials",
  "post_body": "Fresh dishes all weekend...",
  "hashtags": ["food", "local"],
  "assets": [
    {
      "kind": "video",
      "filename": "generated.mp4",
      "content_type": "video/mp4",
      "download_url": "https://app.example.com/rails/active_storage/blobs/proxy/..."
    }
  ]
}
```

Progress:

- Start with polling every 2-4 seconds while status is `analyzing`, `planning`, or `rendering`.
- Later, add Action Cable authentication for push updates if polling feels slow or wasteful.

### Phase 6 - Camera Roll Save

Rails should return authenticated asset download URLs. The mobile app should:

1. Download the asset to a local cache path with a real file extension using Expo FileSystem.
2. Request media-library permissions when needed.
3. Call `MediaLibrary.saveToLibraryAsync(localUri)`.
4. Show a success toast or a permission recovery screen.

Notes:

- Expo MediaLibrary requires a local URI; on Android it must be a `file:///` path.
- Keep filenames/extensions correct (`.mp4`, `.jpg`, `.png`) because media-library saving depends on them.
- If proxy URLs require auth headers, prefer an API asset endpoint that accepts bearer auth and streams the blob. If direct URL download is simpler, issue short-lived signed URLs from Rails.

---

## Mobile App Plan

Place the app in a new top-level `mobile/` directory.

Suggested stack:

- Expo React Native with TypeScript.
- Expo Router for navigation.
- TanStack Query for API fetching, mutations, polling, and cache invalidation.
- `expo-secure-store` for auth token storage.
- `expo-image-picker` for selecting/taking photos.
- `expo-file-system` for asset downloads.
- `expo-media-library` for saving generated files to camera roll.
- A tiny API client module with typed request/response objects.

Suggested screens:

| Screen | Purpose |
|---|---|
| Auth | Sign in, sign up, pending email confirmation. |
| Onboarding chat | Build KB through assistant messages and document/website uploads. |
| Home | Primary "Generate Post" action plus recent generated posts. |
| Media library | Upload, browse, select, delete. |
| New post | Platform, content type, selected media, optional prompt. |
| Post detail | Status, preview, copy editor, regenerate, save to camera roll. |
| Settings | Logout, account basics, optional notification setup later. |

Design principle:

- Build the mobile app around the post-generation workflow, not the existing dashboard navigation.
- Avoid exposing reply automation, bookings, platform OAuth, or admin concepts in the first release.

---

## Testing Plan

Backend:

- Request specs for every `/api/v1` endpoint.
- Auth scoping specs proving one business cannot read another business's media or posts.
- Signup/login specs for confirmed, unconfirmed, invalid, and OAuth-password edge cases.
- Media upload specs for duplicate, invalid type, empty upload, and max-size validation.
- Generated post specs for create, quick create, status show, update caption, regenerate, and failed ownership.

Mobile:

- Unit tests for API client auth header behavior.
- Unit tests for generated-post polling state transitions.
- Unit tests for save-to-camera-roll helper with mocked FileSystem/MediaLibrary.
- Manual QA on iOS and Android for:
  - first signup
  - email confirmation
  - photo upload from library
  - camera capture upload
  - slideshow generation
  - photo-post generation
  - video save
  - image save
  - denied photo permissions

---

## Rollout Plan

### Milestone 1 - Rails API skeleton

- Add bearer-token auth.
- Add `/api/v1/me`, login, logout.
- Add JSON serializers.
- Add request specs.

### Milestone 2 - Mobile onboarding

- Add assistant message API.
- Add content-only onboarding completion.
- Build Auth and Onboarding screens.
- Verify KB creation works without notification setup.

### Milestone 3 - Media upload

- Add media JSON API.
- Build media picker/upload screens.
- Verify image upload, dedup, thumbnails, and pagination.

### Milestone 4 - Generate posts

- Add generated post JSON API.
- Build New Post and Post Detail screens.
- Poll generation status.
- Support copy editing and regeneration.

### Milestone 5 - Save to camera roll

- Return reliable asset download URLs.
- Implement local download and `MediaLibrary.saveToLibraryAsync`.
- QA save behavior on iOS and Android.

### Milestone 6 - Beta hardening

- Add app logging for API failures.
- Improve empty/error states.
- Add upload progress.
- Add retry for failed generation.
- Test production storage URLs.
- Prepare TestFlight and Play internal testing builds.

---

## Open Decisions

- Whether mobile signup should require email confirmation before entering onboarding, or allow limited onboarding before confirmation.
- Whether Google sign-in is MVP or Phase 2.
- Whether generated asset URLs should be short-lived signed URLs or API streaming endpoints.
- Whether notification setup should stay completely out of the mobile app or live in Settings as an optional later step.
- Whether direct Facebook/Instagram publishing should be mobile Phase 2 or kept web-only until demand is proven.
