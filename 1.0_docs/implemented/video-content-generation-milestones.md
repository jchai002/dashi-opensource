# Video Content Generation — Modular Milestone Breakdown (ARCHIVED)

> **Status: All milestones implemented.** V1-V10 (server track) and R1-R5 (renderer
> track) are built and tested. This file is kept as a historical reference.
> For planned video generation work, see `../roadmap.md`.

## Context

AI-powered slideshow video generation from business photos for social media
(小红书, Instagram Reels, TikTok, Facebook). Replaces the $2,700/yr agency
workflow. Owner uploads photos → AI analyzes + plans → Remotion renders MP4 →
owner approves + posts via Content Bridge extension.

Source doc: `1.0_docs/video-content-generation-plan.md`

---

## Two Parallel Tracks

```
Server Track (V1–V10)                 Renderer Track (R1–R5)
─────────────────────                 ──────────────────────
V1  Model + migration                 R1  Remotion project scaffold
V2  Photo upload UI                   R2  SingleSlide + Ken Burns
V3  Analyzer service (vision AI)      R3  GridSlide + TextSlide
V4  Planner service (composition AI)  R4  TextOverlay + transitions
V5  GenerateVideoJob (analyze+plan)   R5  Music + fonts + CLI render
V6  Plan preview UI
V7  Caption + hashtag editing
V8  Renderer service (Rails ↔ Remotion)
V9  Video preview + approval UI
V10 Content Bridge integration
```

---

## Server Track

### V1: Model + Migration

**Deliverable:** `VideoContent` model passes all validation and association specs.

**Files:**
- `db/migrate/XXX_create_video_contents.rb`
  - business_id (FK), title (string), status (string, default: "analyzing"),
    photo_analysis (jsonb, default: []), video_spec (jsonb, default: {}),
    caption (text), hashtags (string[], default: []), platform (string),
    aspect_ratio (string, default: "9:16"), music_track (string),
    ai_cost_cents (float), render_duration_ms (integer)
- `app/models/video_content.rb`
  - belongs_to :business
  - has_many_attached :photos (ActiveStorage)
  - has_one_attached :video (ActiveStorage)
  - enum :status — analyzing, planning, rendering, ready, posted, failed
  - validations: platform presence, business presence
- Modify `app/models/business.rb` — add `has_many :video_contents`

**Tests:**
- `spec/models/video_content_spec.rb` — associations, validations, enums, jsonb defaults
- `spec/factories/video_contents.rb` — default + traits (:ready, :failed, :with_photos)

**Pattern to follow:** `app/models/message.rb` (enums, jsonb fields, ActiveStorage)

---

### V2: Photo Upload UI

**Deliverable:** Owner can upload 5-20 photos via drag-and-drop, select target platform, and trigger generation.

**Files:**
- `app/controllers/admin/video_contents_controller.rb` — `new`, `create`
- `app/views/admin/video_contents/new.html.erb` — drag-drop zone (ActiveStorage direct upload), platform selector (小红书/IG/TikTok/FB), "Generate" button
- `app/javascript/controllers/photo_upload_controller.js` — Stimulus controller for drag-drop, preview thumbnails, file validation (image types, max count)
- `config/routes.rb` — add under admin namespace

**Tests:**
- `spec/requests/admin/video_contents_spec.rb` — auth required, creates record, attaches photos, enqueues job

**Dependencies:** V1

---

### V3: Analyzer Service (Vision AI)

**Deliverable:** `VideoGenerator::Analyzer` sends photos to Gemini Flash vision, returns structured analysis per photo (category, quality score, colors, orientation). No DB writes.

**Files:**
- `app/services/video_generator/analyzer.rb`
  - Accepts array of ActiveStorage blobs
  - Builds multimodal prompt with all photos (base64 or URLs)
  - Calls Gemini Flash with vision (uses `AI::Providers::GeminiProvider`)
  - Parses JSON response → array of analysis hashes
  - One batch call per upload to minimize API cost

**Tests:**
- `spec/services/video_generator/analyzer_spec.rb`
  - Mocked Gemini provider (same pattern as `spec/services/brain_spec.rb`)
  - Prompt includes photo data
  - JSON parsing of vision response
  - Graceful handling of malformed response
  - Returns array with expected keys (category, quality_score, colors, etc.)

