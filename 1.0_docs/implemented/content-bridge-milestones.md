# Content Bridge — Modular Milestone Breakdown (ARCHIVED)

> **Status: Fully implemented.** All 14 milestones (S1-S10, E1-E4) are built and tested.
> This file is kept as a historical reference. For planned Content Bridge work
> (auto-sync, scheduled calendar, performance tracking), see `../roadmap.md`.

## Context

The Content Bridge feature lets immigrant SMB owners extract content from Chinese social platforms (RED/Xiaohongshu, Douyin) and cross-post it — AI-translated and adapted — to Western platforms (Facebook, Instagram, TikTok). The original plan has 4 coarse phases (A-D) that mix server and extension work. This breakdown splits them into **14 independently testable milestones** across two parallel tracks.

Source doc: `1.0_docs/content-bridge-extension-plan.md`

---

## Two Parallel Tracks

```
Server Track (S1–S10)                 Extension Track (E1–E4)
─────────────────────                 ──────────────────────
S1  Models + migrations               E1  Extension scaffold
S2  Parser service                     E2  Xiaohongshu extractor
S3  Media downloader service           E3  Douyin extractor
S4  Parse pipeline job                 E4  Posting prefill scripts
S5  Adapter service
S6  Adapt pipeline job
S7  API endpoints
S8  UI — list view
S9  UI — adaptation view
S10 Post-status tracking
```

---

## Server Track

### S1: Models + Migrations

**Deliverable:** `ContentBridgeItem` and `ContentAdaptation` models pass all validation and association specs.

**Files:**
- `db/migrate/XXX_create_content_bridge_items.rb`
  - business_id (FK), source_platform (string), source_url, raw_data (jsonb), parsed_content (jsonb), status (integer enum: pending/parsing/parsed/failed), media_paths (jsonb), ai_provider, ai_latency_ms, ai_input_tokens, ai_output_tokens, ai_cost_cents
- `db/migrate/XXX_create_content_adaptations.rb`
  - content_bridge_item_id (FK), target_platform (string), adapted_text (text), adapted_hashtags (jsonb), owner_edited_text (text, nullable), status (integer enum: pending/adapting/ready/posted/failed), posted_at, ai metrics columns
- `app/models/content_bridge_item.rb` — belongs_to :business, has_many :content_adaptations, enums, validations
- `app/models/content_adaptation.rb` — belongs_to :content_bridge_item, enums, validations
- Modify `app/models/business.rb` — add `has_many :content_bridge_items`

**Tests:**
- `spec/models/content_bridge_item_spec.rb` — associations, validations, enums, jsonb defaults
- `spec/models/content_adaptation_spec.rb` — associations, validations, enums
- `spec/factories/content_bridge_items.rb` — default + traits (:parsed, :failed)
- `spec/factories/content_adaptations.rb` — default + traits (:ready, :posted)

**Pattern to follow:** `app/models/platform_connection.rb` (jsonb fields, enums, scopes)

---

### S2: Parser Service

**Deliverable:** `ContentBridge::Parser` takes raw DOM data hash, calls AI provider, returns structured content (title, body, hashtags, author, media_urls). No DB writes.

**Files:**
- `app/services/content_bridge/parser.rb`
  - Accepts raw_data hash + source_platform
  - Builds system prompt (extraction rules) + user prompt (raw data)
  - Calls `@provider.draft(prompt:, system:)`
  - Parses AI JSON response → result hash
  - Platform-aware prompts (Xiaohongshu vs Douyin have different structures)

**Tests:**
- `spec/services/content_bridge/parser_spec.rb`
  - `instance_double(AI::Provider)` — same pattern as `spec/services/brain_spec.rb`
  - Prompt includes raw data
  - JSON parsing of AI response
  - Graceful handling of malformed response
  - Platform-specific prompt differences

**Pattern to follow:** `app/services/brain.rb` (prompt building, provider calling)

---

### S3: Media Downloader Service

**Deliverable:** `ContentBridge::MediaDownloader` downloads images via HTTP, videos via yt-dlp, stores via ActiveStorage, returns blob references.

**Files:**
- `app/services/content_bridge/media_downloader.rb`
  - Accepts array of URLs + content_bridge_item record
  - Images: HTTP GET → ActiveStorage attach
  - Videos: yt-dlp shell command → ActiveStorage attach
  - Returns array of blob signed IDs
  - Failed downloads logged and skipped (no blow-up)

**Tests:**
- `spec/services/content_bridge/media_downloader_spec.rb`
  - WebMock stubs for image downloads
  - Successful download → ActiveStorage attachment
  - Failed download (404, timeout) → logged, skipped
  - Video URL handling (separate code path)

