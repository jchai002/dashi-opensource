# Mobile AI Post Generator - Modular Milestone Breakdown

> **Status: Planned.** This file breaks the mobile AI post generator into
> independently testable milestones. The high-level plan lives in `plan.md`.

## Context

Native iOS/Android app for the AI post generation workflow only. Owners create
an account, build a business knowledge base, upload/select photos, generate
platform-ready posts, edit copy, and save finished images/videos to the phone's
camera roll.

The Rails web dashboard must stay stable. Mobile work should be isolated at the
API/controller boundary and reuse the existing model, service, job, AI, and
Active Storage layers wherever behavior is the same.

Source doc: `1.0_docs/mobile-ai-post-gen/plan.md`

---

## Isolation Rules

- Add mobile JSON endpoints under a new namespace: `Api::Mobile::V1`.
- Do not reuse web controllers. Existing web controllers are HTML/Turbo/session
  oriented and should remain untouched except for extracting shared logic.
- Reuse existing models, jobs, and services when the behavior is identical.
- Extract shared service objects from web controllers when both web and mobile
  need the same behavior.
- Mobile onboarding must not depend on `after_login_path` or notification setup.
- Mobile direct publishing is out of scope for MVP; save-to-camera-roll is the
  handoff.

---

## Implementation Order

Develop this as vertical slices. The API should lead each slice, and the mobile
app should follow close behind once the JSON contract is stable.

1. **Foundation:** A1-A3, then M1-M3.
2. **Onboarding:** A4, then M4.
3. **Media:** A5, then M5.
4. **Generation:** A6-A7, then M6-M7.
5. **Save + beta:** M8, then A8 hardening.

Only M1, M2, shared UI components, and placeholder navigation are worth doing
ahead of the API. Avoid building deep mobile screens against mocked contracts;
that creates avoidable rewrites when the Rails response shape changes.

---

## Two Parallel Tracks

```
API Track (A1-A8)                         Mobile App Track (M1-M8)
-----------------                         -----------------------
A1  API namespace + token auth            M1  Expo app scaffold
A2  Serializers + profile state           M2  API client + auth state
A3  Account endpoints                     M3  Auth screens
A4  Onboarding assistant API              M4  Onboarding chat
A5  Media service + API                   M5  Media library + upload
A6  Generated post service + API          M6  New post + generation status
A7  Asset download contract               M7  Post detail + editing
A8  API hardening + observability         M8  Camera roll save + beta build
```

---

## API Track

### A1: API Namespace + Token Auth

**Deliverable:** Mobile API requests authenticate with bearer tokens and return
consistent JSON errors without affecting web sessions.

**Files:**
- `db/migrate/XXX_create_mobile_sessions.rb`
  - user_id (FK), token_digest, device_name, user_agent, last_used_at,
    revoked_at, timestamps
- `app/models/mobile_session.rb`
  - belongs_to :user
  - generates raw token, stores digest only
  - scopes: active, revoked
  - methods: `revoke!`, `touch_used!`
- `app/controllers/api/mobile/v1/base_controller.rb`
  - `protect_from_forgery with: :null_session`
  - bearer-token auth
  - locale switching from header/param
  - JSON error helpers
  - `current_user`, `current_business`
- `config/routes.rb`
  - add `namespace :api do; namespace :mobile do; namespace :v1 ...`

**Tests:**
- `spec/models/mobile_session_spec.rb`
  - token digest storage, active/revoked scopes, revocation
- `spec/requests/api/mobile/v1/auth_spec.rb`
  - missing token returns 401
  - invalid token returns 401
  - revoked token returns 401
  - valid token exposes current business

**Dependencies:** None

---

### A2: Serializers + Mobile Profile State

**Deliverable:** Mobile API has a stable response shape for user, business,
onboarding state, media, generated posts, and assets.

**Files:**
- `app/serializers/mobile/user_serializer.rb`
- `app/serializers/mobile/business_serializer.rb`
- `app/serializers/mobile/assistant_message_serializer.rb`
- `app/serializers/mobile/media_item_serializer.rb`
- `app/serializers/mobile/generated_post_serializer.rb`
- `app/serializers/mobile/asset_serializer.rb`
- `app/models/business.rb`
  - add `content_onboarding_complete?` or equivalent mobile-safe predicate
  - do not change `after_login_path`
- `app/controllers/api/mobile/v1/profile_controller.rb`
  - `GET /api/mobile/v1/profile`
  - returns user, business, content onboarding state, feature flags

**Tests:**
- serializer specs for key fields and URL generation
- request spec for `GET /api/mobile/v1/profile`
- business model spec for content onboarding predicate

