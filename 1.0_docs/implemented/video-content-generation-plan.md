# Video Content Generation — AI-Powered Social Media Slideshows (ARCHIVED)

> **Status: Phases 1-3 fully implemented.** AI vision analysis, composition planning,
> Remotion rendering, multi-platform support, photo library, and Content Bridge
> integration are all built. For planned polish, smart content generation, and
> premium video work, see `../roadmap.md`.

## Summary

Dashi generates slideshow videos from business photos for social media posting
(小红书, Instagram Reels, TikTok, Facebook). Owner uploads photos, AI analyzes
and plans composition, Remotion renders polished video, AI writes platform-native
captions. Owner previews in Dashi dashboard, then posts via Content Bridge
extension or manually.

Replaces the $2,700/yr agency workflow (slideshow video + caption) with AI that
actually reasons about photo selection and narrative — instead of random assembly.

## Why This Feature

- Immigrant SMB owners pay agencies 15-25k RMB/yr for basic slideshow videos
- The agency output is often random: photos in arbitrary order, no narrative
- AI can do better: vision analysis → intelligent composition → platform-native copy
- Same approval pattern as message drafts: Dashi generates, owner approves
- Cross-platform: same photos → different videos/captions for 小红书, IG, TikTok, FB

## Architecture

```
Owner uploads photos
        │
        ▼
┌─────────────────────────────┐
│  AI Vision Analysis         │  Gemini Flash (cheap, multimodal)
│  - Classify each photo      │  "storefront", "food close-up", "team", etc.
│  - Extract visual features  │  colors, composition, subject
│  - Score quality            │  blur, lighting, framing
└─────────────┬───────────────┘
              │
              ▼
┌─────────────────────────────┐
│  AI Content Planner         │  Gemini Flash / Claude
│  - Select photos for post   │  best N from the batch
│  - Plan narrative order     │  exterior → interior → product → team
│  - Choose layouts           │  single, 2-up, 4-grid per slide
│  - Assign text overlays     │  key selling points from KB
│  - Write caption            │  platform-native style (小红书 vs IG)
│  - Output: JSON spec        │
└─────────────┬───────────────┘
              │
              ▼
┌─────────────────────────────┐
│  Remotion Renderer          │  Node.js sidecar / microservice
│  - Reads JSON spec          │
│  - Renders video            │  transitions, Ken Burns, text animations
│  - Outputs MP4              │  platform-appropriate aspect ratio
│  - Stores in ActiveStorage  │
└─────────────┬───────────────┘
              │
              ▼
┌─────────────────────────────┐
│  Owner Preview & Approval   │  Dashi dashboard (Turbo)
│  - Watch video preview      │
│  - Edit caption if needed   │
│  - "Post to 小红书" button  │  → Content Bridge extension
│  - "Post to Instagram" btn  │  → Content Bridge extension
│  - Download MP4             │  for manual posting
└─────────────────────────────┘
```

## AI Vision Analysis

Each uploaded photo is sent to Gemini Flash with vision. One batch call per upload.

**Input:** Array of photos (base64 or GCS URLs)

**Output (JSON):**
```json
[
  {
    "index": 0,
    "category": "storefront",
    "subject": "exterior shot of restaurant with signage",
    "quality_score": 0.85,
    "colors": ["warm", "red", "wood"],
    "orientation": "landscape",
    "text_overlay_safe": true,
    "notes": "good establishing shot, clear signage visible"
  },
  {
    "index": 1,
    "category": "food_closeup",
    "subject": "bowl of ramen with egg and chashu",
    "quality_score": 0.92,
    "colors": ["warm", "golden", "rich"],
    "orientation": "square",
    "text_overlay_safe": false,
    "notes": "high quality food shot, full frame"
  }
]
```

**Categories:** storefront, interior, food_closeup, food_plated, product,
team_photo, customer, event, signage, menu, process, before_after, lifestyle

## AI Content Planner

Takes the vision analysis + business KB + target platform and outputs a structured
video spec.

**System prompt context:**
- Business name, type, KB (for relevant facts to highlight)
- Target platform (小红书 vs IG vs TikTok — different styles)
- Photo analysis from previous step
- Number of slides (default 5-8 for 小红书, 5-6 for Reels)

