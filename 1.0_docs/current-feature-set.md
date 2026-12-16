# Dashi — Current Feature Set

This is the current product surface implemented in the codebase. Historical build plans live under `1.0_docs/implemented/`; the forward-looking plan lives in `roadmap.md`.

---

## Core Customer Response Pipeline

- Facebook Messenger, Instagram DM, Facebook comment, Instagram comment, and Google review inputs are normalized into `Conversation` and `Message` records.
- Rapid-fire inbound messages are batched before drafting so the owner receives one coherent draft instead of several fragmented replies.
- `Brain` builds platform-specific prompts for private DMs, public comments, and Google reviews.
- Customer-facing replies are drafted in the customer's language, with temporary notes taking priority over the permanent knowledge base.
- AI can mark simple acknowledgements as `[NO_RESPONSE]` so Dashi skips needless owner notifications.
- Drafts carry confidence tags and stored confidence scores.
- Owner can approve, reject, revise, retry failed sends, or handle drafts from the dashboard.
- Approved replies post back to Facebook, Instagram, or Google. Public comments use comment-specific outbound adapters.
- All approved customer replies, including booking confirmations, DMs, public comments, and Google reviews, use one versioned `OutboundDelivery` outbox and shared delivery/recovery jobs.
- The outbox freezes approved text. Explicit rate-limit rejections retry up to three attempts; uncertain sends pause for reconciliation instead of blindly resending. Owner approval notifications retain their separate sequential queue.
- Google reply edits create a new delivery version. Bulk review replies queue through the same sender and report queued counts rather than claiming delivery has completed.
- Failed draft generation retries through Active Job; failed or uncertain customer deliveries notify the owner.

## Owner Approval And Notifications

- Owner notifications support SMS, WhatsApp, and Telegram.
- Notification copy is localized with Rails i18n across the supported locale files.
- Telegram supports deep-link account linking, inline approve/skip buttons, retry/dismiss buttons, and KB suggestion callbacks.
- WhatsApp supports both Twilio WhatsApp and Meta Cloud API outbound paths.
- Notification delivery is sequential per business: Dashi only pushes one active owner approval at a time, with the rest queued.
- Pending notifications expire after `Message::NOTIFICATION_EXPIRY`.
- `OwnerIntentClassifier` handles non-`1`/`2` owner replies and classifies them as approve, reject, or revise across languages.
- If an owner texts Dashi without an active draft, the message routes to the operations assistant.

## AI Business Assistant

- The Business Assistant chat helps owners build and maintain their business profile.
- Before onboarding completion, `OnboardingAgentService` runs an interview-style conversation guided by business-type checklists.
- Owners can paste text, upload documents, upload menu images, or share website URLs.
- `DocumentExtractor` supports PDF, DOCX, XLS/XLSX, CSV, TXT, Markdown, and image OCR through Gemini vision.
- `WebsiteCrawler` fetches public website text, follows AI-selected useful internal links, and includes SSRF protections.
- The assistant extracts and merges permanent knowledge-base facts, and extracts temporary notes for time-bound conditions.
- After onboarding, `OperationsAgentService` becomes the owner's day-to-day assistant across web, SMS, WhatsApp, and Telegram.
- The operations assistant can update the knowledge base, add/remove temporary notes, accept/reject KB suggestions, resolve dates, answer business questions, and manage bookings.

## Knowledge Base And Learning

- Each business has a markdown knowledge base plus a temporary notes field.
- Temporary notes are included in response prompts and override permanent KB facts for relevant dates.
- Owner edits to drafts are analyzed by `AnalyzeEditJob`.
- Factual edits can produce `KbSuggestion` records that the owner can accept or reject.
- Accepted suggestions update the knowledge base through `ApplyKbSuggestionJob`.
- KB updates trigger `SyncBookableResourcesJob` to keep schedulable resources in sync.

## Bookings

- Dashi can extract bookable resources such as staff, tables, rooms, and stations from the knowledge base.
- Customer DMs can invoke booking tools during drafting when a business has active bookable resources.
- After owner approval (or configured auto-approval), customer booking actions and an `OutboundDelivery` commit in one database transaction. Booking-specific preparation uses the same sender as ordinary customer replies.
- Supported booking operations include create, cancel, update/reschedule, restore, schedule query, and customer lookup.
- Booking conflicts are checked against the database before mutation.
- If a conflict appears after approval, the complete plan rolls back and the owner is notified before any confirmation is sent.
- Confirmation failures retain committed appointments. Explicit rate-limit rejections retry up to three attempts; uncertain sends pause for operator reconciliation to avoid duplicates.
- The shared outbox recovery job requeues due customer deliveries and marks abandoned in-flight attempts as uncertain.
- The owner can manage bookings directly by texting the operations assistant.
- The dashboard has a bookings index with Turbo refreshes when bookings change.
- Businesses can require owner approval before customer-requested bookings are created.