**Dependencies:** A1

---

### A3: Account Endpoints

**Deliverable:** Mobile users can sign up, log in, log out, and restore session
state through JSON endpoints.

**Files:**
- `app/controllers/api/mobile/v1/registrations_controller.rb`
  - `POST /signup`
  - creates email user, sends confirmation email
  - returns pending-confirmation JSON
- `app/controllers/api/mobile/v1/sessions_controller.rb`
  - `POST /login`
  - `DELETE /logout`
  - `GET /me`
  - returns mobile token + serialized profile
- Optional later: mobile-aware confirmation/deep-link handling in mailer views

**Tests:**
- request specs for signup success, duplicate email, invalid password
- request specs for unconfirmed login, bad password, OAuth password edge case
- logout revokes only the current mobile session
- `GET /me` restores profile from bearer token

**Dependencies:** A1, A2

---

### A4: Onboarding Assistant API

**Deliverable:** Mobile can run the existing KB onboarding chat without
notification setup and without using the web `BusinessAssistantController`.

**Files:**
- `app/controllers/api/mobile/v1/assistant_messages_controller.rb`
  - `GET /assistant_messages`
  - seeds onboarding with `OnboardingAgentService#start` if needed
  - skips technical seed user message in response
  - `POST /assistant_messages`
  - accepts text plus optional uploaded files
  - uses `DocumentContentExtractor.extract`
  - calls `OnboardingAgentService#reply`
- `app/controllers/api/mobile/v1/profile_controller.rb`
  - `PATCH /complete_onboarding`
- `app/serializers/mobile/assistant_message_serializer.rb`
  - include role, display text, upload/url summary when applicable

**Tests:**
- request specs for message list seeding
- request specs for text reply
- request specs for document/URL extraction path with mocked extractor
- request spec that onboarding completion sets `onboarded_at`
- service integration spec proving web assistant service is reused

**Dependencies:** A2, A3

---

### A5: Media Service + API

**Deliverable:** Mobile can upload, list, and delete media items through JSON,
while web media upload continues to behave exactly as before.

**Files:**
- `app/services/media_library/uploader.rb`
  - extracted from `MediaItemsController`
  - accepts business + files
  - computes checksums
  - deduplicates within business
  - attaches files
  - returns uploaded items, duplicate items, counts, and errors
- `app/controllers/media_items_controller.rb`
  - replace duplicated upload internals with `MediaLibrary::Uploader`
  - keep current HTML/JSON response behavior
- `app/controllers/api/mobile/v1/media_items_controller.rb`
  - `GET /media_items`
  - `POST /media_items`
  - `DELETE /media_items/:id`

**Tests:**
- `spec/services/media_library/uploader_spec.rb`
  - valid image upload
  - duplicate upload
  - mixed new/duplicate upload
  - invalid type/size
- web request specs still pass for `/media`
- mobile request specs for list, upload, delete, ownership scoping

**Dependencies:** A2, A3

---

### A6: Generated Post Service + API

**Deliverable:** Mobile can create, quick-create, view, edit, regenerate, and
delete generated posts through JSON while reusing the existing AI/rendering
pipeline.

**Files:**
- `app/services/generated_posts/creator.rb`
  - extracted from `GeneratedPostsController#create`
  - validates media ownership
  - creates `GeneratedPost`
  - creates `PostMediaItem` records in order
  - increments `times_selected`
  - enqueues `GeneratePostJob`
- `app/services/generated_posts/quick_creator.rb`
  - extracted from `GeneratedPostsController#quick_create`
  - preserves recent-media avoidance logic
- `app/services/generated_posts/caption_updater.rb`
  - parse/update title, body, hashtags
- `app/controllers/generated_posts_controller.rb`
  - use shared services where practical
  - preserve redirects, flashes, and Turbo behavior
- `app/controllers/api/mobile/v1/generated_posts_controller.rb`
  - `GET /generated_posts`
  - `POST /generated_posts`
  - `POST /generated_posts/quick_create`
  - `GET /generated_posts/:id`
  - `PATCH /generated_posts/:id/update_caption`
  - `POST /generated_posts/:id/regenerate`
  - `DELETE /generated_posts/:id`

**Tests:**
- service specs for creator, quick creator, caption updater
- existing web generated-post request specs remain green
- mobile request specs for all endpoints
- ownership scoping specs for posts/media
- job enqueue expectations for create, quick create, regenerate

**Dependencies:** A5

---

### A7: Asset Download Contract

**Deliverable:** Mobile receives reliable asset URLs that can be downloaded to a
local file and saved to the device media library.