**Output (JSON):**
```json
{
  "slides": [
    {
      "type": "single",
      "photo_index": 0,
      "duration_sec": 4,
      "animation": "ken_burns_zoom_in",
      "text_overlay": {
        "text": "隐藏在街角的宝藏拉面店",
        "position": "bottom_center",
        "style": "xiaohongshu_title"
      }
    },
    {
      "type": "single",
      "photo_index": 1,
      "duration_sec": 3,
      "animation": "ken_burns_pan_left",
      "text_overlay": null
    },
    {
      "type": "grid_2x1",
      "photo_indices": [2, 3],
      "duration_sec": 4,
      "animation": "fade_in_sequence",
      "text_overlay": {
        "text": "招牌必点 🍜",
        "position": "top_center",
        "style": "xiaohongshu_label"
      }
    }
  ],
  "music": "upbeat_cafe",
  "aspect_ratio": "9:16",
  "caption": "发现一家超好吃的拉面店！汤底浓郁...",
  "hashtags": ["#美食探店", "#拉面", "#隐藏美食"],
  "platform": "xiaohongshu"
}
```

**Slide types:**
- `single` — one photo, full frame
- `grid_2x1` — two photos side by side
- `grid_2x2` — four photos in grid
- `split_before_after` — left/right comparison
- `text_only` — solid color background with large text (intro/outro)

**Animations:**
- `ken_burns_zoom_in` — slow zoom into photo (most common)
- `ken_burns_zoom_out` — slow zoom out
- `ken_burns_pan_left/right` — slow horizontal pan
- `fade_in` — simple fade from black
- `fade_in_sequence` — for grids, photos appear one by one
- `slide_in_left/right` — photo slides in from side

**Transitions between slides:**
- `crossfade` (default, 0.5s)
- `fade_through_black` (0.3s)

## Remotion Video Renderer

Remotion is a React-based video renderer that runs on Node.js. It takes the JSON
spec from the AI planner and renders an MP4.

### Setup

Remotion runs as a **Node.js sidecar** alongside the Rails app. Rails calls it
via HTTP or shell exec.

```
dashi/
├── video_renderer/              # Remotion project (Node.js)
│   ├── package.json
│   ├── src/
│   │   ├── index.tsx            # Composition registration
│   │   ├── Slideshow.tsx        # Main slideshow component
│   │   ├── slides/
│   │   │   ├── SingleSlide.tsx  # Full-frame single photo
│   │   │   ├── GridSlide.tsx    # 2-up or 4-grid layout
│   │   │   ├── TextSlide.tsx    # Text-only intro/outro
│   │   │   └── transitions.tsx  # Crossfade, fade-through-black
│   │   ├── overlays/
│   │   │   ├── TextOverlay.tsx  # Animated text on photos
│   │   │   └── styles.ts       # Platform-specific text styles
│   │   ├── animations/
│   │   │   └── kenBurns.tsx     # Ken Burns zoom/pan effects
│   │   └── render.ts           # CLI entry: reads JSON, renders MP4
│   ├── fonts/                   # Noto Sans SC, etc.
│   └── music/                   # Royalty-free tracks by mood
├── app/                         # Rails app
│   ├── services/
│   │   └── video_generator/
│   │       ├── analyzer.rb      # AI vision analysis
│   │       ├── planner.rb       # AI content planning
│   │       └── renderer.rb      # Calls Remotion, stores result
│   └── jobs/
│       └── generate_video_job.rb
```

### Render API

Rails calls Remotion via CLI:

```bash
cd video_renderer && npx remotion render Slideshow \
  --props='{"spec": <json_spec>, "photos": ["/path/to/img1.jpg", ...]}' \
  --output=/tmp/video_abc123.mp4 \
  --codec=h264 \
  --width=1080 --height=1920
```

Or via HTTP if running as a service:

```
POST /render
Body: { spec: <json_spec>, photo_urls: [...] }
Returns: { video_url: "..." }
```

### Platform Output Formats

