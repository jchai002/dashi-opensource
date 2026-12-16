# Dashi — Roadmap

This is the single source of truth for planned work. For what already exists, see `current-feature-set.md`.

---

## Recently Completed Since The Old Roadmap

These used to be listed as remaining work, but are now represented in the codebase:

- AI owner reply classification for approve/reject/revise replies across SMS, WhatsApp, and Telegram text replies.
- AI-driven Business Assistant for onboarding and post-onboarding operations.
- Document upload, image/PDF OCR, and website crawling for knowledge-base setup.
- Temporary notes, KB extraction/merge, and KB suggestion acceptance/rejection flows.
- Owner-side operations assistant for bookings, KB updates, temporary notes, date resolution, and schedule questions.
- Customer-facing multilingual drafting by prompt: DMs, comments, and Google reviews reply in the customer's language.
- Confidence-gated per-platform auto-replies: off, confident-only, or all.
- Booking resource extraction from KB, booking conflict checks, booking creation/cancel/update/restore/query flows, and a bookings dashboard.
- Full generated-post pipeline for media library photos, photo posts, slideshows, Remotion rendering, music selection, regeneration with feedback, and Facebook/Instagram API publishing.
- Manual Content Bridge extraction, adaptation, review/edit, API publishing, and browser-extension posting/prefill.

---

## Near-Term

### Clean Up Launch Readiness

Current state: The core product is broad enough for real beta use, but some operational edges need tightening before adding major new surface area.

- Smoke-test the end-to-end flows in production-like conditions: onboarding, platform OAuth, DM drafting, comments, Google reviews, generated posts, Content Bridge, and bookings.
- Add a short operator runbook for common failures: revoked OAuth tokens, failed sends, webhook signature failures, background job backlog, and storage issues.
- Add a seed/demo reset checklist for Meta/Google app review.
- Review copy and empty states across onboarding, settings, generated posts, media, bookings, and Content Bridge.
- Decide which features are beta-visible and which should be admin/feature-flagged.

### Owner Reply Handling V2

Current state: `OwnerIntentClassifier` classifies ambiguous owner replies as approve, reject, or revise. Active draft matching is still "latest active notification", and content-creation triggers are handled only indirectly through the general operations assistant.

- Expand owner intent categories beyond approve/reject/revise:
  - question about active draft
  - unclear reply requiring clarification
  - create post request
  - content bridge trigger
  - image/media upload intent
- Multi-message selection: when multiple items are queued, number them and let the AI parse which one the owner is acting on.
- Let the owner ask "show me again" or "what did they ask?" for the active notification.
- Add conversational Content Bridge trigger: "I posted on RED" or a source URL should guide the owner to extraction/posting.
- Persist classifier decisions for debugging and analytics.

### Auto-Reply And Approval Policy

Current state: Businesses have per-platform integer auto-reply modes: off, confident-only, all. Comments never auto-reply. Bookings can force approval if `require_booking_approval` is enabled. Confidence comes from AI tags and a Ruby scoring helper.

- Replace or wrap per-platform integer fields with a clearer approval policy model.
- Keep policy dimensions explicit: platform, public/private surface, booking mutation, confidence threshold, and notification behavior.
- Improve confidence scoring with AI self-rating, KB coverage signals, question type, and conversation history.
- Track auto-sent vs. owner-approved outcomes, later edits, send failures, and owner overrides.
- Add dashboard analytics for auto-reply accuracy and volume.

### Assistant And Onboarding Polish

Current state: The AI Business Assistant is live, uses checklists, ingests documents/websites, extracts KB/TN updates, and becomes an operations assistant after onboarding.

- Add `wizard_interactions` or equivalent analytics for questions answered/skipped/edited and onboarding drop-off.
- Make onboarding completion criteria explicit instead of mostly owner-click + KB fallback.
- Add structured tool calls for `save_business_fact` if extraction/merge latency or accuracy becomes painful.
- Expand platform OAuth enrichment beyond Google Business Profile where APIs allow useful profile data.
- Show clearer diff/preview when the assistant changes KB or temporary notes.
- Add onboarding quality checks: missing hours, missing location, missing customer-facing contact, missing bookable resources.

### Mobile AI Post Generator