**Pattern to follow:** `app/services/brain.rb` (prompt building, provider calling)

---

### V4: Planner Service (Composition AI)

**Deliverable:** `VideoGenerator::Planner` takes photo analysis + business KB + platform, returns JSON video spec (slides, music, caption, hashtags). No DB writes.

**Files:**
- `app/services/video_generator/planner.rb`
  - Accepts photo_analysis array + business + platform
  - Builds system prompt with business KB, platform style rules, slide type catalog
  - Calls AI provider (Gemini Flash or Claude)
  - Parses JSON response → video spec hash
  - Platform-aware: 小红书 (Chinese copy, 5-8 slides) vs IG (English, 5-6 slides)

**Tests:**
- `spec/services/video_generator/planner_spec.rb`
  - Mocked AI provider
  - Prompt includes photo analysis + business KB + platform
  - Platform-specific prompt differences (小红书 vs IG)
  - JSON parsing of spec response
  - Validates spec structure (slides array, each slide has type/duration/animation)

**Dependencies:** None (only needs AI::Provider interface)

---

### V5: GenerateVideoJob (Analyze + Plan)

**Deliverable:** Background job that runs analyzer + planner steps, updates VideoContent status and stores results. Rendering deferred to Phase 2.

**Files:**
- `app/jobs/generate_video_job.rb`
  - Find VideoContent, guard on `analyzing` status
  - Step 1: set `analyzing` → call Analyzer → store photo_analysis
  - Step 2: set `planning` → call Planner → store video_spec, caption, hashtags
  - Step 3: set `ready` (skip rendering for now)
  - On failure → set `failed`
  - Track AI cost (sum of analyzer + planner costs)

**Tests:**
- `spec/jobs/generate_video_job_spec.rb`
  - Mock Analyzer and Planner with `instance_double`
  - Verify calls with correct args
  - Verify status transitions (analyzing → planning → ready)
  - Verify photo_analysis and video_spec stored
  - Verify idempotency guard (skip if not analyzing)
  - Verify failure handling (status → failed)

**Pattern to follow:** `app/jobs/draft_response_job.rb` (status guard, service delegation)
**Dependencies:** V1, V3, V4

---

### V6: Plan Preview UI

**Deliverable:** Dashboard page showing the AI-planned video composition as a visual storyboard. Owner sees photo order, text overlays, slide types — no video yet.

**Files:**
- `app/controllers/admin/video_contents_controller.rb` — extend with `show`
- `app/views/admin/video_contents/show.html.erb` — storyboard layout: photos in planned order, slide type labels, text overlay preview, music track, duration
- `app/views/admin/video_contents/_slide_preview.html.erb` — partial per slide: photo thumbnail(s), animation label, text overlay, duration badge
- `app/views/admin/video_contents/index.html.erb` — list all VideoContents with status badges
- Turbo Stream updates for status changes during generation

**Tests:**
- Extend `spec/requests/admin/video_contents_spec.rb` — show renders storyboard, index lists items

**Dependencies:** V1, V5

---

### V7: Caption + Hashtag Editing

**Deliverable:** Owner can edit AI-generated caption and hashtags before posting. Turbo Frame inline editing.

**Files:**
- Extend `app/views/admin/video_contents/show.html.erb` — caption textarea + hashtag tag input in Turbo Frame
- Extend `app/controllers/admin/video_contents_controller.rb` — `update` action for caption/hashtags
- `app/views/admin/video_contents/_caption_editor.html.erb` — Turbo Frame partial

**Tests:**
- Extend `spec/requests/admin/video_contents_spec.rb` — PATCH updates caption/hashtags

**Dependencies:** V6

---

### V8: Renderer Service (Rails ↔ Remotion)

**Deliverable:** `VideoGenerator::Renderer` calls Remotion CLI, stores output MP4 in ActiveStorage. Wires rendering step into GenerateVideoJob.

**Files:**
- `app/services/video_generator/renderer.rb`
  - Accepts VideoContent record
  - Writes photo files to temp dir (from ActiveStorage)
  - Writes video_spec JSON to temp file
  - Calls Remotion CLI: `npx remotion render Slideshow --props=... --output=...`
  - Attaches output MP4 to VideoContent via ActiveStorage
  - Records render_duration_ms
  - Cleans up temp files