| Platform | Aspect Ratio | Resolution | Max Duration |
|----------|-------------|------------|-------------|
| 小红书 | 9:16 (vertical) | 1080x1920 | 60s |
| Instagram Reels | 9:16 | 1080x1920 | 90s |
| TikTok | 9:16 | 1080x1920 | 60s |
| Facebook | 9:16 or 1:1 | 1080x1920 or 1080x1080 | 60s |

### Music Library

Bundle 10-15 royalty-free tracks categorized by mood:
- `upbeat_cafe` — coffee shop, restaurant, bakery
- `calm_zen` — spa, wellness, yoga
- `energetic` — gym, sports, active
- `warm_acoustic` — general small business
- `modern_minimal` — tech, professional services
- `traditional_chinese` — Chinese restaurant, tea house

AI planner selects mood based on business type and photo content.
Source: Pixabay, Free Music Archive, or similar CC0 libraries.

### Chinese Font Support

Remotion renders via Puppeteer/Chrome, so CJK fonts work natively. Bundle:
- **Noto Sans SC** — clean, modern, works for both 小红书 and IG
- **ZCOOL XiaoWei** — decorative, good for titles
- **Source Han Sans** — Adobe's pan-CJK font, excellent coverage

Load via `@font-face` in the Remotion project. No FFmpeg font headaches.

## Data Model

```ruby
# Migration
create_table :video_contents do |t|
  t.references :business, null: false, foreign_key: true
  t.string :title                          # AI-generated or owner-set
  t.string :status, default: "analyzing"   # analyzing → planning → rendering → ready → posted
  t.jsonb :photo_analysis, default: []     # Vision AI output per photo
  t.jsonb :video_spec, default: {}         # AI planner JSON spec
  t.string :caption                        # AI-generated caption
  t.string :hashtags, array: true, default: []
  t.string :platform                       # xiaohongshu, instagram, tiktok, facebook
  t.string :aspect_ratio, default: "9:16"
  t.string :music_track
  t.float :ai_cost_cents                   # Total AI cost (vision + planning)
  t.integer :render_duration_ms            # How long Remotion took
  t.timestamps
end

# Photos attached via ActiveStorage
# Video output attached via ActiveStorage
```

## Rails Services

### VideoGenerator::Analyzer

```ruby
# Sends photos to Gemini Flash vision API, returns structured analysis.
# Uses batch mode: all photos in one request to minimize API calls.
module VideoGenerator
  class Analyzer
    def analyze(photos)
      # photos: array of ActiveStorage blobs
      # Returns: array of photo analysis hashes
    end
  end
end
```

### VideoGenerator::Planner

```ruby
# Takes photo analysis + business KB + platform, asks AI to plan the video.
# Returns structured JSON spec for Remotion.
module VideoGenerator
  class Planner
    def plan(photo_analysis:, business:, platform:)
      # Returns: video spec hash (slides, music, caption, hashtags)
    end
  end
end
```

### VideoGenerator::Renderer

```ruby
# Calls Remotion CLI/HTTP to render the video from the spec.
# Stores output MP4 in ActiveStorage.
module VideoGenerator
  class Renderer
    def render(video_content)
      # Calls Remotion, attaches MP4 to video_content
    end
  end
end
```

### GenerateVideoJob

```ruby
# Background job that orchestrates the full pipeline.
# analyze → plan → render → notify owner
class GenerateVideoJob < ApplicationJob
  def perform(video_content_id)
    vc = VideoContent.find(video_content_id)

    # Step 1: Analyze photos
    vc.update!(status: "analyzing")
    analysis = VideoGenerator::Analyzer.new.analyze(vc.photos)
    vc.update!(photo_analysis: analysis)

    # Step 2: Plan video
    vc.update!(status: "planning")
    spec = VideoGenerator::Planner.new.plan(
      photo_analysis: analysis,
      business: vc.business,
      platform: vc.platform
    )
    vc.update!(video_spec: spec, caption: spec[:caption], hashtags: spec[:hashtags])

    # Step 3: Render
    vc.update!(status: "rendering")
    VideoGenerator::Renderer.new.render(vc)
    vc.update!(status: "ready")

    # Step 4: Notify owner
    # SMS/WhatsApp: "Your video is ready! Review it in Dashi."
  end
end
```

