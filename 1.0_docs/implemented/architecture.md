# Dashi — Architecture

## System Overview

Dashi monitors a business's online channels for customer messages, drafts AI responses using a per-business knowledge base, and sends drafts to the owner via SMS/WhatsApp for one-tap approval. The owner approves or edits via their messaging app — no dashboard required for day-to-day use (though one exists).

A secondary feature, Content Bridge, lets owners cross-post content from Chinese social platforms (Xiaohongshu, Douyin) to Western platforms (Facebook, Instagram, TikTok) via a Chrome extension and AI translation.

### Core Loop (Customer Response)

```
Customer messages on Facebook/Google/Instagram
  → Platform webhook (or poll) hits Dashi
  → Inbound adapter normalizes to Conversation + Message
  → Brain reads KB + conversation history → drafts response
  → Outbound adapter sends draft to owner via SMS/WhatsApp
  → Owner replies "1" to approve (or types feedback for revision)
  → Platform reply adapter posts response back to the original channel
  → If owner edited the draft → AnalyzeEditJob checks for KB suggestions
```

### Content Bridge Loop

```
Owner uses Chrome extension on Xiaohongshu/Douyin post
  → Extension extracts DOM content → POST /api/cb/parse
  → ParseContentJob structures content + downloads media
  → AdaptContentJob translates/formats for each target platform
  → Owner reviews/edits in dashboard → publishes via API or extension
```

---

## Data Model

### Schema Graph

```
┌────────────┐
│    users    │
├────────────┤
│ provider   │  ("email", "google", "facebook", "instagram")
│ uid        │
│ email      │
│ name       │
│ admin      │
│ locale     │
└──────┬─────┘
       │ 1
       │
       ▼ 1
┌─────────────────────────────────┐
│           businesses             │
├─────────────────────────────────┤
│ user_id                         │
│ name, owner_name                │
│ preferred_language       (en)   │
│ notification_channel     (sms)  │
│ sms_number                      │
│ whatsapp_number                 │
│ whatsapp_session_expires_at     │
│ knowledge_base           (text) │
│ plan_tier, subscription_status │
│ monthly inbox/content limits   │
│ stripe customer/subscription   │
│ auto_reply_facebook      (bool) │
│ auto_reply_instagram     (bool) │
│ auto_reply_google        (bool) │
│ timezone                        │
└──────┬──────────────────────────┘
       │ 1
       │
  ┌────┼────────────┬──────────────┐
  │    │             │              │
  ▼ *  │             ▼ *            ▼ *
┌──────────────┐  ┌────────────────────────────┐  ┌─────────────┐
│conversations │  │   platform_connections      │  │ cross_posts │
├──────────────┤  ├────────────────────────────┤  ├─────────────┤
│ business_id  │  │ business_id                │  │ business_id │
│ platform     │  │ platform  (fb/ig/google)   │  │ source_     │
│ platform_    │  │ platform_asset_id          │  │  platform   │
│  conversa-   │  │ connection_type            │  │ post_type   │
│  tion_id     │  │   (oauth / manual)         │  │ raw_data    │
│ customer_    │  │ credentials_blob  (encr)   │  │ parsed_     │
│  name        │  │ status    (active/revoked) │  │  content    │
│ status       │  │ monitored          (bool)  │  │ media_paths │
└─────┬────────┘  │ default_posting_target (bool) │  │ status      │
      │ 1         │ publishing_enabled (bool)  │  └──────┬──────┘
      │           │ last_polled_at             │         │ 1
      ▼ *         └────────────────────────────┘         │
┌─────────────────────────────────────────┐              ▼ *
│                messages                  │  ┌────────────────────────┐
├─────────────────────────────────────────┤  │  content_adaptations   │
│ conversation_id                         │  ├────────────────────────┤
│ direction         (inbound/outbound)    │  │ cross_post_id          │
│ status            (see flow below)      │  │ target_platform        │
│ content           (customer message)    │  │ adapted_text           │
│ ai_draft          (AI generated)        │  │ adapted_title          │
│ original_ai_draft (snapshot of first)   │  │ adapted_hashtags       │
│ owner_response    (if owner edited)     │  │ owner_edited_text      │
│ confidence_score                        │  │ status                 │
│ platform_message_id                     │  │ publish_method         │
│ notified_at                             │  │ platform_post_id       │
│ ai_provider, ai_latency_ms,            │  │ post_url, posted_at    │
│ ai_input_tokens, ai_output_tokens,     │  │ publishing (bool)      │
│ ai_cost_cents                           │  │ publish_error          │
└─────────────────────────────────────────┘  └────────────────────────┘

Also:
┌──────────────────┐  ┌──────────────────┐  ┌──────────────────────┐
│  kb_suggestions   │  │  ai_usage_logs   │  │ onboarding_messages  │
├──────────────────┤  ├──────────────────┤  ├──────────────────────┤
│ business_id      │  │ business_id      │  │ business_id          │
│ message_id       │  │ caller           │  │ role (user/assistant) │
│ original_draft   │  │ ai_provider      │  │ content              │
│ final_text       │  │ input_tokens     │  └──────────────────────┘
│ suggested_update │  │ output_tokens    │
│ status           │  │ latency_ms       │
└──────────────────┘  │ cost_cents       │
                      └──────────────────┘
```

