# Dashi — Claude Code Guidelines

## Project Overview

Dashi is an AI assistant for immigrant-owned SMBs. It monitors online channels (Facebook, Google, Instagram, Yelp), drafts customer responses using a per-business knowledge base, and sends drafts to the owner via SMS/WhatsApp for one-tap approval.

**Stack:** Rails 8 + Hotwire + Tailwind CSS v4 + DaisyUI v5 + PostgreSQL + Solid Que + RSpec

## Key Docs

- `project.md` — project-wide knowledge: production infrastructure, env vars, known issues, gotchas, and anything useful discovered during development. **Check this first before making assumptions or going down rabbit holes — the answer might already be in there.**
- `1.0_docs/implemented/architecture.md` — system architecture, data model, layer design, file structure
- `1.0_docs/implemented/dashi-technical-execution-plan.md` — phased build plan with code blueprints

## Memory

- **Read `project.md` first** when debugging, investigating issues, or when something feels off. Check before assuming — it may already be documented.
- **Write to `project.md`** whenever you discover project-wide knowledge worth preserving: prod config, environment quirks, non-obvious gotchas, solutions to tricky problems, integration details, API behavior that isn't documented elsewhere. Not just prod stuff — anything a future session would benefit from knowing.
- Keep it organized by section. Don't duplicate what's already in code or git history.

## Conventions

- **AI model agnostic.** All AI calls go through `app/services/ai/provider.rb` base class. Each model (Claude, GPT, DeepSeek, Gemini, etc.) is a thin adapter in `app/services/ai/providers/`. Business logic lives in `Brain`, never in provider adapters. Swapping models means adding a new adapter, nothing else.
- Knowledge base is plaintext markdown stored in `businesses.knowledge_base` — not structured fields, not vector search
- Background jobs form a pipeline: `ProcessWebhookJob → DraftResponseJob → SendNotificationJob → PostResponseJob`
- Webhook controllers skip CSRF but always verify platform signatures
- Use DaisyUI v5 component classes for all UI — v5 has breaking changes from v4 (e.g. different card, menu, and form class names). When unsure, check the DaisyUI v5 docs
- Use Turbo Frames and Turbo Streams for dynamic UI — no React
- **Node package manager:** Use `npm` (not yarn) for all Node.js dependencies (e.g. `video_renderer/`)
- **All UI text must use `t()` (Rails i18n).** Never hardcode English strings in views. Add keys to `config/locales/en.yml`, `zh.yml`, `zh-TW.yml`, and `ar.yml`. Available locales: `en`, `zh` (simplified Chinese), `zh-TW` (traditional Chinese), `ar` (Arabic, RTL). **Exception:** Admin-only pages (`/admin/*`) can hardcode English — no `t()` / i18n needed since only the admin user sees them.
- **RTL support.** Arabic is an RTL locale. Use Tailwind logical properties (`ms-`, `me-`, `ps-`, `pe-`, `text-start`, `text-end`) instead of physical ones (`ml-`, `mr-`, `pl-`, `pr-`, `text-left`, `text-right`). The `html_dir` helper sets `dir="rtl"` on `<html>` automatically for RTL locales.
- **Errors and feedback use flash toasts, not inline alerts.** Turbo Stream forms append toasts to `#async_flash` (bottom-right, stacking, auto-dismiss 3s). Use `businesses/toast` partial with `type:` param (success/error/warning). Background jobs use `AsyncFlash` concern. Only non-Turbo (full HTML) paths use `redirect_to ..., alert:` or `notice:`. Never render inline error banners in forms.
- **Confirmation dialogs use DaisyUI modals, never native `confirm()`.** For Turbo forms/links, use `data-turbo-confirm="message"` — Turbo's confirm hook in `application.js` renders a DaisyUI modal automatically. For Stimulus controllers that need programmatic confirmation, use `await window.confirmModal("message")` which returns a Promise\<boolean\>. Never call native `confirm()` directly.
- **Shared UI components live in `app/views/shared/components/`.** Reusable badge and display partials go here. Always check for an existing component before writing inline badge/status rendering. Current components: `_platform_badge` (brand-colored), `_status_badge` (status→color mapping), `_content_type_badge` (video/photo). Usage: `render "shared/components/platform_badge", platform: "facebook"`. Helper methods `platform_badge_class`, `content_type_badge_class`, and `status_badge_class` in `ApplicationHelper` return just the CSS class when needed.

## Turbo Stream Patterns

- **Model broadcasts use `LocalizedBroadcasting`.** Include the concern, use `after_commit` callbacks, wrap broadcasts in `broadcast_in_locale { ... }`. See `Message`, `GeneratedPost`, `CrossPost`, `ContentAdaptation`, `Booking` for examples.
- **Stream naming:** `[business, :stream_name]` tuple. Existing streams: `:messages`, `:comments`, `:google_reviews`, `:settings`, `:bookings`, `:generated_posts`, `:cross_posts`, `:kb_preview`.
- **Controller responses use named `.turbo_stream.erb` templates** for multi-action responses. Simple error toasts can use inline `render turbo_stream:`.
- **Broadcast vs response:** `Turbo::StreamsChannel.broadcast_*_to` for async push (models/jobs → all subscribers). `turbo_stream.*` helpers in `.turbo_stream.erb` templates for sync response (controller → requester only).
- **`AsyncFlash` for background job toasts.** Include in job, call `broadcast_toast(business, "text", stream: [...])`. Renders into `#async_flash` container in the layout.
- **Never poll for state changes.** Always subscribe to a Turbo Stream. The layout subscribes to `[business, :settings]` sitewide for all authenticated users.
- **Flash toasts go to `#async_flash`** — a `toast toast-bottom toast-end` container in the layout. Toast partial: `businesses/toast` with `type:` param (success/error/warning). Multiple toasts stack vertically, each auto-dismisses after 3s via `auto_dismiss_controller`.
- **Sitewide elements** (notification banner) are wrapped in stable IDs and updated via Turbo Stream broadcasts when server-side state changes.
- **Use `broadcast_refresh_to` for table/grouped layouts** (bookings) where inserting individual elements is fragile. Use `broadcast_replace_to` / `broadcast_prepend_to` for card-based list pages.

## Git Rules

- **Do NOT commit unless explicitly told to.**
- Commit messages: single line, short and direct. No emojis, no conventional commit prefixes, no co-author lines, no fluff.

## Testing

- RSpec with FactoryBot and Shoulda Matchers
- Mock external APIs with WebMock/VCR — never hit real services in tests
- Service specs are the priority — that's where business logic lives
- **When changing implementation, update the corresponding specs in the same pass.** Don't leave specs out of sync — stale tests are worse than no tests.

## Style

- Follow Rails conventions and existing patterns in the codebase
- Keep services small and single-purpose
- No over-engineering — build what's needed for the current phase

## Comments

- Every Ruby file gets a top-level comment explaining what the class/module does and how it fits into the system
- Add inline comments for non-obvious logic — assume reader is a mid-to-senior dev unfamiliar with Rails
- Skip comments for standard Rails boilerplate that any Rails dev would recognize