**Files:**
- `app/controllers/api/mobile/v1/assets_controller.rb`
  - authenticated download/proxy endpoint for generated post output assets
  - scopes assets through `current_business.generated_posts`
  - returns correct content type, disposition, and filename
- `app/serializers/mobile/asset_serializer.rb`
  - asset kind: video/image
  - filename, content_type, byte_size, download_url
- `config/routes.rb`
  - nested asset route under generated posts, or signed asset path endpoint

**Tests:**
- request spec for video asset download
- request spec for photo-post image asset download
- another business cannot download assets
- missing asset returns JSON 404
- filenames keep `.mp4`, `.jpg`, `.png` extensions

**Dependencies:** A6

---

### A8: API Hardening + Observability

**Deliverable:** Mobile API has enough guardrails for beta use and enough
logging to debug issues without touching web behavior.

**Files:**
- `config/initializers/rack_attack.rb`
  - login/signup rate limits for mobile endpoints if not already covered
- `app/controllers/api/mobile/v1/base_controller.rb`
  - structured error rescue for validation, not found, rate limit, and AI limit
- optional `MobileApiLog` or tagged Rails logging
- documentation in `project.md` for mobile API gotchas as they appear

**Tests:**
- request specs for JSON errors on validation/not found/unauthorized
- rate-limit spec if configured
- smoke request spec across profile, media, generated post flow

**Dependencies:** A3, A4, A5, A6, A7

---

## Mobile App Track

### M1: Expo App Scaffold

**Deliverable:** `mobile/` Expo TypeScript app runs on iOS simulator/Expo Go and
loads a blank authenticated-app shell.

**Files:**
- `mobile/package.json`
- `mobile/app.json` or `mobile/app.config.ts`
- `mobile/tsconfig.json`
- `mobile/app/_layout.tsx`
- `mobile/src/config/env.ts`
- `mobile/src/theme/`

**Dependencies:**
- Expo React Native
- Expo Router
- TypeScript
- TanStack Query

**Tests:**
- `cd mobile && npm test` or typecheck command passes
- `npx expo start` boots without config errors

**Dependencies:** None

---

### M2: API Client + Auth State

**Deliverable:** Mobile app can store a token securely, attach auth headers, and
restore session state on app launch.

**Files:**
- `mobile/src/api/client.ts`
- `mobile/src/api/types.ts`
- `mobile/src/auth/sessionStore.ts`
- `mobile/src/auth/AuthProvider.tsx`
- `mobile/src/hooks/useSession.ts`

**Dependencies:**
- `expo-secure-store`
- TanStack Query

**Tests:**
- API client attaches bearer token
- 401 clears/restores auth state correctly
- SecureStore helper reads/writes/deletes token

**Dependencies:** M1, A1-A3

---

### M3: Auth Screens

**Deliverable:** Owner can sign up, log in, see pending email confirmation, and
log out from the app.

**Files:**
- `mobile/app/(auth)/login.tsx`
- `mobile/app/(auth)/signup.tsx`
- `mobile/app/(auth)/pending-confirmation.tsx`
- `mobile/app/(app)/settings.tsx`
- `mobile/src/components/FormField.tsx`
- `mobile/src/components/Button.tsx`

**Tests:**
- signup form validation
- login success navigates to onboarding/home based on profile state
- logout clears token

**Dependencies:** M2, A3

---

### M4: Onboarding Chat

**Deliverable:** New owner can build the KB from a mobile chat, upload a document
or paste a website URL, and mark onboarding complete.

**Files:**
- `mobile/app/(app)/onboarding.tsx`
- `mobile/src/api/assistantMessages.ts`
- `mobile/src/components/ChatMessage.tsx`
- `mobile/src/components/FileAttachmentButton.tsx`
- `mobile/src/components/KbPreviewSheet.tsx`

**Dependencies:**
- document picker package if document upload is included in MVP

**Tests:**
- message send mutation
- message list rendering
- file upload request construction
- complete onboarding mutation

**Dependencies:** M3, A4

---

### M5: Media Library + Upload

**Deliverable:** Owner can pick/take photos, upload them, see thumbnails, and
select media for post creation.

**Files:**
- `mobile/app/(app)/media.tsx`
- `mobile/src/api/mediaItems.ts`
- `mobile/src/components/MediaGrid.tsx`
- `mobile/src/components/MediaTile.tsx`
- `mobile/src/components/UploadProgress.tsx`

**Dependencies:**
- `expo-image-picker`

**Tests:**
- multipart upload builder
- media pagination/list rendering
- selected media state
- duplicate upload response display

**Dependencies:** M3, A5

---

### M6: New Post + Generation Status

