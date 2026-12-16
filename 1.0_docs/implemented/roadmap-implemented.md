# Dashi — Implemented Features

Everything below is built, tested, and in the codebase.

### Core Customer Response Pipeline
- Facebook Messenger webhook receives customer messages
- Instagram DM webhook receives customer messages
- Google Business Profile review polling
- Messages normalized into Conversation + Message records
- Brain injects full KB into system prompt, drafts a response via Claude
- AI draft sent to owner via SMS, WhatsApp, or Telegram (in owner's language via i18n)
- Owner replies "1" to approve, "2" to reject, or types feedback for revision
- Approved/edited response posted back to original platform (Facebook, Instagram, Google)
- Messages expire after 24 hours with no owner response
- Per-platform auto-reply toggle (skip owner approval, auto-send AI draft)

### Authentication & Multi-Tenancy
- User model with `has_secure_password` (Rails 8 auth generator)
- OAuth login: Google, Facebook, Instagram
- Email confirmation + password reset
- User belongs to Business (1:1)
- Admin flag on User
- All data queries scoped by `current_user.business`
- Webhooks route by `facebook_page_id` / platform connection, not `Business.first`

### Onboarding
- KB setup page (paste/edit markdown)
- Notification setup (SMS/WhatsApp/Telegram linking)
- Platform connection during onboarding (OAuth + manual URL entry)

### Platform Integrations (Inbound — Monitoring)
- **Facebook** — OAuth, Messenger DM webhooks, comment webhooks, reply adapter
- **Instagram** — OAuth, DM webhooks, reply adapter, token refresh job
- **Google Business Profile** — OAuth, review polling job, review reply adapter
- **Telegram** — Bot API webhook for owner notifications

### Platform Integrations (Outbound — Publishing)
- **Facebook** — Post and Reel publishing via Graph API
- **Instagram** — Post and Reel publishing via Graph API
- **TikTok** — Posting via Content Bridge Chrome extension (prefill mode)
- **Xiaohongshu** — Posting via Content Bridge Chrome extension (prefill mode)

### Notification Channels (Owner Alerts)
- SMS via Twilio
- WhatsApp via Twilio
- Telegram via Bot API
- i18n templates in 25 languages for notification chrome

### AI Provider Abstraction
- Abstract `AI::Provider` base class with `#draft` method
- `AI::Providers::ClaudeProvider` — Claude for message drafting
- `AI::Providers::GeminiProvider` — Gemini Flash for vision analysis, content planning
- `AI::Providers::MockProvider` — testing
- `AI::Response` data object (text, model, latency_ms, tokens, cost_cents)
- `Billing::UsageLimiter` — monthly inbox/content quota checks backed by usage events and Stripe plan state
- `AI::UsageLogger` — logs every AI call with cost/tokens/latency to `ai_usage_logs` table

### Edit Learning Loop (Basic)
- `AnalyzeEditJob` fires when owner edits an AI draft
- AI classifies the edit → generates `KbSuggestion` if factual correction
- `KbSuggestionNotifyJob` notifies owner of pending suggestions
- `ApplyKbSuggestionJob` updates KB when owner accepts
- `kb_suggestions` table tracks: suggested text, status (pending/accepted/rejected/expired)

### Content Bridge (Chrome Extension + Server)
- Chrome extension (`extension/`) for Xiaohongshu + Douyin content extraction
- Content scripts read DOM natively (text, images, video URLs, meta tags)
- `POST /api/cb/parse` → `ParseContentJob` structures content via Gemini
- `ContentBridge::MediaDownloader` downloads media from CDN URLs
- `AdaptContentJob` translates/formats for Facebook, Instagram, TikTok
- Owner reviews/edits adaptations in Dashi dashboard
- Publishing via extension prefill (facebook-post.js, instagram-post.js, tiktok-post.js, xiaohongshu-post.js)
- `cross_posts` + `content_adaptations` models with full status tracking
- API endpoints: parse, adapt, show, posted

### Video Content Generation
- `VideoContent` model → `GenerateVideoJob` pipeline
- `VideoGenerator::Analyzer` — Gemini Flash vision analysis (categories, quality, colors)
- `VideoGenerator::Planner` — AI composition planning (slides, layouts, text overlays, captions)
- `VideoGenerator::Renderer` — calls Remotion Node.js sidecar to render MP4
- Remotion project (`video_renderer/`) with SingleSlide, GridSlide, TextSlide, TextOverlay, Ken Burns animations, transitions, music library, Chinese font support
- Photo upload + media library (`media_items` model) with AI classification
- Dashboard UI: upload photos, select platform, preview storyboard, edit caption/hashtags, watch video, download MP4
- Multi-platform generation (Xiaohongshu, Instagram, TikTok, Facebook)
- `ContentGenerator::PhotoPostRenderer` for image posts (no video)
- Quick-create flow, regenerate, generate-for-platform

### Dashboard & Admin
- Business settings: KB editor, notification preferences, platform connections, auto-reply toggles
- Conversation list and thread view with chat bubbles
- Message status badges, draft vs. final comparison
- Generated posts list with status badges, preview, publish
- Media library browser with usage stats
- Cross-posts list with adaptation cards
- Admin dashboard for admin users
