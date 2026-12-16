// Dashi Content Bridge — TikTok Posting Content Script
//
// Runs on tiktok.com/tiktokstudio/upload*. TikTok Studio has a two-step flow:
//   Step 1: Select video file (hidden <input type="file" accept="video/*">)
//   Step 2: Add description (Draft.js contenteditable), hashtags, then Post
//
// The page auto-advances from step 1 to step 2 once a video is attached.
// The caption editor uses Draft.js (public-DraftEditor-content with role="combobox").

console.log("[Dashi] TikTok post content script loaded on", window.location.href);

const PLATFORM = "tiktok";

// Check for pending content on load
chrome.runtime.sendMessage({ type: "get_pending_content", platform: PLATFORM }, async (response) => {
  if (!response?.ok || !response.content) {
    console.log("[Dashi] No pending content for TikTok");
    return;
  }

  console.log("[Dashi] Found pending content for TikTok:", response.content);
  const content = response.content;

  // Build caption with hashtags
  let caption = content.text || "";
  if (content.hashtags && content.hashtags.length > 0) {
    const tags = content.hashtags.map((t) => (t.startsWith("#") ? t : `#${t}`));
    caption += " " + tags.join(" ");
  }

  showDashiBanner("Preparing your TikTok post...");

  try {
    // Step 1: Attach video (required — page stays on step 1 until video is added)
    const mediaUrls = content.media_urls || [];
    if (mediaUrls.length > 0) {
      await attachMedia(mediaUrls[0]);
    } else {
      updateBanner("No video attached. TikTok requires a video to post.", true);
      return;
    }

    // Step 2: Wait for the caption editor to appear (page auto-advances after upload)
    const captionEl = await waitForCaption();
    if (captionEl) {
      await prefillCaption(captionEl, caption);
      updateBanner("Post ready for review! Edit if needed, then click Post.", false);
    } else {
      updateBanner("Could not find the caption field. You can paste the text manually.", true);
    }

    // Watch for successful post
    observePostSuccess(content);
  } catch (err) {
    console.error("[Dashi] TikTok prefill error:", err);
    updateBanner("Something went wrong. You can paste the text manually.", true);
  }
});

// ── Media Attachment ──────────────────────────────────────────────────────────