- Update `app/jobs/generate_video_job.rb` — add rendering step after planning

**Tests:**
- `spec/services/video_generator/renderer_spec.rb`
  - Mock shell execution (Open3 or similar)
  - Verify CLI called with correct args
  - Verify MP4 attached to VideoContent
  - Verify render_duration_ms recorded
  - Verify cleanup of temp files
  - Verify failure handling (non-zero exit code)

**Dependencies:** V5, R5 (Remotion project must be buildable)

---

### V9: Video Preview + Approval UI

**Deliverable:** HTML5 video player on show page. "Download MP4" button. "Regenerate" button.

**Files:**
- Extend `app/views/admin/video_contents/show.html.erb` — `<video>` player with ActiveStorage URL, download link, regenerate button
- Extend `app/controllers/admin/video_contents_controller.rb` — `regenerate` action (re-enqueues GenerateVideoJob)

**Tests:**
- Extend `spec/requests/admin/video_contents_spec.rb` — show renders video player when ready, regenerate enqueues job

**Dependencies:** V8

---

### V10: Content Bridge Integration

**Deliverable:** "Post to 小红书" / "Post to Instagram" buttons that trigger Content Bridge extension. Multi-platform generation from same photo set.

**Files:**
- Extend `app/views/admin/video_contents/show.html.erb` — "Post to X" buttons (reuse Stimulus controller from Content Bridge S10)
- Extend `app/controllers/admin/video_contents_controller.rb` — `generate_for_platform` action (creates new VideoContent for same photos, different platform)
- `app/views/admin/video_contents/_platform_buttons.html.erb` — partial: post buttons per platform

**Tests:**
- Extend `spec/requests/admin/video_contents_spec.rb` — generate_for_platform creates new record with same photos

**Dependencies:** V9, Content Bridge S10/E4

---

## Renderer Track

### R1: Remotion Project Scaffold

**Deliverable:** `video_renderer/` Node.js project that builds and can render a blank composition.

**Files:**
- `video_renderer/package.json` — remotion, @remotion/cli, react, typescript
- `video_renderer/tsconfig.json`
- `video_renderer/src/index.tsx` — composition registration (Slideshow component, 1080x1920, 30fps)
- `video_renderer/src/Slideshow.tsx` — main component: reads props (spec JSON + photo paths), renders slides sequentially
- `video_renderer/remotion.config.ts` — Remotion config

**Tests:** `cd video_renderer && npx remotion render Slideshow --props='{"spec":{"slides":[]},"photos":[]}' --output=/tmp/test.mp4` produces a valid (empty) MP4

**Dependencies:** None (start immediately)

---

### R2: SingleSlide + Ken Burns

**Deliverable:** `SingleSlide` component renders a single photo with Ken Burns zoom/pan animation.

**Files:**
- `video_renderer/src/slides/SingleSlide.tsx` — full-frame photo, configurable duration
- `video_renderer/src/animations/kenBurns.tsx` — Ken Burns effects: zoom_in, zoom_out, pan_left, pan_right. Uses Remotion `interpolate()` + `useCurrentFrame()`
- Update `video_renderer/src/Slideshow.tsx` — render SingleSlide based on spec

**Tests:** Render a spec with 2 single slides, verify output duration matches sum of slide durations

**Dependencies:** R1

---

### R3: GridSlide + TextSlide

**Deliverable:** Grid layouts (2-up, 4-grid) and text-only slides (intro/outro).

**Files:**
- `video_renderer/src/slides/GridSlide.tsx` — `grid_2x1` (side by side), `grid_2x2` (4-grid). Supports `fade_in_sequence` animation (photos appear one by one)
- `video_renderer/src/slides/TextSlide.tsx` — solid color background + large centered text. Good for intro ("隐藏在街角的宝藏拉面店") and outro (business name + contact)
- Update `video_renderer/src/Slideshow.tsx` — route slide types to correct components

**Tests:** Render a spec with mixed slide types, verify output contains all slides at correct durations

**Dependencies:** R1

---

### R4: TextOverlay + Transitions

**Deliverable:** Animated text overlays on photos. Crossfade and fade-through-black transitions between slides.