## Dashboard UI

### Upload Flow

1. Owner goes to Content → New Video
2. Uploads 5-20 photos (drag and drop)
3. Selects target platform (小红书, IG, TikTok, FB)
4. Clicks "Generate" → GenerateVideoJob runs
5. Progress shown via Turbo Streams (analyzing → planning → rendering → ready)

### Preview & Edit

1. Video player (HTML5 `<video>` tag with MP4)
2. Caption editor (textarea, pre-filled by AI)
3. Hashtag editor (tag input, pre-filled by AI)
4. "Regenerate" button (re-runs planner + renderer with tweaked params)
5. "Post to 小红书" / "Post to Instagram" → Content Bridge extension
6. "Download MP4" → for manual posting

### Multi-Platform

Same photos → multiple videos. Owner uploads once, then:
- "Generate for 小红书" → vertical video, Chinese caption, 小红书-style copy
- "Generate for Instagram" → vertical video, English caption, IG-style copy
- Different text overlay styles, caption voice, hashtags per platform

## Implementation Phases

### Phase 1: Photo Analysis + Planning (no video yet)

Build the AI pipeline that analyzes photos and plans video composition.
Output is a JSON spec — no rendering yet. Owner sees the plan in dashboard.

1. `VideoContent` model + migration
2. Photo upload UI (ActiveStorage direct upload)
3. `VideoGenerator::Analyzer` — Gemini Flash vision analysis
4. `VideoGenerator::Planner` — AI composition planning
5. `GenerateVideoJob` (analyze + plan steps only)
6. Dashboard: upload photos, see analysis results + planned composition
7. Caption + hashtag display and editing

**Deliverable:** Owner uploads photos, AI returns a plan showing which photos
in what order with what text overlays. No video output yet — validates the AI
pipeline before investing in Remotion setup.

### Phase 2: Remotion Renderer

Set up Remotion and wire it to the planning output.

1. `video_renderer/` Node.js project scaffold
2. `SingleSlide` component (photo + Ken Burns animation)
3. `GridSlide` component (2-up and 4-grid layouts)
4. `TextOverlay` component (animated text on photos)
5. Crossfade transition between slides
6. Music track overlay
7. Chinese font support (Noto Sans SC)
8. `VideoGenerator::Renderer` — calls Remotion CLI
9. `GenerateVideoJob` full pipeline (analyze → plan → render)
10. Dashboard: video preview player

**Deliverable:** Full working pipeline — upload photos, get a polished MP4.

### Phase 3: Multi-Platform + Content Bridge Integration

Platform-specific output and posting via extension.

1. Platform-specific caption styles (小红书 vs IG vs TikTok)
2. Platform-specific text overlay styles
3. Multi-platform generation from same photo set
4. Content Bridge extension integration for posting
5. "Post to X" buttons in dashboard → extension prefill

**Deliverable:** One photo upload → multiple platform-optimized videos + captions,
postable via Content Bridge extension.

### Phase 4: Polish

1. More slide types (before/after, text-only intro/outro)
2. More animations and transitions
3. Template system (save and reuse video styles)
4. Music library expansion
5. Video regeneration with owner feedback ("make it shorter", "swap photos 2 and 3")

### Phase 5: Photo Library + Smart Content Generation

Decouple photo uploads from video creation. Build a persistent business photo
library that AI uses as source material for both video slideshows and image posts.

1. **BusinessPhoto model** — persistent photo library per business
   - `business_id`, ActiveStorage attachment, AI classification (category,
     quality_score, colors, orientation, text_overlay_safe, subject)
   - Photos uploaded anytime, not tied to a specific video
   - Photos from video creation also saved to the library
2. **Photo upload flow** — standalone upload UI in dashboard (drag & drop batch)
   - AI vision analysis runs on upload (same Analyzer service)
   - Owner browses, tags, and deletes photos from their library
3. **Image post support** — add `content_type: "image"` to VideoContent
   - AI selects best photos from library, writes caption + hashtags
   - No Remotion rendering — just photo selection + caption
   - Platform-specific formatting (carousel for IG, single for FB, etc.)