**Dependencies:** S1

---

### S4: ParseContentJob

**Deliverable:** Job that orchestrates Parser + MediaDownloader for a ContentBridgeItem. Updates status and parsed_content.

**Files:**
- `app/jobs/parse_content_job.rb`
  - Find item, guard on `pending` status
  - Set `parsing` → call Parser → call MediaDownloader → set `parsed` + store results
  - On failure → set `failed`

**Tests:**
- `spec/jobs/parse_content_job_spec.rb`
  - Mock Parser and MediaDownloader with `instance_double`
  - Verify calls with correct args
  - Verify status transitions (pending → parsing → parsed)
  - Verify idempotency guard (skip if not pending)
  - Verify failure handling

**Pattern to follow:** `app/jobs/draft_response_job.rb` (status guard, service delegation)
**Dependencies:** S1, S2, S3

---

### S5: Adapter Service

**Deliverable:** `ContentBridge::Adapter` takes parsed content + target platform + business KB, calls AI to translate/reformat. No DB writes.

**Files:**
- `app/services/content_bridge/adapter.rb`
  - Accepts parsed_content hash + target_platform + business
  - Platform-specific system prompts (Facebook = longer, TikTok = short + hashtags, Instagram = visual caption)
  - Includes business KB for brand/tone consistency
  - Calls `@provider.draft(prompt:, system:)`
  - Returns adapted_text + adapted_hashtags

**Tests:**
- `spec/services/content_bridge/adapter_spec.rb`
  - Mocked AI provider
  - Prompt includes parsed content + target platform context + business KB
  - Different prompt construction per platform
  - JSON parsing + malformed response handling

**Dependencies:** None (only needs AI::Provider interface)

---

### S6: AdaptContentJob

**Deliverable:** Job that orchestrates Adapter for a ContentAdaptation. Creates/updates adaptation record.

**Files:**
- `app/jobs/adapt_content_job.rb`
  - Find item, guard on `parsed` status
  - Find or create ContentAdaptation for target_platform
  - Set `adapting` → call Adapter → set `ready` + store results
  - On failure → set `failed`

**Tests:**
- `spec/jobs/adapt_content_job_spec.rb`
  - Mock Adapter, verify calls
  - Verify ContentAdaptation created/updated
  - Status transitions, idempotency guard, failure handling

**Dependencies:** S1, S5

---

### S7: API Endpoints

**Deliverable:** Four JSON API endpoints the Chrome extension calls. Token-authenticated, skip CSRF.

**Files:**
- `app/controllers/api/content_bridge_controller.rb`
  - `POST /api/cb/parse` — create ContentBridgeItem, enqueue ParseContentJob, return id + status
  - `POST /api/cb/adapt` — enqueue AdaptContentJob, return status
  - `GET /api/cb/content/:id` — return item + all adaptations as JSON
  - `POST /api/cb/posted` — update adaptation status to `posted`, set posted_at
  - Auth: session cookie OR `Authorization: Bearer <token>` (for extension)
- `config/routes.rb` — add `namespace :api` with `scope :cb` routes

**Tests:**
- `spec/requests/api/content_bridge_spec.rb`
  - Each endpoint: happy path, validation errors (422), auth errors (401), not found (404)
  - POST parse enqueues ParseContentJob
  - POST adapt enqueues AdaptContentJob
  - GET content returns item + adaptations JSON
  - POST posted updates status + timestamp

**Dependencies:** S1, S4, S6

---

### S8: Content Management UI — List View

**Deliverable:** Admin page listing all ContentBridgeItems for the current business with status badges.

**Files:**
- `app/controllers/admin/content_bridge_controller.rb` — `index`, `show`
- `app/views/admin/content_bridge/index.html.erb` — DaisyUI table/cards, status badges, source platform, parsed title
- `app/views/admin/content_bridge/show.html.erb` — detail view: parsed content, media preview, AI metrics
- `config/routes.rb` — add under admin namespace

**Tests:**
- `spec/requests/admin/content_bridge_spec.rb` — auth required, items scoped to business, show renders details

**Dependencies:** S1

---

### S9: Content Management UI — Adaptation View

**Deliverable:** "Adapt for Facebook/TikTok/Instagram" buttons on show page. Turbo Frame per adaptation with edit form and status.

**Files:**
- Extend `app/views/admin/content_bridge/show.html.erb` — adapt buttons, adaptation cards (Turbo Frames)
- `app/views/admin/content_bridge/_adaptation_card.html.erb` — partial: adapted text, hashtags, edit form, "Post via Extension" button
- Extend `app/controllers/admin/content_bridge_controller.rb` — `adapt` (POST), `update_adaptation` (PATCH)
- Update routes