**Files:**
- `video_renderer/src/overlays/TextOverlay.tsx` — positioned text with fade-in animation. Configurable: position (top/bottom/center), style (title/label/subtitle)
- `video_renderer/src/overlays/styles.ts` — platform-specific text styles: `xiaohongshu_title` (bold, large, white shadow), `xiaohongshu_label` (rounded bg), `instagram_caption` (clean, minimal)
- `video_renderer/src/slides/transitions.tsx` — `crossfade` (0.5s overlap), `fade_through_black` (0.3s). Applied between consecutive slides using Remotion `<Sequence>` offsets

**Tests:** Render a spec with text overlays and transitions, verify overlays appear on correct slides

**Dependencies:** R2

---

### R5: Music + Fonts + CLI Render

**Deliverable:** Background music tracks, Chinese font support, and a clean CLI entry point that the Rails renderer service calls.

**Files:**
- `video_renderer/music/` — 5-6 royalty-free CC0 tracks by mood: upbeat_cafe, calm_zen, warm_acoustic, modern_minimal, traditional_chinese, energetic
- `video_renderer/fonts/NotoSansSC-Regular.otf` + `NotoSansSC-Bold.otf` — Noto Sans SC for Chinese text
- `video_renderer/src/styles/fonts.css` — `@font-face` declarations
- Update `video_renderer/src/Slideshow.tsx` — add `<Audio>` component with selected music track, fade in/out
- `video_renderer/src/render.ts` — CLI entry: reads spec JSON + photo paths from args, validates, calls Remotion render API programmatically (alternative to npx CLI)

**Tests:** Full end-to-end: render a complete spec with photos, Chinese text overlays, music, and mixed slide types → verify MP4 output, correct duration, non-zero file size

**Dependencies:** R2, R3, R4
**Source for music:** Pixabay (CC0), Free Music Archive
**Source for fonts:** Google Fonts (Noto Sans SC — OFL license)

---

## Dependency Graph

```
V1 ──┬──→ V2
     │
     ├──→ V3 ──┐
     │         ├──→ V5 ──→ V6 ──→ V7
     ├──→ V4 ──┘         │
     │                    │
     │              V8 ◄──┘
     │              │ (also needs R5)
     │              ▼
     │              V9 ──→ V10 (also needs CB S10/E4)
     │
R1 ──┬──→ R2 ──┬──→ R4
     │         │
     ├──→ R3   │
     │         │
     └─────────┴──→ R5 (needed by V8)
```

## Suggested Build Order (Solo Developer)

**Phase 1 — AI Pipeline (no video yet):**
1. **V1** — Model + migration (foundation)
2. **R1** — Remotion scaffold (quick win, parallel, validates Node.js setup)
3. **V3** — Analyzer service (vision AI)
4. **V4** — Planner service (composition AI)
5. **V5** — GenerateVideoJob (wire analyze + plan)
6. **V2** — Photo upload UI
7. **V6** — Plan preview UI (storyboard)
8. **V7** — Caption + hashtag editing

*Checkpoint: Owner uploads photos, sees AI-planned storyboard. Validates the AI
pipeline quality before investing in rendering.*

**Phase 2 — Rendering:**
9. **R2** — SingleSlide + Ken Burns
10. **R3** — GridSlide + TextSlide
11. **R4** — TextOverlay + transitions
12. **R5** — Music + fonts + CLI render
13. **V8** — Renderer service (Rails ↔ Remotion)
14. **V9** — Video preview + approval UI

*Checkpoint: Full pipeline works — upload photos, get MP4.*

**Phase 3 — Integration:**
15. **V10** — Content Bridge integration + multi-platform

*Checkpoint: One upload → multiple platform-optimized videos, postable via extension.*

---

## Verification

After each milestone, run:
- `bundle exec rspec spec/models/video_content_spec.rb` (V1)
- `bundle exec rspec spec/services/video_generator/` (V3, V4)
- `bundle exec rspec spec/jobs/generate_video_job_spec.rb` (V5)
- `bundle exec rspec spec/requests/admin/video_contents_spec.rb` (V2, V6, V7, V9, V10)
- `bundle exec rspec spec/services/video_generator/renderer_spec.rb` (V8)
- Renderer milestones: `cd video_renderer && npx remotion render ...` with test specs
- Full suite: `bundle exec rspec` after each milestone to catch regressions
