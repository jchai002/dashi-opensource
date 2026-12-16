// Dashi Content Bridge — Xiaohongshu Content Script
//
// Runs on xiaohongshu.com when the user is viewing one of their own posts.
// Reads the post's title, body, hashtags, and media from the DOM so the
// user can repurpose it on other platforms via the Dashi dashboard.
//
// The server only uses AI as a fallback if the note type implies media
// (video/image) but the extension couldn't find it in the DOM.

console.log("[Dashi] Xiaohongshu content script loaded on", window.location.href);

// ─── DOM Extraction ───────────────────────────────────────────────────────────

function extractNoteData() {
  // XHS opens posts as modals when clicking from a feed — the note content
  // lives inside an overlay element, not in the top-level page. Scope all
  // selectors to the modal when present, otherwise fall back to the full page.
  const root = findNoteRoot();

  const container = root.querySelector("#noteContainer, .note-container");

  // Xiaohongshu sets data-type to "normal" for image posts — treat it as
  // unknown and fall through to DOM-based detection which checks for carousels.
  const rawType = container?.dataset?.type;
  const noteType = (rawType && rawType !== "normal") ? rawType : detectNoteType(root);

  const title =
    root.querySelector("#detail-title")?.textContent?.trim() ||
    root.querySelector(".title")?.textContent?.trim() ||
    "";

  const body =
    root.querySelector(".note-text")?.textContent?.trim() ||
    root.querySelector(".desc")?.textContent?.trim() ||
    "";

  // Strip hashtag text from body (hashtags captured separately)
  const hashtags = [
    ...root.querySelectorAll('a.tag, a#hash-tag, [id="hash-tag"]'),
  ]
    .map((el) => el.textContent.trim().replace(/^#/, ""))
    .filter((t) => t.length > 0);

  const author =
    root.querySelector(".username")?.textContent?.trim() ||
    root.querySelector(".author .name")?.textContent?.trim() ||
    "";

  // Images: grab carousel/swiper images in visual order.
  const images = extractOrderedImages(root);

  // Video: grab source URL (will be blob: in most cases)
  const videos = [
    ...root.querySelectorAll(
      ".player-container video, .media-container video, video[src]"
    ),
  ]
    .map((el) => el.src)
    .filter((src) => src);

  // Thumbnails are only useful for video notes (non-blob, downloadable poster).
  const thumbnails = noteType === "video"
    ? [...root.querySelectorAll('img[src*="spectrum"], img[src*="sns-webpic"]')]
        .map((el) => el.src)
        .filter((src) => src.startsWith("http"))
    : [];

  // Grab raw HTML as fallback for AI re-parse if selectors miss content
  const rawHtml = container?.innerHTML?.substring(0, 50000) || "";

  return {
    note_type: noteType,
    title,
    body: cleanBody(body, hashtags),
    hashtags,
    author,
    images: [...new Set(images)],
    videos,
    thumbnails: [...new Set(thumbnails)],
    source_url: window.location.href,
    raw_html: rawHtml,
  };
}

// Find the root element to scope selectors to. When a post is opened as a
// modal (clicked from feed/search), the note content lives inside #noteContainer
// which XHS injects into the DOM dynamically. We scope to that container to
// avoid picking up grid/feed elements from the page underneath.
function findNoteRoot() {
  // #noteContainer is present in both modal and direct page views
  const noteContainer = document.querySelector("#noteContainer, .note-container");
  if (noteContainer) return noteContainer;

  // No note container found — use the full document
  return document;
}

// Clean hashtag text out of the body since we capture them separately
function cleanBody(body, hashtags) {
  let cleaned = body;
  for (const tag of hashtags) {
    cleaned = cleaned.replace(`#${tag}`, "").replace(tag, "");
  }
  return cleaned.replace(/\s+/g, " ").trim();
}

// Extract carousel/swiper images in the correct visual order.
// Xiaohongshu's swiper renders all slides in the DOM but uses CSS transforms
// for positioning. Slides often have data-index attributes that reflect the
// real order — use those when available, otherwise fall back to DOM order.
function extractOrderedImages(root = document) {
  const isContentImage = (src) =>
    src && src.startsWith("http") && !src.includes("avatar") && !src.includes("icon");

  // Try swiper slides first — they carry data-index for ordering
  const slides = root.querySelectorAll(".swiper-slide");
  if (slides.length > 0) {
    const indexed = [];
    for (const slide of slides) {
      const img = slide.querySelector("img");
      if (!img || !isContentImage(img.src)) continue;
      const idx = parseInt(slide.dataset.index ?? slide.getAttribute("data-swiper-slide-index"), 10);
      indexed.push({ index: Number.isFinite(idx) ? idx : indexed.length, src: img.src });
    }
    if (indexed.length > 0) {
      indexed.sort((a, b) => a.index - b.index);
      return [...new Set(indexed.map((i) => i.src))];
    }
  }

  // Fallback: grab all content images in DOM order
  const imgs = [
    ...root.querySelectorAll(
      ".note-content img, .carousel img, .media-container img"
    ),
  ]
    .map((el) => el.src)
    .filter(isContentImage);

  return [...new Set(imgs)];
}

// Fallback note type detection when data-type attribute isn't present
function detectNoteType(root = document) {
  if (root.querySelector("video, .player-container")) return "video";
  if (
    root.querySelector(
      ".carousel, .swiper-slide, .note-content img[src*='spectrum']"
    )
  )
    return "image";
  return "text";
}

// Check if we're on a note page or have a note modal open.
// Returns false on grid/profile/search pages where no specific note is visible.
function isNotePage() {
  // #noteContainer is the definitive signal — present in both modal and
  // direct page views, absent on grid/profile/search pages.
  if (document.querySelector("#noteContainer, .note-container")) return true;

  // URL fallback for edge cases where the DOM hasn't rendered yet
  const path = window.location.pathname;
  if (path.startsWith("/explore/") || path.startsWith("/discovery/item/")) return true;

  return false;
}

// Wait for the note container to appear in the DOM. XHS injects modal content
// asynchronously after a click — this polls briefly so we don't miss it.
function waitForNoteContainer(maxWaitMs = 3000) {
  return new Promise((resolve) => {
    const el = document.querySelector("#noteContainer, .note-container");
    if (el) return resolve(el);

    const interval = 200;
    let elapsed = 0;
    const timer = setInterval(() => {
      elapsed += interval;
      const found = document.querySelector("#noteContainer, .note-container");
      if (found) {
        clearInterval(timer);
        resolve(found);
      } else if (elapsed >= maxWaitMs) {
        clearInterval(timer);
        resolve(null);
      }
    }, interval);
  });
}

// ─── Message Handling ─────────────────────────────────────────────────────────

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg.type === "extract_page") {
    // Use async flow to allow polling for the modal container
    (async () => {
      try {
        // Wait for the note container if it isn't in the DOM yet (modal opening)
        const container = await waitForNoteContainer();

        if (!container && !isNotePage()) {
          sendResponse({
            ok: false,
            error:
              "No note open. Open a Xiaohongshu post first, then try again.",
          });
          return;
        }

        const data = extractNoteData();

        if (!data.title && !data.body) {
          sendResponse({
            ok: false,
            error:
              "Could not find note content. Make sure you're on a Xiaohongshu note page.",
          });
          return;
        }

        // Send to background → Dashi API
        chrome.runtime.sendMessage(
          { type: "extract", platform: "xiaohongshu", data },
          (response) => {
            sendResponse(response);
          }
        );
      } catch (err) {
        console.error("[Dashi] Extraction error:", err);
        sendResponse({ ok: false, error: err.message });
      }
    })();

    return true; // keep channel open for async response
  }
});