**Tests:**
- Extend `spec/requests/admin/content_bridge_spec.rb` — POST adapt enqueues job, PATCH saves owner edits

**Dependencies:** S6, S8

---

### S10: Post-Status Tracking + Extension Wiring

**Deliverable:** "Post via Extension" button sends message to Chrome extension via `externally_connectable`. Extension reports back via API. UI updates status.

**Files:**
- `app/javascript/controllers/content_bridge_post_controller.js` — Stimulus controller: calls `chrome.runtime.sendMessage(EXTENSION_ID, ...)`
- Extend show view — wire button to Stimulus controller
- Turbo Stream or polling to update adaptation status after posting

**Tests:**
- Extend API spec — POST /api/cb/posted updates status
- Manual test for Stimulus ↔ extension messaging

**Dependencies:** S7, S9

---

## Extension Track

### E1: Extension Scaffold

**Deliverable:** MV3 extension loads in Chrome dev mode. Popup shows connection status. Background service worker routes messages.

**Files:**
- `extension/manifest.json` — permissions, host_permissions, externally_connectable, content_scripts
- `extension/background.js` — service worker: onMessage, onMessageExternal, Dashi API helpers
- `extension/popup/popup.html` + `popup.js` — status display, server URL + token settings
- `extension/lib/messaging.js` — shared helpers
- `extension/icons/` — placeholder icons

**Tests:** Manual — extension loads, popup opens, background logs messages

**Dependencies:** None (start immediately)

---

### E2: Xiaohongshu Extractor

**Deliverable:** Content script on `xiaohongshu.com` extracts post DOM (title, body, images, video, hashtags, author, meta tags) and sends to Dashi API.

**Files:**
- `extension/content/xiaohongshu.js` — DOM extraction logic (ported from original TS)
- Extend `extension/background.js` — handle "extract" messages, POST to `/api/cb/parse`

**Tests:** Manual on live Xiaohongshu page → data appears in Dashi UI

**Dependencies:** E1, S7 (for full integration)

---

### E3: Douyin Extractor

**Deliverable:** Same as E2 but for `douyin.com/video/*` with Douyin-specific DOM selectors.

**Files:**
- `extension/content/douyin.js`

**Tests:** Manual on live Douyin page

**Dependencies:** E1, E2 (follow same pattern)

---

### E4: Posting Prefill Scripts

**Deliverable:** Content scripts that prefill TikTok upload and Facebook composer forms with adapted content. Stop before submit — user clicks Post.

**Files:**
- `extension/content/tiktok-post.js` — prefill caption, hashtags, upload media blob
- `extension/content/facebook-post.js` — prefill composer text, upload images
- Extend `extension/background.js` — handle "post" messages from Dashi via onMessageExternal, fetch adapted content, open target tab

**Tests:** Manual — trigger from Dashi UI, verify form prefill, verify status reported back

**Dependencies:** E1, S7, S10

---

## Dependency Graph

```
S1 ──┬──→ S2 ──┐
     │         ├──→ S4 ──┐
     ├──→ S3 ──┘         │
     │                    ├──→ S7 ──→ S10
     ├──→ S5 ──→ S6 ─────┘         ↑
     │                              │
     ├──→ S8 ──→ S9 ────────────────┘
     │
E1 ──┬──→ E2 ──→ E3
     │
     └──→ E4 (needs S7 + S10)
```

## Suggested Build Order (Solo Developer)

1. **S1** — Models (foundation)
2. **E1** — Extension scaffold (quick win, parallel)
3. **S2** — Parser service
4. **S3** — Media downloader
5. **S4** — ParseContentJob (thin wiring)
6. **S5** — Adapter service
7. **S6** — AdaptContentJob (thin wiring)
8. **S7** — API endpoints
9. **E2** — Xiaohongshu extractor (first real integration)
10. **S8** — UI list view
11. **S9** — UI adaptation view
12. **E3** — Douyin extractor (copy E2 pattern)
13. **S10** — Post-status tracking
14. **E4** — Posting prefill scripts

## Verification

After each milestone, run:
- `bundle exec rspec spec/models/content_bridge_item_spec.rb` (S1)
- `bundle exec rspec spec/services/content_bridge/` (S2, S3, S5)
- `bundle exec rspec spec/jobs/` (S4, S6)
- `bundle exec rspec spec/requests/api/content_bridge_spec.rb` (S7)
- `bundle exec rspec spec/requests/admin/content_bridge_spec.rb` (S8, S9)
- Extension milestones: manual testing in Chrome dev mode
- Full suite: `bundle exec rspec` after each milestone to catch regressions
