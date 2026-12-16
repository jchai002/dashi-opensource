# Content Bridge — Chrome Extension Architecture (ARCHIVED)

> **Status: Fully implemented.** Extension scaffold, extractors (Xiaohongshu, Douyin),
> posting prefill scripts (Facebook, Instagram, TikTok, Xiaohongshu), and all server
> endpoints are built. This file is kept as a reference for the architecture decisions.
> For planned work (auto-sync, scheduled calendar), see `../roadmap.md`.

## Summary

Content Bridge enables immigrant SMB owners to cross-post content from Chinese
social platforms (RED/Xiaohongshu, Douyin, TikTok) to Western platforms (Facebook,
Instagram, TikTok, LinkedIn). Originally built as a standalone Node.js CLI with
Playwright browser automation. Now redesigned as a **Chrome extension + Dashi
server** — no desktop app, no Playwright on client, no Node.js requirement.

## Why Chrome Extension

| Approach | Pros | Cons |
|---|---|---|
| Playwright CLI (original) | Full control, headless | Needs Node.js, desktop app, bot-detectable |
| Official APIs (TikTok, Meta) | Legit, no ban risk | App store listing required, months of review, posts private until audit (TikTok) |
| **Chrome extension** | Zero detection risk, tiny install, runs in real browser | Chrome-only, extension store review |

The extension runs in the user's actual browser with their real cookies, fingerprint,
and IP. There is nothing artificial to detect — it's indistinguishable from the user
copying and pasting content manually.

## Architecture

```
Dashi Web App (Rails + Turbo)          Chrome Extension (~50KB)
┌────────────────────────────┐         ┌──────────────────────────┐
│                            │         │                          │
│  Content management UI     │         │  background.js           │
│  - View extracted content  │         │  (service worker)        │
│  - Edit translations       │         │                          │
│  - "Post to TikTok" btn   │──msg──→ │  content scripts:        │
│  - "Post to Facebook" btn  │         │  - xiaohongshu.js        │
│  - "Extract this page" btn │         │  - douyin.js             │
│                            │         │  - tiktok.js (post)      │
│  API endpoints:            │         │  - facebook.js (post)    │
│  POST /api/cb/parse        │←──raw── │                          │
│  POST /api/cb/adapt        │  text   │  popup/                  │
│  GET  /api/cb/status       │──json─→ │  - popup.html (mini UI)  │
│                            │         │  - popup.js              │
└────────────────────────────┘         └──────────────────────────┘
         │
         ▼
   Dashi Server
   - Gemini/Claude API for parsing & translation
   - Media download & storage (server fetches CDN URLs)
   - Content state tracking (what's been extracted/posted)
```

## Extension Structure

```
dashi/
├── extension/
│   ├── manifest.json          # MV3 manifest, permissions, content script matches
│   ├── background.js          # Service worker — routes messages, talks to Dashi API
│   ├── content/
│   │   ├── xiaohongshu.js     # Extract DOM on RED post pages
│   │   ├── douyin.js          # Extract DOM on Douyin post pages
│   │   ├── tiktok-post.js    # Prefill TikTok upload form
│   │   ├── facebook-post.js  # Prefill Facebook composer via Meta Business Suite
│   │   └── instagram-post.js # Prefill Instagram caption on step 3 of wizard
│   ├── popup/
│   │   ├── popup.html         # Extension popup UI
│   │   └── popup.js           # Status, settings, manual trigger
│   ├── lib/
│   │   └── messaging.js       # Shared messaging helpers
│   └── icons/
│       ├── icon-16.png
│       ├── icon-48.png
│       └── icon-128.png
├── app/                       # Rails app (existing)
...
```

## Data Flow

### Extraction (RED/Douyin → Dashi)

1. User browses RED normally, lands on a post they want to cross-post
2. User clicks extension icon → "Extract this page" (or Dashi web app triggers it)
3. Content script reads DOM: body text, all img URLs, video sources, meta tags,
   performance entries (same logic as current `scripts/extract/xiaohongshu.ts`)