**Deliverable:** Owner can create a generated post from selected media, choose
platform/content type, add an optional prompt, and watch generation progress.

**Files:**
- `mobile/app/(app)/posts/new.tsx`
- `mobile/app/(app)/posts/[id].tsx`
- `mobile/src/api/generatedPosts.ts`
- `mobile/src/components/PlatformPicker.tsx`
- `mobile/src/components/ContentTypePicker.tsx`
- `mobile/src/components/GenerationStatus.tsx`

**Tests:**
- create post mutation
- quick-create mutation
- status polling for analyzing/planning/rendering
- failed status display

**Dependencies:** M5, A6

---

### M7: Post Detail + Editing

**Deliverable:** Owner can preview generated output, edit title/caption/hashtags,
and regenerate with feedback.

**Files:**
- extend `mobile/app/(app)/posts/[id].tsx`
- `mobile/src/components/PostPreview.tsx`
- `mobile/src/components/CaptionEditor.tsx`
- `mobile/src/components/HashtagEditor.tsx`
- `mobile/src/components/RegenerateForm.tsx`

**Tests:**
- caption update mutation
- hashtag parsing/display
- regenerate mutation restarts polling
- image and video preview states

**Dependencies:** M6, A6, A7

---

### M8: Camera Roll Save + Beta Build

**Deliverable:** Owner can save generated MP4/JPG assets to camera roll on iOS
and Android, and the app is ready for internal beta distribution.

**Files:**
- `mobile/src/media/downloadAsset.ts`
- `mobile/src/media/saveToLibrary.ts`
- `mobile/src/components/SaveAssetButton.tsx`
- `mobile/eas.json`
- app icon/splash assets

**Dependencies:**
- `expo-file-system`
- `expo-media-library`

**Tests:**
- download helper preserves file extension
- save helper handles permission granted/denied/limited
- manual iOS save video/image
- manual Android save video/image
- EAS internal build config validates

**Dependencies:** M7, A7

---

## Dependency Graph

```
A1 -> A2 -> A3 -> A4
 |     |     |
 |     |     +-> A5 -> A6 -> A7 -> A8
 |     |         |     |
 |     |         |     +-> M7 -> M8
 |     |         +--------> M6 ----+
 |     +--------------------------> M2
 |
M1 -> M2 -> M3 -> M4
              \
               +-> M5 -> M6 -> M7 -> M8
```

## Suggested Build Order

### Phase 1 - API Foundation

1. **A1** - API namespace + token auth
2. **A2** - serializers + profile state
3. **A3** - account endpoints
4. **M1** - Expo scaffold
5. **M2** - API client + auth state
6. **M3** - auth screens

*Checkpoint: mobile can sign in, restore session, and read profile state without
touching the web app.*

### Phase 2 - Onboarding

7. **A4** - onboarding assistant API
8. **M4** - onboarding chat

*Checkpoint: a new mobile user can build a KB without notification setup.*

### Phase 3 - Media Library

9. **A5** - media service + API
10. **M5** - media library + upload

*Checkpoint: owner can upload/select reusable media from the phone.*

### Phase 4 - Generate Posts

11. **A6** - generated post service + API
12. **M6** - new post + generation status
13. **A7** - asset download contract
14. **M7** - post detail + editing

*Checkpoint: owner can generate a post, watch status, preview output, edit copy,
and regenerate.*

### Phase 5 - Save + Beta

15. **M8** - camera roll save + beta build
16. **A8** - API hardening + observability

*Checkpoint: owner can save generated assets to camera roll and the app is ready
for internal testing.*

---

## Verification

After each API milestone:

- `bundle exec rspec spec/models/mobile_session_spec.rb` (A1)
- `bundle exec rspec spec/serializers/mobile` (A2)
- `bundle exec rspec spec/requests/api/mobile/v1` (A1-A8)
- `bundle exec rspec spec/services/media_library/uploader_spec.rb` (A5)
- `bundle exec rspec spec/services/generated_posts` (A6)
- Existing web specs affected by shared services:
  - `bundle exec rspec spec/requests/media_items_spec.rb`
  - `bundle exec rspec spec/requests/generated_posts_spec.rb`

After each mobile milestone:

- `cd mobile && npm run typecheck`
- `cd mobile && npm test` when tests exist
- `cd mobile && npx expo start` smoke test
- Manual iOS/Android checks for camera, library, upload, video preview, and
  media-library save once M5-M8 are active

Full regression before beta:

- `bundle exec rspec`
- `npm test`
- `cd video_renderer && npm run build` or renderer smoke command
- `cd mobile && npm run typecheck`
- iOS internal build
- Android internal build