Current state: Generated posts, media uploads, KB onboarding, and output assets already exist on the Rails web app. A native mobile app needs API auth, JSON endpoints, a content-only onboarding path, and native save-to-camera-roll behavior.

- Build the plan in `1.0_docs/mobile-ai-post-gen/plan.md`.
- Start with an Expo React Native app for iOS and Android from one shared TypeScript codebase.
- Reuse the existing Rails AI post-generation pipeline instead of duplicating generation logic on-device.
- Add mobile `/api/v1` endpoints for account/session, onboarding assistant messages, media library, generated posts, and asset download.
- Make SMS/WhatsApp/Telegram notification setup optional for the mobile content-generation-only path.
- Save generated images/videos to the device media library before adding direct social publishing.

### Edit Learning Loop V2

Current state: per-edit analysis can create KB suggestions, and owners can accept/reject them.

- Replace immediate per-edit suggestion generation with periodic `RevisionAnalysisJob` batching.
- Classify edits into temporary/situational, factual correction, tone preference, and one-off wording.
- Add threshold-based suggestions: repeated correction 3+ times should produce a stronger KB update recommendation.
- Add tone preference tracking as prompt modifiers, separate from permanent KB facts.
- Batch notifications for pending suggestions instead of notifying after every detected correction.
- Expire stale suggestions automatically.

### Billing And Packaging

Current state: Stripe billing scaffolding, monthly usage events, admin-adjustable inbox/content limits, checkout route, and Stripe subscription webhook route are implemented. Env files still use dummy Stripe keys until the real Stripe account/product/price/webhook are created.

- Use `1.0_docs/monetization-plan.md` as the launch packaging source of truth.
- Replace dummy Stripe env values with live/test Stripe keys and a real Pro price ID.
- Configure the Stripe webhook endpoint for `/webhooks/stripe`.
- Launch tiers and limits:
  - Free: 50 AI inbox responses/month and 5 AI content actions/month
  - Pro: unlimited AI inbox responses with internal fair-use guard and 100 AI content actions/month
- Add 14-day trial, grace period, dunning emails, and owner-facing billing settings.
- Gate core pipeline behind `business.subscription_active?` with admin bypass.
- Audit admin views, rate-limiter code, specs, and docs for vestigial daily-limit behavior during the usage-tracking migration.

### Hetzner Migration

Current state: Production runs on Google Cloud VM, with a planned migration before Google Cloud trial credit ends.

- Fresh production database dump and restore rehearsal.
- Copy `.env.production`, `RAILS_MASTER_KEY`, and storage credentials safely.
- Migrate Active Storage objects from GCS/S3-compatible config to Hetzner Object Storage or chosen target.
- Update `bin/deploy`, `bin/backup_db`, DNS, and project memory.
- Shut down unused Google Cloud resources after validation.

---

## Mid-Term

### Yelp Review Monitoring

Current state: Not started.

- Add `Inbound::YelpAdapter` using Yelp Fusion or another compliant review source.
- Normalize reviews into the existing conversation/message pipeline.
- Do not programmatically reply if Yelp terms prohibit it; show drafts for manual posting.
- Flag negative reviews for urgent owner attention.

### Knowledge Base RAG

Current state: Full KB injection is simple and works while KBs fit under the configured size limit.

- Add vector support only when real KBs outgrow prompt-friendly size.
- Add `kb_chunks` with embeddings and re-chunk/re-embed jobs.
- Query top chunks for Brain prompts instead of injecting the full KB.
- Preserve temporary notes as an explicit high-priority prompt block.

### AI Provider Routing

Current state: Provider abstraction exists with Gemini, Claude fallback, and mock provider. Provider selection is static by task tier.

- Add OpenAI and DeepSeek providers if they are useful on cost/quality.
- Add `AI::RouterProvider` for task-level routing.
- Add failover for failed AI calls after retries.
- Add benchmark tooling for side-by-side provider comparisons on real cassettes.
- Improve admin visibility into model cost, latency, and quality by caller.

### Error Recovery And Observability

Current state: Background jobs retry many AI/platform failures. Platform send failures can notify owners. AI usage is logged.