4. Extension sends raw data to Dashi API: `POST /api/cb/parse`
5. Dashi server calls Gemini to parse structured content (title, body, hashtags,
   media URLs) — same prompt as current `scripts/extract/xiaohongshu.ts`
6. Dashi server downloads media from CDN URLs (images via fetch, video via
   server-side yt-dlp or direct download)
7. Parsed content stored in Dashi DB, shown in content management UI

### Adaptation (Dashi server)

1. User views extracted content in Dashi, clicks "Adapt for Facebook"
2. Dashi server calls Gemini/Claude to translate and reformat — same prompt as
   current `scripts/adapt/facebook.ts`
3. Adapted content shown for user review/editing

### Posting (Dashi → TikTok/Facebook via extension)

1. User clicks "Post to TikTok" in Dashi web app
2. Dashi page sends message to extension via `externally_connectable`
3. Extension opens TikTok upload page in a new tab
4. Content script prefills: caption, hashtags, uploads media file
5. **Extension stops. Tab comes to foreground.**
6. User reviews, adjusts if needed, clicks Post themselves
7. Extension detects post success, notifies Dashi API

Zero bot detection risk — the human performs the final action.

## Manifest (MV3)

```json
{
  "manifest_version": 3,
  "name": "Dashi Content Bridge",
  "version": "1.0.0",
  "description": "Cross-post content between social platforms",
  "permissions": [
    "activeTab",
    "storage",
    "downloads"
  ],
  "host_permissions": [
    "https://www.xiaohongshu.com/*",
    "https://www.douyin.com/*",
    "https://www.tiktok.com/*",
    "https://www.facebook.com/*",
    "https://business.facebook.com/*",
    "https://creator.xiaohongshu.com/*"
  ],
  "externally_connectable": {
    "matches": [
      "https://dashi.example.com/*",
      "http://localhost:3000/*"
    ]
  },
  "background": {
    "service_worker": "background.js"
  },
  "content_scripts": [
    {
      "matches": ["https://creator.xiaohongshu.com/publish/update*"],
      "js": ["content/xiaohongshu.js"]
    },
    {
      "matches": ["https://www.douyin.com/video/*"],
      "js": ["content/douyin.js"]
    },
    {
      "matches": ["https://www.tiktok.com/upload*"],
      "js": ["content/tiktok-post.js"]
    },
    {
      "matches": ["https://business.facebook.com/*", "https://www.facebook.com/*"],
      "js": ["content/facebook-post.js"]
    },
    {
      "matches": ["https://business.facebook.com/*"],
      "js": ["content/instagram-post.js"]
    }
  ],
  "action": {
    "default_popup": "popup/popup.html",
    "default_icon": {
      "16": "icons/icon-16.png",
      "48": "icons/icon-48.png",
      "128": "icons/icon-128.png"
    }
  }
}
```

## Dashi Server Endpoints (new)

```
POST /api/cb/parse
  Body: { raw_text, img_urls[], video_urls[], meta_tags, source_url, platform }
  Returns: { title, body, hashtags[], author, media_urls[] }
  Action: Calls Gemini to parse structured content, downloads media

POST /api/cb/adapt
  Body: { content_id, target_platform }
  Returns: { text, hashtags[], media_paths[] }
  Action: Calls Gemini/Claude to translate and reformat

GET /api/cb/content/:id
  Returns: Full content record with all adaptations

POST /api/cb/posted
  Body: { content_id, target_platform, success }
  Action: Records that content was posted, updates state
```

## What Carries Over from skill-content-bridge