## Platform Connections

- Google, Facebook, and Instagram OAuth flows create encrypted `PlatformConnection` records.
- Google Business Profile OAuth imports business profile details into the KB and starts review import.
- Google review polling supports initial import, incremental polling, token refresh, review replies, and bulk reply for unanswered reviews.
- Facebook OAuth connects Pages, subscribes them to Messenger/feed webhooks, and supports multiple pages.
- Instagram Business Login connects Instagram accounts, subscribes them to DM/comment webhooks, and refreshes expiring tokens.
- Manual platform connections support browser-extension cross-posting targets.
- Separate flags distinguish monitored OAuth connections from default posting targets.

## Content Bridge

- The Chrome extension extracts content from Xiaohongshu and Douyin pages.
- The server parses raw DOM/media payloads into structured `CrossPost` records.
- Media is downloaded and attached to the cross-post.
- AI adapts extracted content for Facebook, Instagram, and TikTok with platform-specific titles, captions, and hashtags.
- Owners can review and edit adapted text in the dashboard.
- Ready adaptations can publish through supported platform APIs or be handed to the browser extension for posting/prefill.
- The extension exposes posting flows for Facebook, Instagram, TikTok, and Xiaohongshu, plus Chrome Web Store packaging via `bin/publish-ext`.

## Generated Posts And Video

- The media library supports bulk uploads, deduplication by checksum, thumbnails, usage tracking, and reusable media selection.
- Generated posts support `photo_post`, `slideshow`, and an `ai_video` placeholder type.
- Owners can manually select photos or quick-create a post from automatically selected low-use media.
- The AI pipeline analyzes photos, plans composition/caption/hashtags, and renders output.
- Media-item analysis is cached to avoid repeated vision calls.
- Photo posts render output images through `ContentGenerator::PhotoPostRenderer`.
- Slideshows render MP4 through the Remotion project in `video_renderer/`.
- Remotion includes single-slide, grid, text, transitions, text overlays, Ken Burns animation, music support, and CJK font handling.
- Music tracks can be uploaded by admins, AI-classified, activated/deactivated, and selected by `MusicSelector`.
- Owners can edit captions/hashtags, regenerate with feedback, generate variants for another platform, publish to Facebook/Instagram through API, or mark posts as posted after browser posting.

## Dashboard And Admin

- Business dashboard shows DMs, comments, Google reviews, platform connection status, notification status, generated posts, cross-posts, and bookings.
- Settings include KB editor, temporary notes, timezone, notification channel, phone numbers, Telegram linking, platform connections, auto-reply modes, monitored/default posting targets, and booking-approval preference.
- Conversation pages show message threads and draft/final response lifecycle.
- Flash feedback uses toast partials and Turbo Stream updates.
- Admin users can view an admin dashboard, inspect businesses, impersonate users, and manage music tracks.

## Auth And Accounts

- Email/password signup uses email confirmation.
- Google OAuth sign-in is supported.
- Password reset and email change flows are implemented.
- OAuth users are protected from misleading password-reset flows.
- Users own one business; all dashboard data is scoped through `current_user.business`.
- Admin users are identified with an `admin` flag.
- QR login tokens support credential-light sign-in.

## Infrastructure And Tooling

- Rails 8 app with Hotwire, Turbo Streams, Tailwind CSS, DaisyUI, Solid Queue, Solid Cache, Solid Cable, and PostgreSQL.
- AI provider abstraction supports Gemini, Claude fallback, and mock provider.
- AI usage logging records caller, model, tokens, cost, and latency.
- Stripe billing scaffolding and per-business monthly usage limits separate AI inbox responses from AI content actions.
- Active Storage uses S3-compatible storage configuration.
- Production deployment uses Docker on a Google Cloud VM via `bin/deploy`.
- `bin/backup_db` dumps PostgreSQL and uploads backups to GCS using VM metadata credentials.