- Add admin-visible failure queues and retry controls.
- Add structured error categories for OAuth, webhook, AI, platform publishing, notification delivery, and storage.
- Add fallback notification paths, e.g. SMS fails then try WhatsApp if configured.
- Notify admins for repeated failures across a business or platform.
- Add health checks for webhook freshness, token expiry, and job backlog.

### Owner Assistant Expansion

Current state: The operations assistant can manage KB/TN, bookings, KB suggestions, date resolution, and schedule questions.

- Create generated posts from owner text prompts sent over SMS/WhatsApp/Telegram.
- Accept owner-sent photos and captions, save them to the media library, and generate post drafts.
- Add explicit context switching between draft approval, bookings, KB updates, and content creation.
- Let the owner ask analytics questions: "what questions came up this week?", "which reviews need replies?", "what should I post today?"
- Add safer confirmation flows before destructive or public actions.

### Content Bridge Expansion

Current state: Manual extraction, adaptation, review/edit, publishing, and browser-extension posting are implemented.

- Auto-sync mode: extension detects new owner posts on Xiaohongshu/Douyin profile.
- `businesses.content_sync_mode`: manual, notify, auto_publish.
- Auto-suggest posts from trending customer questions.
- Scheduled content calendar with batch approval.
- Content performance tracking and cross-platform comparison.
- Better browser extension onboarding and diagnostics.

### Generated Content And Video Polish

Current state: Media library, quick-create, AI planning, photo posts, slideshow rendering, music selection, regeneration, and FB/IG API publishing are implemented.

- More slide types: before/after, product/menu feature, testimonial/review, offer/event, intro/outro.
- More transitions, animation presets, overlay styles, and platform-safe layout checks.
- Template system for reusable styles per business.
- More precise owner feedback handling: "swap photos 2 and 3", "make it shorter", "less text".
- Smart content suggestions from photo library: "You have 5 new food photos, want a post?"
- Auto-generation setting and periodic job for unposted media.
- Prompt-based generation from owner instructions.
- Scheduled publishing/calendar integration.

### Dashboard And Analytics

Current state: Dashboard covers messages, comments, reviews, generated posts, media, cross-posts, bookings, settings, and admin basics.

- Conversation search and filters.
- Unified inbox across DMs, comments, reviews, and booking-related threads.
- Response analytics: approval rate, edit rate, auto-send rate, average response time, failure rate.
- Top questions and KB gap reports.
- Weekly digest by email/SMS/WhatsApp.
- Per-platform content performance metrics.

### Scheduled Messages And Auto-Acknowledgments

Current state: Dashi drafts replies after inbound messages and can auto-send based on confidence.

- Business-hours awareness for notifications and customer auto-acknowledgments.
- Instant customer acknowledgments when owner approval is required.
- Scheduled reminders and follow-ups.
- Owner-configurable quiet hours and escalation rules.

---

## Long-Term

These matter after the product has a larger customer base or a specific customer pull.

### Additional Messaging Adapters

- WeChat Official Account adapter.
- KakaoTalk, Zalo, and LINE adapters.
- Evaluate whether each channel should be a native integration or handled through a gateway/sidecar.

### Embeddable Chat Widget

- Standalone website widget with `Inbound::WidgetAdapter`.
- Real-time responses through Solid Cable or a separate realtime service.
- Business-configurable appearance, hours, and handoff behavior.

### Social Account Creation Agent

- Guided or premium service for creating Facebook/Instagram/Google presence.
- Generate initial profile copy and posts from KB.
- Keep owner approval and platform permission constraints explicit.

### Multi-Location Support

- Shared base KB with per-location overrides.
- Per-location platform connections, notification routing, and analytics.
- Location-level booking resources and schedules.

### API Access

- REST API for businesses and partners.
- Webhook callbacks.
- API key auth and scoped permissions.

### Community Connector Program

- Field onboarding agents.
- Referral tracking and partner dashboards.
- Templates/playbooks for common verticals and languages.

### Market Intelligence

- Aggregated, anonymized benchmarks across businesses.
- Local trend reports and recommended content/service changes.
- Strong privacy and tenant isolation review before any aggregation.

### Premium AI Video

- `VideoGenerator::RevidRenderer` or another external AI video renderer.
- `video_tier` or plan-gated premium video field.
- Side-by-side preview of basic Remotion vs. premium render.
- Only build after basic generated-post/video usage validates demand.