| Original file | Becomes | Notes |
|---|---|---|
| `scripts/extract/xiaohongshu.ts` page.evaluate() | `extension/content/xiaohongshu.js` | Same DOM extraction, now native |
| `scripts/extract/xiaohongshu.ts` Gemini prompt | `app/services/content_bridge/parser.rb` | Server-side, Ruby |
| `scripts/adapt/facebook.ts` Gemini prompt | `app/services/content_bridge/adapter.rb` | Server-side, Ruby |
| `scripts/post/facebook.ts` form-fill logic | `extension/content/facebook-post.js` | Prefill only, no submit |
| `scripts/lib/gemini.ts` | `app/services/ai/providers/gemini_provider.rb` | Or reuse existing Claude provider |
| `scripts/lib/media.ts` download logic | `app/services/content_bridge/media_downloader.rb` | Server downloads media |
| `scripts/lib/state.ts` | Dashi DB (content_bridge_items table) | Proper persistence |
| `scripts/monitor/xiaohongshu.ts` | Extension detects when user is on RED | No server-side monitoring needed |

## What's Eliminated

- Playwright (entire dependency — 200MB+ Chromium binary)
- Patchright / stealth plugins
- Node.js runtime requirement on client
- Headless browser bot detection cat-and-mouse
- scripts/lib/browser.ts (persistent context management)
- scripts/auth.ts (extension uses browser's real session)
- Desktop app packaging (Electron/Tauri)

## Implementation Phases

### Phase A: Extension scaffold + extraction

1. Create `extension/` directory structure in dashi repo
2. Build xiaohongshu.js content script (DOM extraction)
3. Build background.js service worker (message routing)
4. Add Dashi API endpoint `POST /api/cb/parse` (Gemini parsing)
5. Add media download service (server-side)
6. Build popup UI (extract button, status)

### Phase B: Content management UI in Dashi

1. ContentBridgeItem model + migrations
2. Content list view (extracted posts)
3. Adaptation UI (translate, edit, preview)
4. Add `POST /api/cb/adapt` endpoint

### Phase C: Posting via extension

1. Build tiktok-post.js content script (prefill upload form)
2. Build facebook-post.js content script (prefill composer)
3. Wire "Post to X" buttons in Dashi UI → extension messaging
4. Post status tracking

### Phase D: Polish + Chrome Web Store

1. Extension icon and branding
2. Error handling and retry logic
3. Chrome Web Store listing and review
4. User documentation

## Media Handling

Extension cannot save files to arbitrary paths. Media flow:

1. Extension extracts media CDN URLs from page DOM
2. Sends URLs to Dashi server
3. Server downloads media (fetch for images, yt-dlp for video)
4. Server stores in ActiveStorage
5. For posting: server provides download URL → extension fetches blob →
   creates File via DataTransfer API → sets on file input

Alternative for posting: extension downloads media directly from CDN URL
(if still accessible) and uploads to target platform.

## Communication: Dashi ↔ Extension

Uses `externally_connectable` for secure cross-origin messaging:

```js
// Dashi web app (in browser)
chrome.runtime.sendMessage(EXTENSION_ID, {
  type: 'post',
  platform: 'tiktok',
  content: { text: '...', hashtags: [...], mediaUrl: '...' }
}, (response) => {
  console.log('Extension acknowledged:', response);
});

// Extension background.js
chrome.runtime.onMessageExternal.addListener((msg, sender, sendResponse) => {
  if (msg.type === 'post') {
    // Open target platform tab, inject content script, prefill form
  }
});
```

Extension ID is stable after Chrome Web Store publish. During development,
use the unpacked extension's generated ID.

## Security

- Extension only runs on whitelisted domains (manifest host_permissions)
- externally_connectable only accepts messages from Dashi domain
- No API keys in extension — all AI calls go through Dashi server
- No credentials stored in extension — uses browser's existing sessions
- Content scripts are sandboxed per Chrome's security model
- Server endpoints require Dashi authentication (session cookie)

## Ban Risk Assessment

| Action | Risk | Reason |
|---|---|---|
| Extracting content on RED | ~0% | Reading DOM in user's real browser — identical to user browsing |
| Prefilling TikTok upload form | ~0% | Form filling, user clicks Post — identical to copy-paste |
| Prefilling Facebook composer | ~0% | Same as above |
| Auto-posting (if we did it) | 15-25% | Programmatic click on Post button — detectable |

By stopping before the final Post click and letting the human do it,
ban risk is effectively zero across all platforms.

## Implementation Notes

### Xiaohongshu Scraping

User navigates to their own note on the creator dashboard:
`https://creator.xiaohongshu.com/publish/update?source=official&id={note_id}&noteType=video`

The extension content script runs on this page and extracts the DOM (title, body,
images, video, hashtags, author). This is the user's own content on their own
creator dashboard — zero ban risk (just DOM reading, no extra HTTP requests).

Update `content_scripts` matches to include:
```
"https://creator.xiaohongshu.com/publish/update*"
```

### Posting Target: Meta Business Suite

Use **Meta Business Suite** (`business.facebook.com`) as the posting target for
both Facebook and Instagram. One interface instead of two.

The Facebook page URL can be constructed from the `platform_asset_id` stored
during Meta OAuth: `https://www.facebook.com/{page_id}`

### Extension Holds Content, Prefills When Ready

When the Dashi webapp triggers a post, the extension receives the adapted content
(text, hashtags, media URL) and **holds it in memory**. The extension then detects
which UI state the user is on and prefills when the right form is visible.

If the extension doesn't see the expected form (wrong step, wrong page, "Switch
into Page" prompt, etc.), it should show a banner/tooltip:
"Ready to paste — navigate to the text field and click Paste" (or similar).

This way the extension doesn't need to navigate or click through wizard steps.
It just waits for the right DOM elements to appear, then prefills.

### Media Upload via File Input

Both FB and IG composers have a standard `<input type="file">` element. The
extension can set files on it programmatically using the `DataTransfer` API —
no synthetic clicks or drag simulation needed:

```js
const input = document.querySelector('input[type="file"]');
const dt = new DataTransfer();
dt.items.add(file); // File object created from fetched blob
input.files = dt.files;
input.dispatchEvent(new Event("change", { bubbles: true }));
```

File input details (from inspecting live HTML):
- **Facebook**: `accept="image/*,image/heif,image/heic,video/*,video/mp4,video/x-m4v,video/x-matroska,.mkv" multiple`
- **Instagram**: `accept="image/avif,image/jpeg,image/png,image/heic,image/heif,video/mp4,video/quicktime" multiple`

Media source: extension fetches blob from Dashi server (ActiveStorage URL) and
creates a `File` object. Fallback: prompt user to select file manually.

### Facebook Posting Flow

Facebook composer is 2 steps:
1. **Compose**: Text box + file input for media
2. **Preview**: Review post + click Post

Extension behavior:
- On step 1: prefill the text box with adapted content AND set media on the
  file input via DataTransfer API
- If user sees "Switch into Page" prompt, they handle it manually — extension
  shows a note: "Make sure you're managing your Page before posting"
- User reviews and clicks Post themselves

### Instagram Posting Flow (3 steps)

Instagram posting through Meta Business Suite is a 3-step wizard:
1. **Upload**: Drag-drop zone / file input for media
2. **Filters**: Choose filters (can skip/click Next)
3. **Details form**: Text, hashtags, location — all on one form, then click Share

Extension behavior:
- On step 1: set media on the file input via DataTransfer API. User clicks Next
- On step 2: extension does nothing. User skips or picks a filter, clicks Next
- On step 3: prefill the caption text area and hashtag fields
- User clicks Share themselves

### Minimizing Automated Clicks

Do NOT automate clicking through multi-step wizards on Facebook or Instagram.
Risks of automated clicking:
- Bot detection (Meta monitors interaction patterns, timing, DOM events)
- Account suspension (fake engagement detection systems)
- DOM fragility (Meta changes selectors frequently, breaking automation)

The extension should be **thin**: scrape on input, prefill text on output.
Everything in between (adapt, edit, manage) happens in the Dashi webapp.