### Key Relationships

- **users → businesses**: One-to-one. User is the auth account, business holds all operational data.
- **businesses → platform_connections**: One business has many connected platforms. Credentials stored in an encrypted JSON blob.
- **connection_type**: `oauth` connections have API credentials (access tokens). `manual` connections are just handles/IDs (for Chrome extension use, no API access).
- **monitored flag**: Which connection receives webhooks for this business+platform. Only one per business+platform.
- **default_posting_target flag**: Which connection is the default target for posting. Independent from monitored.
- **businesses → conversations → messages**: Standard hierarchy. A conversation is scoped to one platform + one customer.
- **businesses → cross_posts → content_adaptations**: Cross-posted content from Chinese platforms, with one adaptation per target Western platform.

### Indexes

- `[platform, platform_asset_id]` UNIQUE — one connection per platform asset globally
- `[business_id, platform]` — fast lookup of a business's connections by platform
- `[platform, platform_conversation_id]` UNIQUE — dedup conversations
- `[conversation_id, created_at]` — message history queries
- `[cross_post_id, target_platform]` UNIQUE — one adaptation per platform per post

### Message Status Flow

```
pending_draft → pending_approval → approved → sent
                       │                ↑
                       ├──→ rejected     │
                       ├──→ expired      │
                       └──→ revising ────┘
                            (owner sends feedback,
                             AI re-drafts, returns
                             to pending_approval)
```

### CrossPost Status Flow

```
pending → parsing → parsed → [adaptations created]
                 └→ failed
```

### ContentAdaptation Status Flow

```
pending → adapting → ready → posted
                  └→ failed
```

---

## Three-Layer Architecture

```
┌──────────────────────────────────────────────────┐
│                 INBOUND LAYER                     │
│  app/services/inbound/                           │
│                                                  │
│  FacebookAdapter · InstagramAdapter ·            │
│  GoogleReviewAdapter                             │
│                                                  │
│  Each platform = one adapter class               │
│  All normalize to: Conversation + Message        │
└──────────────────┬───────────────────────────────┘
                   │
┌──────────────────▼───────────────────────────────┐
│                  BRAIN LAYER                      │
│  app/services/brain.rb                           │
│                                                  │
│  KB injection · Prompt construction ·            │
│  AI provider call · Confidence scoring ·         │
│  Language detection · Revision handling           │
│                                                  │
│  Platform-agnostic. Takes a Message + Business,  │
│  produces an AI draft.                           │
└──────────────────┬───────────────────────────────┘
                   │
┌──────────────────▼───────────────────────────────┐
│                OUTBOUND LAYER                     │
│  app/services/outbound/                          │
│                                                  │
│  Owner notifications:                            │
│    SmsAdapter · WhatsappAdapter                  │
│                                                  │
│  Platform replies:                               │
│    FacebookReplyAdapter · InstagramReplyAdapter · │
│    GoogleReplyAdapter                            │
│                                                  │
│  Publishing (cross-post):                        │
│    FacebookPublishAdapter ·                      │
│    InstagramPublishAdapter · MetaRetryable       │
└──────────────────────────────────────────────────┘

┌──────────────────────────────────────────────────┐
│              CONTENT BRIDGE LAYER                 │
│  app/services/content_bridge/                    │
│                                                  │
│  Parser · Adapter · MediaDownloader              │
│                                                  │
│  Parses Chinese social content → translates →    │
│  formats for Western platforms                   │
└──────────────────────────────────────────────────┘
```

---

## Knowledge Base

Plaintext markdown per business, stored in a single `text` column. Not structured fields, not JSON, not vector search.

**Why:** Every business type has different relevant attributes. A nail salon has services/pricing, a restaurant has a menu, a tax preparer has specialties. At 500-2000 words per business, the entire KB fits in any LLM context window. No embeddings pipeline needed.

**How it's used:** Injected directly into the AI system prompt by Brain.