async function attachMedia(mediaUrl) {
  try {
    // TikTok Studio step 1: hidden file input with accept="video/*"
    const fileInput = await waitForFileInput();
    if (!fileInput) {
      console.warn("[Dashi] No file input found on TikTok upload page");
      updateBanner("Could not find the upload input. Try uploading the video manually.", true);
      return;
    }

    updateBanner("Downloading video...");

    // Fetch media through background script (content scripts can't cross-origin fetch)
    const mediaResponse = await new Promise((resolve) => {
      chrome.runtime.sendMessage({ type: "fetch_media", url: mediaUrl }, resolve);
    });
    if (!mediaResponse?.ok) throw new Error(mediaResponse?.error || "Failed to fetch media");

    // Convert base64 back to a File
    const binary = atob(mediaResponse.base64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const ext = mediaResponse.mimeType.split("/")[1] || "mp4";
    const file = new File([bytes], `dashi-media.${ext}`, { type: mediaResponse.mimeType });

    // Set file on the hidden input via DataTransfer
    const dt = new DataTransfer();
    dt.items.add(file);
    fileInput.files = dt.files;
    fileInput.dispatchEvent(new Event("change", { bubbles: true }));

    console.log("[Dashi] Video attached for TikTok, waiting for upload to process...");
    updateBanner("Video uploading to TikTok...");

    // Wait for TikTok to process the upload and advance to step 2
    await waitForUploadProgress();
  } catch (err) {
    console.warn("[Dashi] TikTok media attachment failed:", err);
    updateBanner("Video upload failed. Try uploading manually.", true);
  }
}

async function waitForFileInput(timeoutMs = 10000) {
  const startTime = Date.now();

  while (Date.now() - startTime < timeoutMs) {
    // TikTok Studio uses: <input type="file" accept="video/*" style="display: none;">
    const input = document.querySelector('input[type="file"][accept="video/*"]');
    if (input) return input;

    // Broader fallback
    const fallback = document.querySelector('input[type="file"]');
    if (fallback) return fallback;

    await sleep(500);
  }

  return null;
}

// Wait for the upload progress to complete (step 1 → step 2 transition)
async function waitForUploadProgress(timeoutMs = 60000) {
  const startTime = Date.now();

  while (Date.now() - startTime < timeoutMs) {
    // Look for the caption container which appears in step 2
    const captionContainer = document.querySelector('[data-e2e="caption_container"]');
    if (captionContainer) {
      console.log("[Dashi] Upload complete, step 2 loaded");
      return;
    }

    // Also check for upload progress indicator
    const progress = document.querySelector('[data-e2e="upload_status_container"]');
    if (progress) {
      const text = progress.textContent.toLowerCase();
      if (text.includes("success") || text.includes("complete")) {
        console.log("[Dashi] Upload progress shows success");
        await sleep(1000);
        return;
      }
    }

    await sleep(1000);
  }

  console.warn("[Dashi] Upload progress timeout — proceeding anyway");
}

// ── Caption Prefill ───────────────────────────────────────────────────────────

async function waitForCaption(timeoutMs = 30000) {
  const startTime = Date.now();

  while (Date.now() - startTime < timeoutMs) {
    // TikTok Studio uses Draft.js — the editor has these specific attributes
    const el = document.querySelector(
      '.public-DraftEditor-content[contenteditable="true"]'
    );
    if (el && isVisible(el)) {
      console.log("[Dashi] Found TikTok Draft.js caption editor");
      return el;
    }

    // Fallback: look inside the caption container
    const container = document.querySelector('[data-e2e="caption_container"]');
    if (container) {
      const editable = container.querySelector('[contenteditable="true"]');
      if (editable && isVisible(editable)) {
        console.log("[Dashi] Found caption editor inside caption_container");
        return editable;
      }
    }

    await sleep(500);
  }

  console.warn("[Dashi] TikTok caption field not found after timeout");
  return null;
}

async function prefillCaption(el, text) {
  el.focus();
  await sleep(300);

  // Clear existing content — Draft.js uses data-contents divs
  const existingText = el.querySelector('[data-text="true"]');
  if (existingText) {
    // Select all existing text first
    document.execCommand("selectAll", false, null);
    await sleep(100);
  }

  // Use execCommand for Draft.js managed elements
  document.execCommand("insertText", false, text);

  // Verify it worked
  await sleep(200);
  if (!el.textContent.includes(text.substring(0, 20))) {
    console.warn("[Dashi] execCommand didn't work, trying direct insertion");
    const textSpan = el.querySelector('[data-text="true"]');
    if (textSpan) {
      textSpan.textContent = text;
    } else {
      el.textContent = text;
    }
    el.dispatchEvent(new Event("input", { bubbles: true }));
  }

  console.log("[Dashi] TikTok caption prefilled");
}

// ── Post Success Detection ────────────────────────────────────────────────────

function observePostSuccess(content) {
  const observer = new MutationObserver(() => {
    // Check for success indicators in the page
    const successIndicators = [
      ...document.querySelectorAll('[class*="success"], [class*="toast"], [role="alert"]'),
    ];
    for (const el of successIndicators) {
      const text = el.textContent.toLowerCase();
      if (
        text.includes("uploaded") ||
        text.includes("posted") ||
        text.includes("your video is being") ||
        text.includes("successfully")
      ) {
        reportPostComplete(PLATFORM, content, null);
        observer.disconnect();
        return;
      }
    }

    // Also check URL change
    if (
      window.location.href.includes("/posted") ||
      window.location.href.includes("status=success")
    ) {
      reportPostComplete(PLATFORM, content, null);
      observer.disconnect();
    }
  });

  observer.observe(document.body, { childList: true, subtree: true });
  setTimeout(() => observer.disconnect(), 10 * 60 * 1000);
}