4. **AI-suggested content** — AI analyzes photo library and suggests video/post
   ideas ("You have 5 new food photos — want a 小红书 food tour video?")
5. **Auto-generation setting** — toggle on Business model
   - Periodic job checks for new unposted photos, generates suggestions
   - Pings owner via SMS/WhatsApp/Telegram to review and approve
   - Owner approves → renders → posts via Content Bridge or download
6. **Prompt-based generation** — owner types "make a video showcasing our new
   menu items", AI selects photos from library + plans composition

**Deliverable:** Owner uploads photos over time, Dashi proactively generates
platform-ready content (videos + image posts), owner reviews and posts.

### Phase 6: Premium AI Video (paid feature — Revid.ai)

Gate behind premium tier. Only build after validating Phase 1-5 demand with basic
Remotion slideshows. Revid.ai adds AI-powered effects that are hard to replicate
with Remotion alone.

**What Revid.ai adds over Remotion:**
- AI Image Animator — adds motion/parallax to static photos (photo "comes alive")
- AI-generated hooks and scripts tuned for virality
- AI voiceover generation (multilingual)
- Auto-publish API to multiple platforms
- Trend-aware content suggestions

**Integration:**
1. `VideoGenerator::RevidRenderer` — alternative renderer using Revid.ai API
2. AI planner outputs same JSON spec, renderer adapter picks Remotion or Revid
3. Business model: `video_tier` field on Business (`basic` = Remotion, `premium` = Revid.ai)
4. Premium videos get "AI Enhanced" badge in dashboard
5. Owner can preview both basic and premium renders side by side

**Revid.ai API:**
- Requires Growth plan ($39/mo) for API access
- Credit-based: 1 credit + options per video, ~2,000 credits/mo on Growth
- REST API (same as Typeframes API, beta) — key-authenticated
- Make.com / Zapier / n8n integrations available

**Cost model (premium tier):**

| Component | Cost per video | Notes |
|-----------|---------------|-------|
| Gemini Flash vision + planning | ~$0.003 | Same as basic |
| Revid.ai render | ~$0.02-0.10 | Depends on credits consumed per video |
| **Total** | **~$0.02-0.10/video** | Still 500x cheaper than agency |

Pass Revid.ai cost through to premium pricing. Basic tier stays free (Remotion).

> **Scheduling note:** Post scheduling (queue videos for future posting at
> optimal times) is a future premium feature. Not in scope for initial build.
> When implemented: Dashi queues posts with target datetime, notifies owner
> via SMS/WhatsApp when it's time to post, or Content Bridge extension
> auto-posts if running.

## Cost Estimates

### Basic Tier (Remotion — included)

| Component | Cost per video | Notes |
|-----------|---------------|-------|
| Gemini Flash vision (10 photos) | ~$0.002 | ~500 tokens per photo analysis |
| Gemini Flash planning | ~$0.001 | Single planning call |
| Remotion render | $0 | Self-hosted, CPU time only |
| Music | $0 | CC0 / royalty-free |
| **Total** | **~$0.003/video** | Negligible |

### Premium Tier (Revid.ai — paid add-on)

| Component | Cost per video | Notes |
|-----------|---------------|-------|
| Gemini Flash vision + planning | ~$0.003 | Same AI pipeline |
| Revid.ai API render | ~$0.02-0.10 | Credit-based, varies by options |
| Platform fee | ~$0.02/video | $39/mo ÷ ~2000 credits |
| **Total** | **~$0.04-0.12/video** | Pass through in premium pricing |

Compare to agency: ~$50-75/video (20k RMB ÷ ~300 videos/yr)

## Server Requirements

Remotion rendering is CPU-intensive (~10-30s per video depending on duration
and complexity). Options:

- **Same server as Rails** — fine for low volume (<10 videos/day)
- **Dedicated render worker** — separate container/VM for rendering
- **Remotion Lambda** — AWS Lambda rendering (pay-per-render, ~$0.01/video)

Start with same server. Move to dedicated worker if rendering blocks other jobs.