**How it grows:**
1. Conversational onboarding wizard extracts facts from owner chat, document uploads, and website crawls
2. Owner edits to AI drafts trigger AnalyzeEditJob → KbSuggestion → owner approves via SMS → AI-powered merge into KB

---

## AI Provider Abstraction

```
app/services/ai/
├── response.rb              # Value object: text, model, latency_ms, tokens, cost
├── provider.rb              # Abstract base: #draft(prompt:, system:, max_tokens:)
│                            #                #chat(messages:, system:, max_tokens:)
├── providers/
│   ├── claude_provider.rb   # Claude Sonnet 4.5 via anthropic gem
│   ├── gemini_provider.rb   # Gemini 2.5 Flash Lite via REST
│   └── mock_provider.rb     # Dev/test — canned responses, zero cost
└── usage_logger.rb          # Logs every AI call to ai_usage_logs
```

Customer-facing quota checks now live in `app/services/billing/usage_limiter.rb`, backed by monthly billing usage events and Stripe subscription state.

**Provider selection** (Brain.default_provider): Gemini > Claude > Mock, based on which API keys are in ENV.

**Current models:**
- Gemini 2.5 Flash Lite ($0.10/M in, $0.40/M out) — primary
- Claude Sonnet 4.5 ($3/M in, $15/M out) — fallback
- Mock — dev/test only

All business logic (prompt construction, confidence scoring, KB merge) lives in `Brain` and `OnboardingService`, never in provider adapters. Providers are thin API wrappers.

---

## Background Job Pipeline

### Customer Response Pipeline

Jobs form a chain — each enqueues the next on success:

```
ProcessWebhookJob          # Parse raw webhook → create Conversation + Message
  → DraftResponseJob       # Call Brain → save AI draft on Message
    → SendNotificationJob  # Send draft to owner via SMS/WhatsApp
      → [owner replies]
        → PostResponseJob  # Post approved response back to platform
          → AnalyzeEditJob # If owner edited: check for KB suggestion

ExpireMessageJob           # Scheduled 24h after notification — expires if no reply
ReviseDraftJob             # Owner sent feedback instead of 1/2 — re-draft
KbSuggestionNotifyJob      # Notify owner of suggested KB update
ApplyKbSuggestionJob       # Owner approved KB suggestion — merge into KB
```

**Key behaviors:**
- **Message batching:** DraftResponseJob waits BATCH_WINDOW (10s dev, 30s prod) to batch rapid-fire messages into a single AI draft
- **Sequential notification queue:** Only one active notification per business at a time. After resolve, next pending message is sent.
- **Auto-reply:** If `auto_reply_*` flag is on for the platform, DraftResponseJob auto-approves and enqueues PostResponseJob directly (skips owner notification).

### Google Review Pipeline

```
PollGoogleReviewsJob       # Scheduled periodic poll (no webhooks for Google)
  → GoogleReviewAdapter    # Converts reviews to Conversation + Message
    → DraftResponseJob     # Same pipeline as above
```

### Content Bridge Pipeline

```
ParseContentJob            # Parse raw DOM extraction, download media
  → [creates ContentAdaptations with original text as fallback]

AdaptContentJob            # AI translate/format for target platform
PublishContentJob          # Post to Facebook/Instagram via API
RefreshInstagramTokensJob  # Daily: refresh tokens expiring within 7 days
```

---

## Webhook Controllers

```
webhooks/
├── meta_controller.rb          # GET verify + POST messages (Facebook + Instagram unified)
│                               # Verifies X-Hub-Signature-256
├── twilio_controller.rb        # POST owner SMS/WhatsApp replies
│                               # Verifies Twilio signature
└── meta_deauth_controller.rb   # POST Meta deauthorization callback
```

All webhook controllers:
- Skip CSRF verification
- Verify platform-specific request signatures
- Return 200 quickly, enqueue work to background jobs

---

## Notification Channels

| Channel | Adapter | Notes |
|---------|---------|-------|
| SMS | `Outbound::SmsAdapter` | Twilio REST, truncates to 400 chars |
| WhatsApp | `Outbound::WhatsappAdapter` | Twilio WhatsApp API, session-aware (free-form during 20h window, pre-approved template outside) |

Owner's channel is stored on `businesses.notification_channel`. `SendNotificationJob` dispatches to the correct adapter.

**WhatsApp session logic:** Any owner reply opens a 20h free-form window. Outside the window, must use a pre-approved template with quick-reply buttons (approve/reject).

---

## Platform Integrations

### Meta (Facebook + Instagram)

**OAuth flow:** `Oauth::MetaController` and `Oauth::InstagramController` handle token exchange. Fetches pages and IG accounts, creates PlatformConnections.

**Webhook:** Unified `Webhooks::MetaController` handles both Facebook and Instagram. Routes to FacebookAdapter or InstagramAdapter based on `object` field.

**Publishing:** `FacebookPublishAdapter` and `InstagramPublishAdapter` handle cross-post publishing. Instagram uses two-step flow (create container → publish). Video reels poll for processing completion.

### Google Business Profile

**No webhooks.** Uses polling via `PollGoogleReviewsJob` + `GoogleBusinessApi` service.

**OAuth flow:** `Oauth::GoogleController` handles token exchange, fetches locations, lets owner pick if multiple.

**Reply management:** Can post, update, and delete review replies via `GoogleReplyAdapter` and `GoogleBusinessApi`.

---

## Content Bridge (Chrome Extension)

For cross-posting content from Chinese social platforms to Western platforms.

**API endpoints** (`API::ContentBridgeController`):
- `POST /api/cb/parse` — extension sends extracted DOM content
- `POST /api/cb/adapt` — trigger AI adaptation for a platform
- `GET /api/cb/content/:id` — fetch cross-post with adaptations
- `POST /api/cb/posted` — extension confirms it posted (marks as posted, publish_method="extension")

**Services:**
- `ContentBridge::Parser` — structures raw DOM data, AI fallback for edge cases
- `ContentBridge::Adapter` — AI translates/formats for target platform (Facebook/Instagram/TikTok each have distinct tone/format guidelines)
- `ContentBridge::MediaDownloader` — downloads images via HTTP, videos via yt-dlp

---

## Onboarding

Conversational AI wizard, not a form stepper. One chat UI, one endpoint, one system prompt.

```
app/services/onboarding_service.rb    # AI chat, KB extraction
app/models/onboarding_message.rb      # Chat history
```

**Flow:**
1. Owner sets up notification channel (SMS/WhatsApp number)
2. AI interviews owner about their business (one question at a time)
3. Owner can upload documents (PDF, DOCX, XLSX, CSV, TXT) or share website URLs
4. After each reply, a second AI call extracts facts into structured KB markdown
5. Onboarding is "complete" when KB > 100 chars and owner confirms

---

## Controller Structure

```
app/controllers/
├── sessions_controller.rb              # Login (OAuth + email/password)
├── registrations_controller.rb         # Email signup
├── confirmations_controller.rb         # Email confirmation
├── password_resets_controller.rb       # Forgot/reset password
├── account_controller.rb              # Account settings
├── businesses_controller.rb           # Dashboard, settings, connection management
├── conversations_controller.rb        # Conversation list + detail
├── messages_controller.rb             # Approve/reject/draft/redraft actions
├── cross_posts_controller.rb          # Cross-post list + detail + adapt/publish
├── onboarding_controller.rb           # Onboarding wizard
├── platform_connections_controller.rb  # Manual connection CRUD
├── demo_controller.rb                 # Demo/sandbox mode
├── oauth/
│   ├── meta_controller.rb            # Facebook OAuth
│   ├── instagram_controller.rb       # Instagram OAuth
│   └── google_controller.rb          # Google OAuth
├── webhooks/
│   ├── meta_controller.rb            # Facebook + Instagram webhooks
│   ├── twilio_controller.rb          # SMS/WhatsApp owner replies
│   └── meta_deauth_controller.rb     # Meta deauth callback
├── admin/
│   ├── dashboard_controller.rb       # Admin stats
│   └── businesses_controller.rb      # Admin business management
└── api/
    └── content_bridge_controller.rb   # Chrome extension API
```

---

## Key Design Patterns

### Message Batching
Multiple inbound messages within BATCH_WINDOW (10s dev, 30s prod) get one AI draft. The latest message gets the draft; older ones are marked as covered.

### Sequential Notification Queue
Only one active notification per business at a time. After resolve (approve/reject/expire), `notify_next_pending` picks the next message. Prevents owner from being overwhelmed.

### Idempotency
Messages identified by `platform_message_id`. Webhooks may arrive twice; `find_or_create_by!` prevents dupes.

### Turbo Streams Broadcasting
Messages, CrossPosts, and ContentAdaptations broadcast updates via Turbo Streams for live dashboard updates. No polling, no React.

### Encryption
`PlatformConnection#credentials_blob` uses Rails encrypted attributes. All API tokens stored encrypted at rest.

### Timezone Awareness
`Business.timezone` stored as IANA identifier. Used in AI prompts (current local time), rate limiting (day boundary), and display.

### KB Automation
- **Onboarding:** conversational extraction from owner chat, documents, websites
- **Edit detection:** owner edits → AnalyzeEditJob → KbSuggestion → owner approves → AI-powered merge (not blind append, avoids contradictions)
